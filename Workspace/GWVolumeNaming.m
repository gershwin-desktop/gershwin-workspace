/*
 * GWVolumeNaming.m - the one place that knows what a disk is called and
 * gives it a new name.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWVolumeNaming.h"
#import "GWUnmountHelper.h"
#import "GWVolumeID.h"
#import "GWVolumeLabelTool.h"

static NSString *const GWVolumeLabelHelperName = @"volume-label-helper";

static int hexDigitValue(char c)
{
  if (c >= '0' && c <= '9') {
    return c - '0';
  }
  if (c >= 'a' && c <= 'f') {
    return c - 'a' + 10;
  }
  if (c >= 'A' && c <= 'F') {
    return c - 'A' + 10;
  }
  return -1;
}

/* Where the system keeps one entry per labeled file system, named after
 * the label and leading to its device; reading them needs no privileges,
 * unlike reading the label off the device. OpenBSD has no such place. */
static NSArray *systemLabelDirectories(void)
{
#if defined(__linux__)
  return [NSArray arrayWithObject:@"/dev/disk/by-label"];
#elif defined(__FreeBSD__)
  /* GEOM's label classes, one directory per file system type. */
  return [NSArray arrayWithObjects:@"/dev/msdosfs", @"/dev/ufs", @"/dev/ext2fs", @"/dev/ntfs", nil];
#else
  return [NSArray array];
#endif
}

@interface GWVolumeNaming (Private)
- (NSDictionary *)mountEntryForPathLocked:(NSString *)path;
- (const GWVolumeLabelTool *)labelToolForVolumeAtPath:(NSString *)path entry:(NSDictionary **)entry;
@end

@implementation GWVolumeNaming

+ (GWVolumeNaming *)sharedNaming
{
  static GWVolumeNaming *shared = nil;

  if (shared == nil) {
    shared = [[GWVolumeNaming alloc] initWithLabelDirectories:systemLabelDirectories()];
  }
  return shared;
}

- (id)initWithLabelDirectories:(NSArray *)directories
{
  self = [super init];
  if (self) {
    _lock = [NSLock new];
    _labelDirectories = [directories copy];
    _labels = [NSMutableDictionary new];
  }
  return self;
}

- (void)dealloc
{
  [_lock release];
  [_labelDirectories release];
  [_mounts release];
  [_labels release];
  [super dealloc];
}

+ (NSString *)labelFromDirectoryEntryName:(NSString *)entryName
{
  const char *in = [entryName UTF8String];
  NSMutableData *bytes = [NSMutableData dataWithCapacity:strlen(in)];
  NSString *label;

  while (*in != '\0') {
    int high = (in[0] == '\\' && in[1] == 'x') ? hexDigitValue(in[2]) : -1;
    int low = (high >= 0) ? hexDigitValue(in[3]) : -1;

    if (low >= 0) {
      unsigned char byte = (unsigned char)(high * 16 + low);

      [bytes appendBytes:&byte length:1];
      in += 4;
    }
    else {
      [bytes appendBytes:in length:1];
      in++;
    }
  }
  /* udev keeps valid UTF-8 as it is, so the decoded bytes are UTF-8 unless
     the label was not; then the name stands as the system shows it. */
  label = [[[NSString alloc] initWithData:bytes encoding:NSUTF8StringEncoding] autorelease];
  return (label != nil) ? label : entryName;
}

- (NSString *)labelOfDevice:(NSString *)device
{
  NSString *entry = [GWVolumeID filesystemIdentityForDevice:device inDirectories:_labelDirectories];

  if (entry == nil) {
    return nil;
  }
  return [GWVolumeNaming labelFromDirectoryEntryName:entry];
}

- (NSString *)nameOfVolumeAtPath:(NSString *)path
{
  NSDictionary *entry;
  id label = nil;

  if (path == nil) {
    return nil;
  }
  [_lock lock];
  entry = [self mountEntryForPathLocked:path];
  if (entry != nil) {
    label = [_labels objectForKey:path];
    if (label == nil) {
      /* Read once per mount: the views ask for every name they show. */
      label = [self labelOfDevice:[entry objectForKey:@"source"]];
      [_labels setObject:(label != nil ? label : (id)[NSNull null]) forKey:path];
    }
    label = (label == [NSNull null]) ? nil : [[label retain] autorelease];
  }
  [_lock unlock];
  return label;
}

- (NSString *)fileSystemTypeOfVolumeAtPath:(NSString *)path
{
  NSString *type;

  if (path == nil) {
    return nil;
  }
  [_lock lock];
  type = [[[[self mountEntryForPathLocked:path] objectForKey:@"fsType"] retain] autorelease];
  [_lock unlock];
  return type;
}

- (void)mountTableDidChange
{
  [_lock lock];
  DESTROY(_mounts);
  [_labels removeAllObjects];
  [_lock unlock];
}

- (BOOL)canRenameVolumeAtPath:(NSString *)path
{
  return [self labelToolForVolumeAtPath:path entry:NULL] != NULL &&
         [GWUnmountHelper pathOfHelperTool:GWVolumeLabelHelperName] != nil;
}

- (BOOL)renameVolumeAtPath:(NSString *)path toName:(NSString *)name error:(NSString **)message
{
  NSDictionary *entry = nil;
  const GWVolumeLabelTool *tool = [self labelToolForVolumeAtPath:path entry:&entry];
  NSString *helper = [GWUnmountHelper pathOfHelperTool:GWVolumeLabelHelperName];
  NSString *failure = nil;
  NSString *output = nil;
  NSArray *arguments;

  if (tool == NULL || helper == nil) {
    failure = NSLocalizedString(@"Disks of this kind cannot be renamed.", @"");
  }
  else if (GWVolumeLabelFits(tool, [name UTF8String]) == 0) {
    failure = NSLocalizedString(@"The name is too long for this disk.", @"");
  }
  else {
    /* sudo asks for the password through SUDO_ASKPASS (-A), which -E keeps
       in the environment. The name reaches the helper as one argument, so
       nothing in it is read by a shell. */
    arguments = [NSArray arrayWithObjects:@"-A", @"-E", helper, [entry objectForKey:@"source"],
                                          [entry objectForKey:@"fsType"], name, nil];
    if ([GWUnmountHelper runCommand:[GWUnmountHelper findSudoPath]
                          arguments:arguments
                             output:&output] == NO) {
      failure = ([output length] > 0) ? output
                                      : NSLocalizedString(@"The disk could not be renamed.", @"");
    }
  }
  if (failure != nil) {
    if (message != NULL) {
      *message = failure;
    }
    return NO;
  }

  /* The label directory follows only once the device manager has noticed
     the change, so the name just written stands until the mount table
     changes and labels are read again. */
  [_lock lock];
  [_labels setObject:name forKey:path];
  [_lock unlock];
  [[NSNotificationCenter defaultCenter] postNotificationName:FSNVolumeNameDidChangeNotification
                                                      object:path];
  return YES;
}

@end

@implementation GWVolumeNaming (Private)

/* Called with _lock held. The table is read without statting any mount
   point, so a hung network mount cannot stall the views asking. */
- (NSDictionary *)mountEntryForPathLocked:(NSString *)path
{
  if (_mounts == nil) {
    NSMutableDictionary *mounts = [NSMutableDictionary dictionary];

    for (NSDictionary *entry in [GWVolumeID mountedFilesystems]) {
      /* A later entry is mounted over an earlier one at the same place. */
      [mounts setObject:entry forKey:[entry objectForKey:@"mountPoint"]];
    }
    _mounts = [mounts copy];
  }
  return [_mounts objectForKey:path];
}

/* The labeling tool for the disk mounted at "path" when it can be renamed:
   a file system on a disk device, of a type with a labeling program that
   is installed. */
- (const GWVolumeLabelTool *)labelToolForVolumeAtPath:(NSString *)path entry:(NSDictionary **)entry
{
  NSDictionary *found;
  const GWVolumeLabelTool *tool;
  char program[1024];

  if (path == nil) {
    return NULL;
  }
  [_lock lock];
  found = [[[self mountEntryForPathLocked:path] retain] autorelease];
  [_lock unlock];

  tool = GWVolumeLabelToolForFilesystem([[found objectForKey:@"fsType"] UTF8String]);
  if (tool == NULL || GWVolumeLabelIsDiskDevice([[found objectForKey:@"source"] UTF8String]) == 0 ||
      GWVolumeLabelToolPath(tool, program, sizeof(program)) == 0) {
    return NULL;
  }
  if (entry != NULL) {
    *entry = found;
  }
  return tool;
}

@end
