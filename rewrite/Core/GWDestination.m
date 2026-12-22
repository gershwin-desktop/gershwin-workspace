/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#if defined(__linux__)
/* syncfs is a GNU extension. */
#define _GNU_SOURCE 1
#endif

#import "GWDestination.h"

#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <stdlib.h>
#include <sys/time.h>
#include <unistd.h>
#if !defined(__linux__)
#include <sys/mount.h>
#include <sys/param.h>
#include <sys/ucred.h>
#endif

const unsigned long long GWWriteThroughMinimumWindow = 256ULL * 1024;
const unsigned long long GWWriteThroughMaximumWindow = 64ULL * 1024 * 1024;

@implementation GWDestinationMount
@end

#pragma mark - The mount table

/* "\040" and the like stand for the bytes the table cannot hold. */
static NSString *Unescape(NSString *field)
{
  if ([field rangeOfString:@"\\"].location == NSNotFound) {
    return field;
  }
  const char *in = [field UTF8String];
  NSMutableData *out = [NSMutableData dataWithCapacity:strlen(in)];
  for (size_t i = 0; in[i] != '\0'; i++) {
    char c = in[i];
    if (c == '\\' && in[i + 1] >= '0' && in[i + 1] <= '7' && in[i + 2] >= '0' && in[i + 2] <= '7' &&
        in[i + 3] >= '0' && in[i + 3] <= '7') {
      c = (char)((in[i + 1] - '0') * 64 + (in[i + 2] - '0') * 8 + (in[i + 3] - '0'));
      i += 3;
    }
    [out appendBytes:&c length:1];
  }
  return [[NSString alloc] initWithData:out encoding:NSUTF8StringEncoding] ?: field;
}

NSArray *GWDestinationMountsFromMountInfo(NSString *mountInfo)
{
  NSMutableArray *mounts = [NSMutableArray array];
  for (NSString *line in [mountInfo componentsSeparatedByString:@"\n"]) {
    NSArray *fields = [line componentsSeparatedByString:@" "];
    NSUInteger dash = [fields indexOfObject:@"-"];
    /* id, parent, major:minor, root, mount point, options, then optional
     * fields up to "-", then type and source. */
    if (dash == NSNotFound || dash < 6 || dash + 2 >= [fields count]) {
      continue;
    }
    GWDestinationMount *mount = [[GWDestinationMount alloc] init];
    mount.deviceKey = [fields objectAtIndex:2];
    mount.mountPoint = Unescape([fields objectAtIndex:4]);
    mount.fileSystemType = [fields objectAtIndex:dash + 1];
    mount.source = Unescape([fields objectAtIndex:dash + 2]);
    [mounts addObject:mount];
  }
  return mounts;
}

GWDestinationMount *GWDestinationMountOfPath(NSArray *mounts, NSString *path)
{
  GWDestinationMount *best = nil;
  NSUInteger bestLength = 0;
  for (GWDestinationMount *mount in mounts) {
    NSString *point = mount.mountPoint;
    BOOL holds = [point isEqualToString:@"/"] || [path isEqualToString:point] ||
                 [path hasPrefix:[point stringByAppendingString:@"/"]];
    /* ">=": of two mounts on one point the later one is on top. */
    if (holds && (best == nil || [point length] >= bestLength)) {
      best = mount;
      bestLength = [point length];
    }
  }
  return best;
}

static NSArray *CurrentMounts(void)
{
#if defined(__linux__)
  NSString *table = [NSString stringWithContentsOfFile:@"/proc/self/mountinfo"
                                              encoding:NSUTF8StringEncoding
                                                 error:NULL];
  return GWDestinationMountsFromMountInfo(table ?: @"");
#else
  NSMutableArray *mounts = [NSMutableArray array];
  /* MNT_NOWAIT: what the kernel has, never a round trip to a server.  A
   * buffer of this read's own, with room for a few mounts that arrive in
   * between: getmntinfo(3) shares one buffer per process, and other
   * threads read the table at the same time. */
  int count = getfsstat(NULL, 0, MNT_NOWAIT);
  size_t room = count > 0 ? (size_t)count + 8 : 0;
  struct statfs *table = room > 0 ? calloc(room, sizeof(*table)) : NULL;
  count = table != NULL ? getfsstat(table, room * sizeof(*table), MNT_NOWAIT) : 0;
  for (int i = 0; i < count; i++) {
    GWDestinationMount *mount = [[GWDestinationMount alloc] init];
    mount.mountPoint = [NSString stringWithUTF8String:table[i].f_mntonname];
    mount.fileSystemType = [NSString stringWithUTF8String:table[i].f_fstypename];
    mount.source = [NSString stringWithUTF8String:table[i].f_mntfromname];
    mount.deviceKey = mount.source;
    [mounts addObject:mount];
  }
  free(table);
  return mounts;
#endif
}

#pragma mark - Classification

static BOOL IsNetworkType(NSString *type)
{
  static NSSet *types;
  if (types == nil) {
    types = [NSSet setWithObjects:@"nfs", @"nfs4", @"cifs", @"smb3", @"smbfs", @"ncpfs", @"afs",
                                  @"afpfs", @"davfs", @"webdav", @"ceph", @"glusterfs", @"9p",
                                  @"fuse.sshfs", @"sshfs", @"fusefs.sshfs", @"fuse.rclone",
                                  @"fuse.davfs2", @"fuse.afpfs", @"fuse.glusterfs",
                                  @"fuse.curlftpfs", @"fuse.smbnetfs", @"fusefs.smbnetfs", nil];
  }
  return [types containsObject:type];
}

static BOOL IsFATType(NSString *type)
{
  static NSSet *types;
  if (types == nil) {
    types = [NSSet setWithObjects:@"vfat", @"msdos", @"msdosfs", @"exfat", @"fuse.exfat",
                                  @"fusefs.exfat", @"fat", nil];
  }
  return [types containsObject:type];
}

#if defined(__linux__)
static NSString *ReadSmallFile(NSString *path)
{
  NSString *text = [NSString stringWithContentsOfFile:path
                                             encoding:NSUTF8StringEncoding
                                                error:NULL];
  return [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

/* The sysfs checks of one block device. */
static BOOL SysfsDeviceIsRemovable(NSString *deviceKey, NSString *sysRoot)
{
  NSString *link = [[sysRoot stringByAppendingPathComponent:@"dev/block"]
      stringByAppendingPathComponent:deviceKey];
  char resolved[PATH_MAX];
  if (realpath([link fileSystemRepresentation], resolved) == NULL) {
    return NO;
  }
  NSString *device = [NSString stringWithUTF8String:resolved];
  /* A partition's own folder lies inside the folder of its disk. */
  if ([[NSFileManager defaultManager]
          fileExistsAtPath:[device stringByAppendingPathComponent:@"partition"]]) {
    device = [device stringByDeletingLastPathComponent];
  }
  if ([ReadSmallFile([device stringByAppendingPathComponent:@"removable"]) isEqual:@"1"]) {
    return YES;
  }
  /* Many USB disks do not set the bit: the port decides. */
  for (NSString *component in [device pathComponents]) {
    if ([component hasPrefix:@"usb"]) {
      return YES;
    }
  }
  if ([ReadSmallFile([device stringByAppendingPathComponent:@"device/type"]) isEqual:@"SD"]) {
    return YES;
  }
  /* A hot-pluggable slot or port above the disk says so itself. */
  NSString *top = [sysRoot stringByAppendingPathComponent:@"devices"];
  for (NSString *dir = [device stringByDeletingLastPathComponent];
       [dir hasPrefix:top] && [dir length] > [top length];
       dir = [dir stringByDeletingLastPathComponent]) {
    if ([ReadSmallFile([dir stringByAppendingPathComponent:@"removable"]) isEqual:@"removable"]) {
      return YES;
    }
  }
  return NO;
}
#endif

#if !defined(__linux__)
/* The BSDs name the driver in the device: umass disks are "da", SD
 * cards "mmcsd" and "sdda". */
static BOOL BSDDeviceIsRemovable(NSString *source)
{
  NSString *name = [source lastPathComponent];
  return [name hasPrefix:@"da"] || [name hasPrefix:@"mmcsd"] || [name hasPrefix:@"sdda"];
}
#endif

GWDestinationClass GWDestinationClassOfMount(GWDestinationMount *mount, NSString *sysRoot)
{
  if (mount == nil) {
    return GWDestinationLocal;
  }
  NSString *type = mount.fileSystemType;
  if (IsNetworkType(type)) {
    return GWDestinationNetwork;
  }
  if (IsFATType(type)) {
    return GWDestinationRemovable;
  }
  if (![mount.source hasPrefix:@"/dev/"]) {
    return GWDestinationLocal;
  }
#if defined(__linux__)
  if (sysRoot != nil && [mount.deviceKey rangeOfString:@":"].location != NSNotFound &&
      SysfsDeviceIsRemovable(mount.deviceKey, sysRoot)) {
    return GWDestinationRemovable;
  }
#else
  (void)sysRoot;
  if (BSDDeviceIsRemovable(mount.source)) {
    return GWDestinationRemovable;
  }
#endif
  return GWDestinationLocal;
}

static NSMutableDictionary *ClassCache;    /* device key -> class */
static NSMutableDictionary *TestOverrides; /* prefix -> class */

static int (^TestFlush)(void);

void GWDestinationSetFlushForTesting(int (^flush)(void))
{
  TestFlush = [flush copy];
}

void GWDestinationSetClassForTesting(NSString *prefix, GWDestinationClass destinationClass)
{
  @synchronized([GWDestinationMount class]) {
    if (prefix == nil) {
      TestOverrides = nil;
      return;
    }
    if (TestOverrides == nil) {
      TestOverrides = [NSMutableDictionary dictionary];
    }
    [TestOverrides setObject:@(destinationClass) forKey:prefix];
  }
}

GWDestinationClass GWDestinationClassOfPath(NSString *path)
{
  @synchronized([GWDestinationMount class]) {
    for (NSString *prefix in TestOverrides) {
      if ([path isEqualToString:prefix] || [path hasPrefix:[prefix stringByAppendingString:@"/"]]) {
        return (GWDestinationClass)[[TestOverrides objectForKey:prefix] integerValue];
      }
    }
  }
  GWDestinationMount *mount = GWDestinationMountOfPath(CurrentMounts(), path);
  if (mount == nil) {
    return GWDestinationLocal;
  }
  @synchronized([GWDestinationMount class]) {
    NSNumber *known = [ClassCache objectForKey:mount.deviceKey];
    if (known != nil) {
      return (GWDestinationClass)[known integerValue];
    }
  }
  GWDestinationClass result = GWDestinationClassOfMount(mount, @"/sys");
  @synchronized([GWDestinationMount class]) {
    if (ClassCache == nil) {
      ClassCache = [NSMutableDictionary dictionary];
    }
    [ClassCache setObject:@(result) forKey:mount.deviceKey];
  }
  return result;
}

#pragma mark - Write-through

unsigned long long GWWriteThroughNextWindow(unsigned long long window, unsigned long long bytes,
                                            double seconds, BOOL network)
{
  double aim = network ? 0.5 : 0.25;
  double rate = seconds > 0.001 ? (double)bytes / seconds : (double)window * 8;
  double wanted = rate * aim;
  double low = (double)window / 2;
  double high = (double)window * 2;
  wanted = wanted < low ? low : (wanted > high ? high : wanted);
  unsigned long long next = (unsigned long long)wanted;
  if (next < GWWriteThroughMinimumWindow) {
    next = GWWriteThroughMinimumWindow;
  }
  if (next > GWWriteThroughMaximumWindow) {
    next = GWWriteThroughMaximumWindow;
  }
  return next;
}

@implementation GWWriteThrough {
  NSString *_folder;
  int _failure;
}

- (instancetype)initWithFolder:(NSString *)folder network:(BOOL)network
{
  self = [super init];
  if (self != nil) {
    _folder = [folder copy];
    _network = network;
    /* Small at first: the device's speed is not known yet. */
    _windowSize = network ? 4 * GWWriteThroughMinimumWindow : GWWriteThroughMinimumWindow;
  }
  return self;
}

- (void)noteFlushOf:(unsigned long long)bytes seconds:(double)seconds
{
  _flushCount++;
  _windowSize = GWWriteThroughNextWindow(_windowSize, bytes, seconds, _network);
}

- (void)notePendingBytes:(unsigned long long)bytes
{
  _pendingBytes += bytes;
  if (_pendingBytes >= _windowSize) {
    [self flushAll];
  }
}

- (int)flushAll
{
  if (_pendingBytes == 0) {
    return _failure;
  }
  int result = 0;
  if (TestFlush != nil) {
    result = TestFlush();
  }
  else {
#if defined(__linux__)
    int fd = open([_folder fileSystemRepresentation], O_RDONLY | O_DIRECTORY);
    if (fd >= 0) {
      result = syncfs(fd) == 0 ? 0 : errno;
      close(fd);
    }
    else {
      sync();
    }
#else
    /* The BSDs have no per-file-system flush. */
    sync();
#endif
  }
  _flushCount++;
  _pendingBytes = 0;
  /* A failure of a flush made while copying is told at the end. */
  if (_failure == 0) {
    _failure = result;
  }
  return _failure;
}

@end
