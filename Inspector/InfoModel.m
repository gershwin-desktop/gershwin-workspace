/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "InfoModel.h"
#import "FSNAliasFile.h"

/* Read and write bits of the owner class; shifted down for the others. */
#define INFO_READ_BIT 0400
#define INFO_WRITE_BIT 0200
#define INFO_SEARCH_BIT 0100

@implementation InfoModel

@synthesize path = _path;
@synthesize isVolumeRoot = _isVolumeRoot;
@synthesize volumeCapacity = _volumeCapacity;
@synthesize volumeAvailable = _volumeAvailable;

+ (instancetype)modelForPath:(NSString *)path
{
  InfoModel *m = [[self new] autorelease];

  m->_path = [path copy];
  return [m reload] ? m : nil;
}

+ (BOOL)getCapacity:(unsigned long long *)capacity
          available:(unsigned long long *)available
     ofVolumeAtPath:(NSString *)path
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *parent = [path stringByDeletingLastPathComponent];
  NSDictionary *fsattrs;

  if ([parent isEqualToString:path] == NO) {
    id device = [[fm attributesOfItemAtPath:path error:NULL] objectForKey:NSFileSystemNumber];
    id parentDevice = [[fm attributesOfItemAtPath:parent
                                            error:NULL] objectForKey:NSFileSystemNumber];

    if (device == nil || parentDevice == nil || [device isEqual:parentDevice]) {
      return NO;
    }
  }
  fsattrs = [fm attributesOfFileSystemForPath:path error:NULL];
  if (fsattrs == nil) {
    return NO;
  }
  *capacity = [[fsattrs objectForKey:NSFileSystemSize] unsignedLongLongValue];
  *available = [[fsattrs objectForKey:NSFileSystemFreeSize] unsignedLongLongValue];
  return YES;
}

+ (NSString *)formatDescriptionForFileSystemType:(NSString *)type
{
  static NSDictionary *names = nil;
  NSString *name;

  if (names == nil) {
    /* Several systems name one format differently: Linux "vfat", the
     * BSDs "msdosfs"; Linux "iso9660", the BSDs "cd9660". */
    names = [[NSDictionary alloc]
        initWithObjectsAndKeys:@"ext2", @"ext2", @"ext2", @"ext2fs", @"ext3 (Journaled)", @"ext3",
                               @"ext4 (Journaled)", @"ext4", @"MS-DOS (FAT)", @"vfat",
                               @"MS-DOS (FAT)", @"msdos", @"MS-DOS (FAT)", @"msdosfs", @"ExFAT",
                               @"exfat", @"NTFS", @"ntfs", @"NTFS", @"ntfs3", @"ISO 9660",
                               @"iso9660", @"ISO 9660", @"cd9660", @"UDF", @"udf", @"HFS+",
                               @"hfsplus", @"HFS", @"hfs", @"APFS", @"apfs", @"Btrfs", @"btrfs",
                               @"XFS", @"xfs", @"ZFS", @"zfs", @"UFS", @"ufs", @"UFS", @"ffs",
                               @"NFS", @"nfs", @"NFS", @"nfs4", @"SMB", @"cifs", @"SMB", @"smbfs",
                               @"SMB", @"smb3", @"SSH (sshfs)", @"fuse.sshfs", @"WebDAV",
                               @"davfs", @"WebDAV", @"fuse.davfs2", @"RAM Disk", @"tmpfs",
                               @"RAM Disk", @"mfs", nil];
  }
  if ([type length] == 0) {
    return nil;
  }
  name = [names objectForKey:type];
  return (name != nil) ? name : type;
}

+ (InfoAccess)accessInPermissions:(unsigned long)mode forClass:(InfoClass)c
{
  BOOL r = (mode & (INFO_READ_BIT >> (6 - c))) != 0;
  BOOL w = (mode & (INFO_WRITE_BIT >> (6 - c))) != 0;

  if (r && w) {
    return InfoAccessReadWrite;
  }
  if (r) {
    return InfoAccessReadOnly;
  }
  return w ? InfoAccessWriteOnly : InfoAccessNone;
}

+ (unsigned long)permissions:(unsigned long)mode
                  withAccess:(InfoAccess)access
                    forClass:(InfoClass)c
                 isDirectory:(BOOL)dir
{
  unsigned long r = INFO_READ_BIT >> (6 - c);
  unsigned long w = INFO_WRITE_BIT >> (6 - c);
  unsigned long x = INFO_SEARCH_BIT >> (6 - c);
  BOOL read = (access == InfoAccessReadOnly || access == InfoAccessReadWrite);
  BOOL write = (access == InfoAccessWriteOnly || access == InfoAccessReadWrite);

  mode &= ~(r | w);
  if (read) {
    mode |= r;
  }
  if (write) {
    mode |= w;
  }
  if (dir) {
    /* A drop box (write only) must still let files be put in it. */
    mode = (read || write) ? (mode | x) : (mode & ~x);
  }
  return mode;
}

- (void)dealloc
{
  [_path release];
  [_attributes release];
  [super dealloc];
}

- (BOOL)reload
{
  /* GNUstep's -attributesOfItemAtPath:error: follows a link. */
  NSDictionary *a = [[NSFileManager defaultManager] fileAttributesAtPath:_path traverseLink:NO];

  if (a == nil) {
    return NO;
  }
  [_attributes release];
  _attributes = [a retain];
  _isVolumeRoot = [[self class] getCapacity:&_volumeCapacity
                                  available:&_volumeAvailable
                             ofVolumeAtPath:_path];
  return YES;
}

- (BOOL)isDirectory
{
  return [[_attributes fileType] isEqual:NSFileTypeDirectory];
}

- (BOOL)isSymbolicLink
{
  return [[_attributes fileType] isEqual:NSFileTypeSymbolicLink];
}

- (unsigned long long)fileSize
{
  return [_attributes fileSize];
}

- (NSString *)owner
{
  return [_attributes fileOwnerAccountName];
}

- (NSString *)group
{
  return [_attributes fileGroupOwnerAccountName];
}

- (NSDate *)creationDate
{
  return [_attributes objectForKey:NSFileCreationDate];
}

- (NSDate *)modificationDate
{
  return [_attributes fileModificationDate];
}

- (unsigned long)permissions
{
  return [_attributes filePosixPermissions];
}

- (NSString *)linkDestination
{
  if ([self isSymbolicLink] == NO) {
    return nil;
  }
  return [[NSFileManager defaultManager] pathContentOfSymbolicLinkAtPath:_path];
}

- (BOOL)isAlias
{
  return [self isSymbolicLink] || [FSNAlias isAliasFileAtPath:_path];
}

- (NSString *)originalPath
{
  if ([self isSymbolicLink]) {
    /* As written, so a link whose original is gone still says where it
     * pointed. */
    return [self linkDestination];
  }
  if ([FSNAlias isAliasFileAtPath:_path]) {
    return [FSNAlias originalOfItemAtPath:_path];
  }
  return nil;
}

- (NSString *)applicationVersion
{
  NSDictionary *info;
  id version;

  if ([[_path pathExtension] isEqual:@"app"] == NO) {
    return nil;
  }
  info = [[NSBundle bundleWithPath:_path] infoDictionary];
  version = [info objectForKey:@"CFBundleShortVersionString"];
  if (version == nil) {
    /* GNUstep applications name their build by the date it was made. */
    version = [info objectForKey:@"ApplicationRelease"];
  }
  return (version != nil) ? [version description] : nil;
}

- (InfoAccess)accessForClass:(InfoClass)c
{
  return [[self class] accessInPermissions:[self permissions] forClass:c];
}

- (InfoAccess)userAccess
{
  NSFileManager *fm = [NSFileManager defaultManager];
  BOOL r = [fm isReadableFileAtPath:_path];
  BOOL w = [fm isWritableFileAtPath:_path];

  if (r && w) {
    return InfoAccessReadWrite;
  }
  if (r) {
    return InfoAccessReadOnly;
  }
  return w ? InfoAccessWriteOnly : InfoAccessNone;
}

- (BOOL)userCanChangePermissions
{
  NSString *me = NSUserName();

  return [me isEqualToString:@"root"] || [me isEqualToString:[self owner]];
}

- (BOOL)setAccess:(InfoAccess)access forClass:(InfoClass)c error:(NSError **)error
{
  unsigned long mode = [[self class] permissions:[self permissions]
                                      withAccess:access
                                        forClass:c
                                     isDirectory:[self isDirectory]];
  NSDictionary *a = [NSDictionary dictionaryWithObject:[NSNumber numberWithUnsignedLong:mode]
                                                forKey:NSFilePosixPermissions];
  BOOL ok = [[NSFileManager defaultManager] setAttributes:a ofItemAtPath:_path error:error];

  [self reload];
  return ok;
}

@end
