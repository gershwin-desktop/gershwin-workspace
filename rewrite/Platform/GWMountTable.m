/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The table reader and the classifier of the volume pipeline (design
 * note 3), written from the getmntent(3), getfsstat(2), statfs(2) and
 * udev label directory documentation. */

#import "GWFileSystemTools.h"
#import "GWVolumes.h"

#include <dirent.h>
#include <limits.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <unistd.h>

#if defined(__linux__)
#include <fcntl.h>
#include <mntent.h>
#include <poll.h>
#include <sys/vfs.h>
#elif defined(__NetBSD__)
#include <sys/statvfs.h>
#elif !defined(_WIN32)
#include <sys/mount.h>
#include <sys/param.h>
#endif

GWSystem GWCurrentSystem(void)
{
#if defined(__linux__)
  return GWSystemLinux;
#elif defined(__FreeBSD__) || defined(__DragonFly__)
  return GWSystemFreeBSD;
#elif defined(__OpenBSD__)
  return GWSystemOpenBSD;
#elif defined(__NetBSD__)
  return GWSystemNetBSD;
#elif defined(_WIN32)
  return GWSystemWindows;
#else
  return GWSystemOther;
#endif
}

#pragma mark Table (S-PLAT-601)

@implementation GWMountEntry

- (instancetype)initWithMountPoint:(NSString *)mountPoint
                            device:(NSString *)device
                    fileSystemType:(NSString *)type
                           options:(NSString *)options
{
  self = [super init];
  if (self != nil) {
    _mountPoint = [mountPoint copy];
    _device = [device copy];
    _fileSystemType = [type copy];
    _options = [options copy];
  }
  return self;
}

- (NSString *)description
{
  return [NSString stringWithFormat:@"%@ on %@ (%@)", _device, _mountPoint, _fileSystemType];
}

/* The table writes a space, tab, newline or backslash in a field as a
 * backslash and three octal digits; the bytes are UTF-8 underneath. */
static NSString *unescapedField(NSString *field)
{
  NSData *raw = [field dataUsingEncoding:NSUTF8StringEncoding];
  const unsigned char *in = [raw bytes];
  NSUInteger length = [raw length], i;
  NSMutableData *out = [NSMutableData dataWithCapacity:length];

  for (i = 0; i < length; i++) {
    unsigned char c = in[i];
    if (c == '\\' && i + 3 < length && in[i + 1] >= '0' && in[i + 1] <= '3' && in[i + 2] >= '0' &&
        in[i + 2] <= '7' && in[i + 3] >= '0' && in[i + 3] <= '7') {
      c = (unsigned char)(((in[i + 1] - '0') * 64) + ((in[i + 2] - '0') * 8) + (in[i + 3] - '0'));
      i += 3;
    }
    [out appendBytes:&c length:1];
  }
  field = [[NSString alloc] initWithData:out encoding:NSUTF8StringEncoding];
  return field != nil ? field
                      : [[NSString alloc] initWithData:out encoding:NSISOLatin1StringEncoding];
}

+ (NSArray *)entriesFromTable:(NSString *)table
{
  NSMutableArray *entries = [NSMutableArray array];
  NSCharacterSet *blanks = [NSCharacterSet whitespaceCharacterSet];

  for (NSString *line in [table componentsSeparatedByString:@"\n"]) {
    NSMutableArray *fields = [NSMutableArray array];

    if ([line hasPrefix:@"#"]) {
      continue;
    }
    for (NSString *field in [line componentsSeparatedByCharactersInSet:blanks]) {
      if ([field length] > 0) {
        [fields addObject:field];
      }
    }
    if ([fields count] < 3) {
      continue;
    }
    [entries addObject:[[GWMountEntry alloc]
                           initWithMountPoint:unescapedField([fields objectAtIndex:1])
                                       device:unescapedField([fields objectAtIndex:0])
                               fileSystemType:[fields objectAtIndex:2]
                                      options:[fields count] > 3 ? [fields objectAtIndex:3] : @""]];
  }
  return entries;
}

/* Every reader keeps its own buffers: the table is read on the watcher
 * threads of each volume list and on the main thread at once, and the
 * plain getmntent(3) and getmntinfo(3) share one buffer per process, so
 * concurrent reads garbled each other's entries (a disk still mounted
 * looked removed). */
+ (NSArray *)currentEntries
{
  NSMutableArray *entries = [NSMutableArray array];
#if defined(__linux__)
  /* The live table: the only one the watcher can wait on, and reading it
   * never touches a mount point, so a hung network mount cannot block. */
  FILE *table = setmntent("/proc/self/mounts", "r");
  struct mntent entry;
  char line[4 * PATH_MAX];

  if (table == NULL) {
    return entries;
  }
  while (getmntent_r(table, &entry, line, sizeof(line)) != NULL) {
    NSString *mountPoint =
        [[NSFileManager defaultManager] stringWithFileSystemRepresentation:entry.mnt_dir
                                                                    length:strlen(entry.mnt_dir)];
    NSString *device = [NSString stringWithUTF8String:entry.mnt_fsname];
    [entries addObject:[[GWMountEntry alloc]
                           initWithMountPoint:mountPoint
                                       device:device != nil ? device : @""
                               fileSystemType:[NSString stringWithUTF8String:entry.mnt_type]
                                      options:[NSString stringWithUTF8String:entry.mnt_opts]]];
  }
  endmntent(table);
#elif defined(__NetBSD__)
  /* ST_NOWAIT answers from the kernel's cache instead of asking every
   * file system, so a hung server cannot block the read.  Room for a few
   * mounts more than were counted, in case one arrives in between. */
  int count = getvfsstat(NULL, 0, ST_NOWAIT), i;
  size_t room = count > 0 ? (size_t)count + 8 : 0;
  struct statvfs *mounts = room > 0 ? calloc(room, sizeof(*mounts)) : NULL;

  count = mounts != NULL ? getvfsstat(mounts, room * sizeof(*mounts), ST_NOWAIT) : 0;
  for (i = 0; i < count; i++) {
    [entries
        addObject:[[GWMountEntry alloc]
                      initWithMountPoint:[NSString stringWithUTF8String:mounts[i].f_mntonname]
                                  device:[NSString stringWithUTF8String:mounts[i].f_mntfromname]
                          fileSystemType:[NSString stringWithUTF8String:mounts[i].f_fstypename]
                                 options:@""]];
  }
  free(mounts);
#elif !defined(_WIN32)
  /* MNT_NOWAIT answers from the kernel's cache instead of asking every
   * file system, so a hung server cannot block the read.  Room for a few
   * mounts more than were counted, in case one arrives in between. */
  int count = getfsstat(NULL, 0, MNT_NOWAIT), i;
  size_t room = count > 0 ? (size_t)count + 8 : 0;
  struct statfs *mounts = room > 0 ? calloc(room, sizeof(*mounts)) : NULL;

  count = mounts != NULL ? getfsstat(mounts, room * sizeof(*mounts), MNT_NOWAIT) : 0;
  for (i = 0; i < count; i++) {
    [entries
        addObject:[[GWMountEntry alloc]
                      initWithMountPoint:[NSString stringWithUTF8String:mounts[i].f_mntonname]
                                  device:[NSString stringWithUTF8String:mounts[i].f_mntfromname]
                          fileSystemType:[NSString stringWithUTF8String:mounts[i].f_fstypename]
                                 options:(mounts[i].f_flags & MNT_RDONLY) ? @"ro" : @"rw"]];
  }
  free(mounts);
#endif
  return entries;
}

- (NSString *)fuseProgram
{
  if ([_fileSystemType isEqual:@"fuse"] || [_fileSystemType isEqual:@"fuseblk"] ||
      [_fileSystemType isEqual:@"fusefs"]) {
    return @"";
  }
  if ([_fileSystemType hasPrefix:@"fuse."]) {
    return [_fileSystemType substringFromIndex:5];
  }
  if ([_fileSystemType hasPrefix:@"fusefs."]) {
    return [_fileSystemType substringFromIndex:7];
  }
  return nil;
}

@end

BOOL GWIsPseudoFileSystem(NSString *type)
{
  static NSSet *pseudo;

  if (pseudo == nil) {
    pseudo = [NSSet setWithObjects:@"proc", @"sysfs", @"devtmpfs", @"devpts", @"tmpfs",
                                   @"securityfs", @"cgroup", @"cgroup2", @"pstore", @"bpf",
                                   @"debugfs", @"tracefs", @"configfs", @"fusectl", @"mqueue",
                                   @"hugetlbfs", @"autofs", @"binfmt_misc", @"rpc_pipefs",
                                   @"efivarfs", @"nsfs", @"ramfs", @"rootfs", @"selinuxfs", @"nfsd",
                                   @"overlay", @"devfs", @"fdescfs", @"procfs", @"linprocfs",
                                   @"linsysfs", @"kernfs", @"ptyfs", @"mfs", @"swap", @"none", nil];
  }
  return type == nil || [pseudo containsObject:type];
}

static BOOL IsNetworkFileSystemType(NSString *type)
{
  static NSSet *networkTypes;
  if (networkTypes == nil) {
    networkTypes = [NSSet setWithObjects:@"nfs", @"nfs4", @"cifs", @"smbfs", @"smb3", @"afpfs",
                                         @"davfs", @"9p", @"ncpfs", @"ceph", @"afs", @"coda", nil];
  }
  return [networkTypes containsObject:type];
}

/* The FUSE programs that reach a server.  Every other FUSE program serves
 * something local (a document portal, a union of folders, a phone, a file
 * system the kernel lacks), so it is no share: such a mount had worn the
 * globe and appeared on the desktop as if it were one. */
static BOOL IsNetworkFUSEProgram(NSString *program)
{
  static NSSet *networkPrograms;
  if (networkPrograms == nil) {
    networkPrograms = [NSSet
        setWithObjects:@"sshfs", @"rclone", @"curlftpfs", @"ftpfs", @"s3fs", @"gcsfuse", @"goofys",
                       @"smbnetfs", @"httpfs", @"httpfs2", @"afpfs", @"afp_client", @"davfs2",
                       @"wdfs", @"webdavfs", @"glusterfs", @"ceph-fuse", @"blobfuse", @"blobfuse2",
                       @"onedriver", @"google-drive-ocamlfuse", @"dropbox-fuse", nil];
  }
  return program != nil && [networkPrograms containsObject:program];
}

GWMountEntry *GWMountEntryOwningPath(NSString *path, NSArray *entries)
{
  GWMountEntry *best = nil;
  NSUInteger bestLength = 0;

  for (GWMountEntry *entry in entries) {
    NSString *point = [entry mountPoint];
    NSUInteger length = [point length];
    BOOL prefix = [point isEqual:@"/"] || [path isEqual:point] ||
                  [path hasPrefix:[point stringByAppendingString:@"/"]];
    /* ">=": a later mount over the same point hides the earlier one. */
    if (prefix && (best == nil || length >= bestLength)) {
      best = entry;
      bestLength = length;
    }
  }
  return best;
}

/* Whether a file system was mounted or unmounted since the last time this
 * was asked, where the system can say so without reading the table: the
 * kernel marks its mount table when it changes, and asking takes the mark
 * off.  Called with the table's lock held. */
#if defined(__linux__)
static int MountTableMark = -2;
#endif

static BOOL MountTableChanged(void)
{
#if defined(__linux__)
  if (MountTableMark == -2) {
    MountTableMark = open("/proc/self/mounts", O_RDONLY | O_CLOEXEC);
  }
  int table = MountTableMark;
  if (table < 0) {
    return NO;
  }
  struct pollfd mark = { table, POLLPRI, 0 };
  return poll(&mark, 1, 0) > 0 && (mark.revents & (POLLERR | POLLPRI)) != 0;
#else
  return NO;
#endif
}

/* Whether MountTableChanged can tell; asked after it. */
static BOOL MountTableTellsChanges(void)
{
#if defined(__linux__)
  return MountTableMark >= 0;
#else
  return NO;
#endif
}

/* Any FUSE program can stop answering, whatever it serves; so can a
 * network file system the kernel speaks itself. */
static BOOL EntryCanStall(GWMountEntry *entry)
{
  return entry != nil && ![[entry mountPoint] isEqual:@"/"] &&
         ([entry fuseProgram] != nil || IsNetworkFileSystemType([entry fileSystemType]));
}

@implementation GWStallingMountIndex {
  NSArray *_entries;
  BOOL _anyStalls;
  NSSet *_mountPoints;
  NSMutableDictionary *_byFolder; /* folder -> mount point or NSNull */
  NSLock *_lock;
  NSUInteger _walks;
}

/* The folders remembered at most; past it the oldest answers are let go
 * all at once, which costs one walk for each folder asked again. */
static const NSUInteger FolderAnswerLimit = 4096;

- (instancetype)initWithEntries:(NSArray *)entries
{
  self = [super init];
  if (self != nil) {
    _entries = [entries copy];
    NSMutableSet *points = [NSMutableSet set];
    for (GWMountEntry *entry in _entries) {
      _anyStalls = _anyStalls || EntryCanStall(entry);
      if ([entry mountPoint] != nil) {
        [points addObject:[entry mountPoint]];
      }
    }
    _mountPoints = [points copy];
    _byFolder = [[NSMutableDictionary alloc] init];
    _lock = [[NSLock alloc] init];
  }
  return self;
}

- (NSUInteger)walks
{
  [_lock lock];
  NSUInteger walks = _walks;
  [_lock unlock];
  return walks;
}

- (NSString *)walkForPath:(NSString *)path
{
  _walks++;
  GWMountEntry *entry = GWMountEntryOwningPath(path, _entries);
  return EntryCanStall(entry) ? [entry mountPoint] : nil;
}

- (NSString *)mountPointOfPath:(NSString *)path
{
  if (!_anyStalls) {
    return nil;
  }
  [_lock lock];
  id answer;
  /* A mount point is on its own volume, not on its folder's; so is a path
   * written with a slash at its end, which names no folder to share. */
  NSString *folder = [path stringByDeletingLastPathComponent];
  if ([_mountPoints containsObject:path] || [path hasSuffix:@"/"] || [folder length] == 0) {
    answer = [self walkForPath:path];
  }
  else {
    answer = [_byFolder objectForKey:folder];
    if (answer == nil) {
      /* Every item in a folder that is no mount point is on the volume a
       * name in that folder would be on. */
      answer = [self walkForPath:path] ?: (id)[NSNull null];
      if ([_byFolder count] >= FolderAnswerLimit) {
        [_byFolder removeAllObjects];
      }
      [_byFolder setObject:answer forKey:folder];
    }
    if (answer == [NSNull null]) {
      answer = nil;
    }
  }
  [_lock unlock];
  return answer;
}

@end

NSString *GWStallingMountPointOfPath(NSString *path)
{
  static GWStallingMountIndex *index;
  static NSTimeInterval readAt;
  GWStallingMountIndex *current;

  /* Asked before many file system calls, so the table is read only when
   * the system says it changed: a folder window opened right after a share
   * was mounted must know at once that it shows a share.  Where the system
   * cannot say, the table is read at most once a second and a share
   * mounted within that second is guarded a moment later.  A table read
   * anew gets a new index, so no answer outlives its table (S-PLAT-614). */
  @synchronized([GWMountEntry class]) {
    BOOL changed = MountTableChanged();
    if (index == nil || changed ||
        (!MountTableTellsChanges() && [NSDate timeIntervalSinceReferenceDate] - readAt > 1.0)) {
      index = [[GWStallingMountIndex alloc] initWithEntries:[GWMountEntry currentEntries]];
      readAt = [NSDate timeIntervalSinceReferenceDate];
    }
    current = index;
  }
  return [current mountPointOfPath:path];
}

NSString *GWFileSystemTypeOfPath(NSString *path)
{
#if defined(__linux__)
  static const struct {
    unsigned long magic;
    const char *name;
  } names[] = { { 0xEF53, "ext4" },         { 0xFF534D42, "cifs" },    { 0xFE534D42, "smb3" },
                { 0x6969, "nfs" },          { 0x4d44, "vfat" },        { 0x2011BAB0, "exfat" },
                { 0x5346544e, "ntfs" },     { 0x7366746e, "ntfs3" },   { 0x9123683E, "btrfs" },
                { 0x58465342, "xfs" },      { 0x01021994, "tmpfs" },   { 0x65735546, "fuse" },
                { 0x9660, "iso9660" },      { 0x15013346, "udf" },     { 0x482b, "hfsplus" },
                { 0x73717368, "squashfs" }, { 0x794c7630, "overlay" }, { 0x2fc12fc1, "zfs" } };
  struct statfs info;
  size_t i;

  if (statfs([path fileSystemRepresentation], &info) != 0) {
    return nil;
  }
  for (i = 0; i < sizeof(names) / sizeof(names[0]); i++) {
    if ((unsigned long)info.f_type == names[i].magic) {
      return [NSString stringWithUTF8String:names[i].name];
    }
  }
  return nil;
#elif defined(__NetBSD__)
  struct statvfs info;

  if (statvfs([path fileSystemRepresentation], &info) != 0) {
    return nil;
  }
  return [NSString stringWithUTF8String:info.f_fstypename];
#elif !defined(_WIN32)
  struct statfs info;

  if (statfs([path fileSystemRepresentation], &info) != 0) {
    return nil;
  }
  return [NSString stringWithUTF8String:info.f_fstypename];
#else
  return nil;
#endif
}

NSArray *GWVolumeFolders(NSString *user)
{
  if ([user length] == 0) {
    return @[ @"/media", @"/Volumes" ];
  }
  return @[
    @"/media", @"/Volumes", [@"/run/media" stringByAppendingPathComponent:user],
    [@"/media" stringByAppendingPathComponent:user]
  ];
}

BOOL GWMountPointIsOfAnotherUser(NSString *mountPoint, NSString *user)
{
  for (NSString *base in @[ @"/media/", @"/run/media/" ]) {
    if (![mountPoint hasPrefix:base]) {
      continue;
    }
    NSArray *parts = [[mountPoint substringFromIndex:[base length]] pathComponents];
    /* Only /media/<name>/<volume> belongs to <name>; a mount directly under
     * /media is shared by everybody. */
    return [parts count] >= 2 && ![[parts objectAtIndex:0] isEqual:user];
  }
  return NO;
}

BOOL GWMountPointIsHidden(NSString *mountPoint)
{
  for (NSString *component in [mountPoint pathComponents]) {
    if ([component length] > 1 && [component hasPrefix:@"."]) {
      return YES;
    }
  }
  return NO;
}

static BOOL isDigit(unichar c)
{
  return c >= '0' && c <= '9';
}

static BOOL isLower(unichar c)
{
  return c >= 'a' && c <= 'z';
}

NSString *GWWholeDiskOfDevice(NSString *device, GWSystem system)
{
  NSString *directory = [device stringByDeletingLastPathComponent];
  NSString *name = [device lastPathComponent];
  NSUInteger length = [name length], letters = 0, digits;

  if (![directory isEqual:@"/dev"] || length == 0) {
    return device; /* a label path or no device at all */
  }
  if (system == GWSystemLinux) {
    NSUInteger start = length;
    while (start > 0 && isDigit([name characterAtIndex:start - 1])) {
      start--;
    }
    if (start == length || start == 0) {
      return device;
    }
    /* nvme0n1p2, mmcblk0p1, loop0p1: the partition follows a "p" after a
     * digit; sdb1, vda2, xvda1: it follows the disk's letters. */
    if (start >= 2 && [name characterAtIndex:start - 1] == 'p' &&
        isDigit([name characterAtIndex:start - 2])) {
      return [directory stringByAppendingPathComponent:[name substringToIndex:start - 1]];
    }
    if ([name hasPrefix:@"sd"] || [name hasPrefix:@"hd"] || [name hasPrefix:@"vd"] ||
        [name hasPrefix:@"xvd"]) {
      return [directory stringByAppendingPathComponent:[name substringToIndex:start]];
    }
    return device;
  }
  while (letters < length && isLower([name characterAtIndex:letters])) {
    letters++;
  }
  digits = letters;
  while (digits < length && isDigit([name characterAtIndex:digits])) {
    digits++;
  }
  if (letters == 0 || digits == letters || digits == length) {
    return device;
  }
  if (system == GWSystemFreeBSD) {
    /* da0s1a (slice and partition), da0p2 (GPT partition) */
    unichar kind = [name characterAtIndex:digits];
    if ((kind == 's' || kind == 'p') && digits + 1 < length &&
        isDigit([name characterAtIndex:digits + 1])) {
      return [directory stringByAppendingPathComponent:[name substringToIndex:digits]];
    }
    return device;
  }
  /* OpenBSD and NetBSD: sd0a to sd0p, one letter per partition. */
  if (digits + 1 == length && [name characterAtIndex:digits] >= 'a' &&
      [name characterAtIndex:digits] <= 'p') {
    return [directory stringByAppendingPathComponent:[name substringToIndex:digits]];
  }
  return device;
}

static int hexValue(unichar c)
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

NSString *GWLabelFromEntryName(NSString *entryName)
{
  NSData *raw = [entryName dataUsingEncoding:NSUTF8StringEncoding];
  const unsigned char *in = [raw bytes];
  NSUInteger length = [raw length], i;
  NSMutableData *out = [NSMutableData dataWithCapacity:length];
  NSString *label;

  for (i = 0; i < length; i++) {
    unsigned char c = in[i];
    if (c == '\\' && i + 3 < length && in[i + 1] == 'x' && hexValue(in[i + 2]) >= 0 &&
        hexValue(in[i + 3]) >= 0) {
      c = (unsigned char)((hexValue(in[i + 2]) * 16) + hexValue(in[i + 3]));
      i += 3;
    }
    [out appendBytes:&c length:1];
  }
  label = [[NSString alloc] initWithData:out encoding:NSUTF8StringEncoding];
  return label != nil ? label : entryName;
}

NSArray *GWLabelDirectories(GWSystem system)
{
  switch (system) {
    case GWSystemLinux:
      return @[ @"/dev/disk/by-label" ];
    case GWSystemFreeBSD:
      /* GEOM's label classes, one directory per file system type. */
      return @[
        @"/dev/msdosfs", @"/dev/ufs", @"/dev/ext2fs", @"/dev/ntfs", @"/dev/iso9660", @"/dev/label"
      ];
    default:
      return @[];
  }
}

/* Cuts label to the longest run of whole characters the tool's file system
 * takes. */
static NSString *CutLabel(NSString *label, const GWFileSystemTool *tool)
{
  NSUInteger end = 0;

  while (end < [label length]) {
    NSRange next = [label rangeOfComposedCharacterSequenceAtIndex:end];
    NSString *head = [label substringToIndex:NSMaxRange(next)];
    if (GWLabelLength(tool, [head UTF8String]) > tool->labelMax) {
      break;
    }
    end = NSMaxRange(next);
  }
  return [label substringToIndex:end];
}

NSString *GWVolumeLabelForName(NSString *name, NSString *type, GWSystem system)
{
  const GWFileSystemTool *tool = GWFileSystemToolFor([type UTF8String], 1u << system);
  NSCharacterSet *space = [NSCharacterSet whitespaceCharacterSet];
  NSMutableString *label = [NSMutableString string];
  NSString *plain;

  if (tool == NULL || name == nil) {
    return nil;
  }
  plain = [[name componentsSeparatedByCharactersInSet:[NSCharacterSet controlCharacterSet]]
      componentsJoinedByString:@""];
  if (tool->labelText != GWLabelAnyText) {
    /* Accents go, "u" stays: the letter is what other systems show. */
    plain = [[[plain decomposedStringWithCanonicalMapping]
        componentsSeparatedByCharactersInSet:[NSCharacterSet nonBaseCharacterSet]]
        componentsJoinedByString:@""];
  }
  if (tool->labelText == GWLabelFATText) {
    plain = [plain uppercaseString];
  }
  plain = [plain stringByTrimmingCharactersInSet:space];
  for (NSUInteger i = 0; i < [plain length];) {
    NSRange one = [plain rangeOfComposedCharacterSequenceAtIndex:i];
    NSString *character = [plain substringWithRange:one];
    /* A character the file system refuses becomes an underscore, so the
     * name keeps its shape. */
    BOOL taken = GWLabelIsValid(tool, [[@"A" stringByAppendingString:character] UTF8String]);
    [label appendString:taken ? character : @"_"];
    i = NSMaxRange(one);
  }
  if ([label hasPrefix:@"-"]) {
    [label replaceCharactersInRange:NSMakeRange(0, 1) withString:@"_"];
  }
  plain = [CutLabel(label, tool) stringByTrimmingCharactersInSet:space];
  return [plain length] > 0 ? plain : nil;
}

#pragma mark Classification (S-PLAT-601, S-PLAT-602, S-PLAT-610)

@interface GWVolume ()
@property (nonatomic, copy) NSString *mountPoint;
@property (nonatomic, copy) NSString *device;
@property (nonatomic, copy) NSString *wholeDisk;
@property (nonatomic, copy) NSString *fileSystemType;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *label;
@property (nonatomic) GWVolumeKind kind;
@property (nonatomic) BOOL removable;
@property (nonatomic) BOOL ejectable;
@property (nonatomic) BOOL isFUSE;
@property (nonatomic) BOOL readOnly;
@property (nonatomic) BOOL ofAnotherUser;
@end

@implementation GWVolume

- (BOOL)isEqual:(id)other
{
  GWVolume *volume = other;

  if (![other isKindOfClass:[GWVolume class]]) {
    return NO;
  }
  return [_mountPoint isEqual:[volume mountPoint]] && [_device isEqual:[volume device]] &&
         [_fileSystemType isEqual:[volume fileSystemType]] &&
         (_label == [volume label] || [_label isEqual:[volume label]]) && _kind == [volume kind];
}

- (NSUInteger)hash
{
  return [_mountPoint hash];
}

- (BOOL)userMounted
{
  /* An image another part of the system mounted outside the volume folders,
   * a loop device under /mnt, is a system mount the old application leaves
   * off the desktop; a disc through FUSE is listed wherever it is. */
  return ![_mountPoint isEqualToString:@"/"] &&
         (_removable || _kind == GWVolumeKindNetwork || (_kind == GWVolumeKindImage && _isFUSE));
}

- (BOOL)hidden
{
  return GWMountPointIsHidden(_mountPoint);
}

- (BOOL)warnsWhenRemoved
{
  return [self userMounted] && ![self hidden] && !_ofAnotherUser &&
         (_removable || _kind == GWVolumeKindImage) && _kind != GWVolumeKindNetwork;
}

- (BOOL)listedInSidebar
{
  /* A disc image is listed however it was mounted, also through FUSE,
   * which holds it on no device; a share through FUSE is not a disk. */
  return [self userMounted] && !_ofAnotherUser && ![self hidden] &&
         ([_device hasPrefix:@"/dev/"] || _kind == GWVolumeKindImage);
}

- (NSString *)description
{
  return [NSString stringWithFormat:@"<volume \"%@\" %@ on %@ kind %ld%@>", _name, _device,
                                    _mountPoint, (long)_kind, _removable ? @" removable" : @""];
}

@end

static long long statDevice(NSString *path)
{
  struct stat info;

  if (stat([path fileSystemRepresentation], &info) != 0) {
    return -1;
  }
  return (long long)info.st_dev;
}

@implementation GWVolumeClassifier {
  GWSystem _system;
  NSArray *_folders;
  NSString *_user;
  NSArray *_labelDirectories;
  NSDictionary *_labels; /* device path -> label, read when first needed */
}

- (instancetype)initWithSystem:(GWSystem)system
                          user:(NSString *)user
              labelDirectories:(NSArray *)labelDirectories
{
  self = [super init];
  if (self != nil) {
    _system = system;
    _folders = GWVolumeFolders(user);
    _user = [user copy];
    _labelDirectories = [labelDirectories copy];
    _deviceOfPath = ^long long(NSString *path)
    {
      return statDevice(path);
    };
  }
  return self;
}

- (void)forgetLabels
{
  _labels = nil;
}

/* The text of the link at path, nil for no link. */
static NSString *linkTarget(const char *path)
{
#if defined(_WIN32)
  return nil;
#else
  char target[PATH_MAX];
  ssize_t length = readlink(path, target, sizeof(target) - 1);

  if (length <= 0) {
    return nil;
  }
  target[length] = '\0';
  return [NSString stringWithUTF8String:target];
#endif
}

/* Read with the C library: the entry names hold backslashes, which
 * GNUstep's path methods may take for separators. */
static void readLabelDirectory(NSString *directory, NSMutableDictionary *labels)
{
  const char *base = [directory fileSystemRepresentation];
  DIR *folder = opendir(base);
  struct dirent *entry;

  if (folder == NULL) {
    return;
  }
  while ((entry = readdir(folder)) != NULL) {
    char path[PATH_MAX];
    NSString *label, *device;

    if (entry->d_name[0] == '.') {
      continue;
    }
    label = GWLabelFromEntryName([NSString stringWithUTF8String:entry->d_name]);
    if (label == nil) {
      continue;
    }
    snprintf(path, sizeof(path), "%s/%s", base, entry->d_name);
    /* GEOM's entries are devices of their own, which a mount may name. */
    [labels setObject:label forKey:[NSString stringWithUTF8String:path]];
    /* Linux's link to the device, usually as "../../sdb1". */
    device = linkTarget(path);
    if (device != nil && ![device hasPrefix:@"/"]) {
      device = [directory stringByAppendingPathComponent:device];
    }
    if (device != nil) {
      [labels setObject:label forKey:[device stringByStandardizingPath]];
    }
  }
  closedir(folder);
}

- (NSDictionary *)labels
{
  NSMutableDictionary *labels;

  if (_labels != nil) {
    return _labels;
  }
  labels = [NSMutableDictionary dictionary];
  for (NSString *directory in _labelDirectories) {
    readLabelDirectory(directory, labels);
  }
  _labels = labels;
  return _labels;
}

- (NSString *)labelOfDevice:(NSString *)device
{
  NSString *label;

  if (device == nil) {
    return nil;
  }
  label = [[self labels] objectForKey:device];
#if !defined(_WIN32)
  /* A mount may name the device through a link of its own. */
  if (label == nil) {
    char resolved[PATH_MAX];
    if (realpath([device fileSystemRepresentation], resolved) != NULL) {
      label = [[self labels] objectForKey:[NSString stringWithUTF8String:resolved]];
    }
  }
#endif
  return label;
}

- (BOOL)isUnderVolumeFolder:(NSString *)mountPoint
{
  for (NSString *folder in _folders) {
    if ([mountPoint hasPrefix:[folder stringByAppendingString:@"/"]]) {
      return YES;
    }
  }
  return NO;
}

- (BOOL)isImageDevice:(NSString *)device
{
  NSString *name;

  if (![device hasPrefix:@"/dev/"]) {
    return NO;
  }
  name = [device lastPathComponent];
  if (_system == GWSystemLinux) {
    /* loop is where Linux attaches images; its md is software RAID. */
    return [name hasPrefix:@"loop"];
  }
  return [name hasPrefix:@"md"] || [name hasPrefix:@"vnd"] || [name hasPrefix:@"svnd"];
}

- (GWVolume *)volumeFromEntry:(GWMountEntry *)entry
{
  static NSSet *imagePrograms;
  GWVolume *volume = [[GWVolume alloc] init];
  NSString *program = [entry fuseProgram];
  NSString *type = [entry fileSystemType];

  if (imagePrograms == nil) {
    imagePrograms =
        [NSSet setWithObjects:@"fuseiso", @"darling-dmg", @"apfs-fuse", @"squashfuse",
                              @"archivemount" /* an archive mounted read-only (S-OPS-707) */, nil];
  }
  [volume setMountPoint:[entry mountPoint]];
  [volume setDevice:[entry device]];
  [volume setFileSystemType:type];
  [volume setWholeDisk:GWWholeDiskOfDevice([entry device], _system)];
  [volume setIsFUSE:program != nil];
  [volume setReadOnly:[[[entry options] componentsSeparatedByString:@","] containsObject:@"ro"]];
  [volume setRemovable:[self isUnderVolumeFolder:[entry mountPoint]]];
  [volume setOfAnotherUser:GWMountPointIsOfAnotherUser([entry mountPoint], _user)];
  if ([imagePrograms containsObject:program]) {
    /* A disc wherever it is mounted, also before the application ran. */
    [volume setKind:GWVolumeKindImage];
    [volume setRemovable:YES];
  }
  else if (IsNetworkFUSEProgram(program) || IsNetworkFileSystemType(type)) {
    [volume setKind:GWVolumeKindNetwork];
  }
  else if ([self isImageDevice:[entry device]]) {
    [volume setKind:GWVolumeKindImage];
  }
  else if ([[entry device] hasPrefix:@"/dev/"]) {
    [volume setKind:GWVolumeKindDisk];
  }
  else {
    [volume setKind:GWVolumeKindOther];
  }
  [volume setEjectable:[volume removable] && [volume kind] != GWVolumeKindNetwork &&
                       [volume kind] != GWVolumeKindOther];
  [volume setLabel:[self labelOfDevice:[entry device]]];
  [volume setName:[volume label] != nil ? [volume label] : [[entry mountPoint] lastPathComponent]];
  return volume;
}

- (BOOL)isStub:(GWVolume *)volume
{
  long long mine, parent;

  /* Only disks are checked: a status call on a network mount may hang. */
  if ([volume kind] != GWVolumeKindDisk || [volume isFUSE] || [[volume mountPoint] isEqual:@"/"] ||
      _deviceOfPath == nil) {
    return NO;
  }
  mine = _deviceOfPath([volume mountPoint]);
  parent = _deviceOfPath([[volume mountPoint] stringByDeletingLastPathComponent]);
  return mine >= 0 && mine == parent;
}

- (NSArray *)volumesFromEntries:(NSArray *)entries
{
  NSMutableArray *volumes = [NSMutableArray array];
  NSMutableDictionary *byPoint = [NSMutableDictionary dictionary];

  for (GWMountEntry *entry in entries) {
    GWVolume *volume;

    if (GWIsPseudoFileSystem([entry fileSystemType])) {
      continue;
    }
    volume = [self volumeFromEntry:entry];
    if ([self isStub:volume]) {
      continue;
    }
    /* A later mount over the same point hides the earlier one. */
    if ([byPoint objectForKey:[volume mountPoint]] != nil) {
      [volumes removeObject:[byPoint objectForKey:[volume mountPoint]]];
    }
    [byPoint setObject:volume forKey:[volume mountPoint]];
    [volumes addObject:volume];
  }
  return volumes;
}

@end
