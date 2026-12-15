/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "InfoModel.h"
#import "FSNAliasFile.h"

#ifdef INFO_HAS_UNIX
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <unistd.h>
#ifdef __linux__
#include <sys/sysmacros.h>
#endif
#ifdef INFO_HAS_ACL
#include <sys/acl.h>
#endif
#endif /* INFO_HAS_UNIX */

#ifdef INFO_HAS_UNIX

NSString *const InfoUnixInode = @"inode";
NSString *const InfoUnixDeviceMajor = @"deviceMajor";
NSString *const InfoUnixDeviceMinor = @"deviceMinor";
NSString *const InfoUnixLinkCount = @"linkCount";
NSString *const InfoUnixSize = @"size";
NSString *const InfoUnixAllocatedBytes = @"allocatedBytes";
NSString *const InfoUnixBlockCount = @"blockCount";
NSString *const InfoUnixBlockSize = @"blockSize";
NSString *const InfoUnixRdevMajor = @"rdevMajor";
NSString *const InfoUnixRdevMinor = @"rdevMinor";
NSString *const InfoUnixAccessTime = @"accessTime";
NSString *const InfoUnixModifyTime = @"modifyTime";
NSString *const InfoUnixChangeTime = @"changeTime";
NSString *const InfoUnixBirthTime = @"birthTime";
NSString *const InfoUnixLinkTarget = @"linkTarget";

static NSError *posixError(int code, NSString *path)
{
  return [NSError errorWithDomain:NSPOSIXErrorDomain
                             code:code
                         userInfo:[NSDictionary
                                      dictionaryWithObject:[NSString stringWithFormat:@"%@: %s",
                                                                                      path,
                                                                                      strerror(code)]
                                                    forKey:NSLocalizedDescriptionKey]];
}

static NSDate *dateOf(struct timespec ts)
{
  return [NSDate dateWithTimeIntervalSince1970:(NSTimeInterval)ts.tv_sec + ts.tv_nsec / 1.0e9];
}
#endif /* INFO_HAS_UNIX */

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

static InfoAccess accessFor(BOOL r, BOOL w)
{
  if (r && w) {
    return InfoAccessReadWrite;
  }
  if (r) {
    return InfoAccessReadOnly;
  }
  return w ? InfoAccessWriteOnly : InfoAccessNone;
}

+ (InfoAccess)accessInPermissions:(unsigned long)mode forClass:(InfoClass)c
{
  return accessFor((mode & (INFO_READ_BIT >> (6 - c))) != 0,
                   (mode & (INFO_WRITE_BIT >> (6 - c))) != 0);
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

+ (NSString *)octalStringForMode:(unsigned long)mode
{
  mode &= 07777;
  return (mode & 07000) ? [NSString stringWithFormat:@"%04lo", mode]
                        : [NSString stringWithFormat:@"%03lo", mode];
}

+ (BOOL)parseOctalMode:(NSString *)text mode:(unsigned long *)mode
{
  NSUInteger i, n = [text length];
  unsigned long v = 0;

  if (n != 3 && n != 4) {
    return NO;
  }
  for (i = 0; i < n; i++) {
    unichar c = [text characterAtIndex:i];

    if (c < '0' || c > '7') {
      return NO;
    }
    v = v * 8 + (c - '0');
  }
  *mode = v;
  return YES;
}

+ (BOOL)executeInMode:(unsigned long)mode forClass:(InfoClass)c
{
  return (mode & (INFO_SEARCH_BIT >> (6 - c))) != 0;
}

+ (unsigned long)mode:(unsigned long)mode withExecute:(BOOL)execute forClass:(InfoClass)c
{
  unsigned long x = INFO_SEARCH_BIT >> (6 - c);

  return execute ? (mode | x) : (mode & ~x);
}

+ (unsigned long)mode:(unsigned long)mode withSpecial:(InfoSpecial)bit enabled:(BOOL)enabled
{
  return enabled ? (mode | bit) : (mode & ~(unsigned long)bit);
}

#ifdef INFO_HAS_UNIX
+ (NSDictionary *)unixInfoForPath:(NSString *)path error:(NSError **)error
{
  struct stat st;
  NSMutableDictionary *d = [NSMutableDictionary dictionary];
  const char *fs = [path fileSystemRepresentation];
  NSDate *birth = nil;

  if (lstat(fs, &st) != 0) {
    if (error) {
      *error = posixError(errno, path);
    }
    return nil;
  }
#define NUM(v) [NSNumber numberWithUnsignedLongLong:(unsigned long long)(v)]
  [d setObject:NUM(st.st_ino) forKey:InfoUnixInode];
  [d setObject:NUM(major(st.st_dev)) forKey:InfoUnixDeviceMajor];
  [d setObject:NUM(minor(st.st_dev)) forKey:InfoUnixDeviceMinor];
  [d setObject:NUM(st.st_nlink) forKey:InfoUnixLinkCount];
  [d setObject:NUM(st.st_size) forKey:InfoUnixSize];
  [d setObject:NUM((unsigned long long)st.st_blocks * 512) forKey:InfoUnixAllocatedBytes];
  [d setObject:NUM(st.st_blocks) forKey:InfoUnixBlockCount];
  [d setObject:NUM(st.st_blksize) forKey:InfoUnixBlockSize];
  if (S_ISCHR(st.st_mode) || S_ISBLK(st.st_mode)) {
    [d setObject:NUM(major(st.st_rdev)) forKey:InfoUnixRdevMajor];
    [d setObject:NUM(minor(st.st_rdev)) forKey:InfoUnixRdevMinor];
  }
#undef NUM
  [d setObject:dateOf(st.st_atim) forKey:InfoUnixAccessTime];
  [d setObject:dateOf(st.st_mtim) forKey:InfoUnixModifyTime];
  [d setObject:dateOf(st.st_ctim) forKey:InfoUnixChangeTime];

  /* Only where the kernel records a birth time; stat() on Linux does not
   * return one, statx() does when the file system keeps it. OpenBSD and
   * DragonFly do not expose it. */
#if defined(__FreeBSD__)
  birth = dateOf(st.st_birthtim);
#elif defined(__NetBSD__)
  birth = dateOf(st.st_birthtimespec);
#elif defined(__linux__) && defined(STATX_BTIME)
  {
    struct statx sx;

    if (statx(AT_FDCWD, fs, AT_SYMLINK_NOFOLLOW, STATX_BTIME, &sx) == 0 &&
        (sx.stx_mask & STATX_BTIME) != 0) {
      birth = [NSDate dateWithTimeIntervalSince1970:(NSTimeInterval)sx.stx_btime.tv_sec +
                                                    sx.stx_btime.tv_nsec / 1.0e9];
    }
  }
#endif
  if (birth != nil) {
    [d setObject:birth forKey:InfoUnixBirthTime];
  }

  if (S_ISLNK(st.st_mode)) {
    char buf[PATH_MAX + 1];
    ssize_t n = readlink(fs, buf, PATH_MAX);
    NSString *target = nil;

    /* A full buffer may be a cut-off target: refuse rather than show a
     * wrong one. */
    if (n < 0 || n == PATH_MAX) {
      if (error) {
        *error = posixError(n < 0 ? errno : ENAMETOOLONG, path);
      }
      return nil;
    }
    /* Not necessarily UTF-8; the file system representation is what
     * the system uses for names. */
    target = [[NSFileManager defaultManager] stringWithFileSystemRepresentation:buf
                                                                         length:(NSUInteger)n];
    if (target == nil) {
      if (error) {
        *error = posixError(EILSEQ, path);
      }
      return nil;
    }
    [d setObject:target forKey:InfoUnixLinkTarget];
  }
  return d;
}
#endif /* INFO_HAS_UNIX */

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

  return accessFor([fm isReadableFileAtPath:_path], [fm isWritableFileAtPath:_path]);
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

- (BOOL)setPermissions:(unsigned long)mode error:(NSError **)error
{
  NSDictionary *a = [NSDictionary dictionaryWithObject:[NSNumber numberWithUnsignedLong:mode & 07777]
                                                forKey:NSFilePosixPermissions];
  BOOL ok = [[NSFileManager defaultManager] setAttributes:a ofItemAtPath:_path error:error];

  [self reload];
  return ok;
}

- (BOOL)setExecute:(BOOL)execute forClass:(InfoClass)c error:(NSError **)error
{
  return [self setPermissions:[[self class] mode:[self permissions] withExecute:execute forClass:c]
                        error:error];
}

- (BOOL)setSpecial:(InfoSpecial)bit enabled:(BOOL)enabled error:(NSError **)error
{
  return [self setPermissions:[[self class] mode:[self permissions]
                                     withSpecial:bit
                                         enabled:enabled]
                        error:error];
}

#ifdef INFO_HAS_UNIX
- (NSDictionary *)unixInfoWithError:(NSError **)error
{
  return [[self class] unixInfoForPath:_path error:error];
}
#endif

#ifdef INFO_HAS_ACL

/* FreeBSD file systems with NFSv4 ACLs (ZFS) take that type; everything else
 * the POSIX.1e access ACL.  Linux has only the latter. */
static acl_type_t aclTypeForPath(const char *fs)
{
#if defined(__FreeBSD__) && defined(_PC_ACL_NFS4)
  if (pathconf(fs, _PC_ACL_NFS4) > 0) {
    return ACL_TYPE_NFS4;
  }
#endif
  (void)fs;
  return ACL_TYPE_ACCESS;
}

- (BOOL)getACLText:(NSString **)text trivial:(BOOL *)trivial error:(NSError **)error
{
  const char *fs = [_path fileSystemRepresentation];
  acl_type_t type = aclTypeForPath(fs);
  acl_t acl;
  char *t;

  /* acl_get_file follows links; a link's own ACL does not exist. */
  if ([self isSymbolicLink]) {
    if (error) {
      *error = posixError(ENOTSUP, _path);
    }
    return NO;
  }
  acl = acl_get_file(fs, type);
  if (acl == NULL) {
    if (error) {
      *error = posixError(errno, _path);
    }
    return NO;
  }
  t = acl_to_text(acl, NULL);
  if (t == NULL) {
    int e = errno;

    acl_free(acl);
    if (error) {
      *error = posixError(e, _path);
    }
    return NO;
  }
  *text = [NSString stringWithUTF8String:t];
  if (*text == nil) {
    acl_free(t);
    acl_free(acl);
    if (error) {
      *error = posixError(EILSEQ, _path);
    }
    return NO;
  }
#if defined(__FreeBSD__)
  if (type == ACL_TYPE_NFS4) {
    int t4 = 0;

    *trivial = (acl_is_trivial_np(acl, &t4) == 0 && t4 != 0);
  }
  else
#endif
  {
    /* user, group and other: what the mode already says. */
    int count = 0;
    acl_entry_t entry;
    int r = acl_get_entry(acl, ACL_FIRST_ENTRY, &entry);

    while (r > 0) {
      count++;
      r = acl_get_entry(acl, ACL_NEXT_ENTRY, &entry);
    }
    *trivial = (count <= 3);
  }
  acl_free(t);
  acl_free(acl);
  return YES;
}

- (BOOL)setACLText:(NSString *)text error:(NSError **)error
{
  const char *fs = [_path fileSystemRepresentation];
  acl_type_t type = aclTypeForPath(fs);
  acl_t acl = acl_from_text([text UTF8String]);
  int e;

  if (acl == NULL) {
    if (error) {
      *error = posixError(errno != 0 ? errno : EINVAL, _path);
    }
    return NO;
  }
  /* acl_valid() knows only POSIX ACLs; FreeBSD checks an NFSv4 one against
   * the file it is for. */
#if defined(__FreeBSD__)
  BOOL invalid = (acl_valid_file_np(fs, type, acl) != 0);
#else
  BOOL invalid = (acl_valid(acl) != 0);
#endif
  if (invalid || acl_set_file(fs, type, acl) != 0) {
    e = errno;
    acl_free(acl);
    if (error) {
      *error = posixError(e, _path);
    }
    return NO;
  }
  acl_free(acl);
  [self reload];
  return YES;
}

#endif

@end
