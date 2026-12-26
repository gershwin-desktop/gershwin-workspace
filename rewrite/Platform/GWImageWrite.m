/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The disks an image may be written to (S-ISO-001 to S-ISO-003), written
 * from the Linux sysfs block documentation, the FreeBSD geom(4) and the
 * OpenBSD sysctl(2) manuals.  Nothing here opens a device. */

#import "GWImageWrite.h"
#import "GWLocalization.h"

#include <sys/types.h>
#if defined(__FreeBSD__) || defined(__OpenBSD__) || defined(__NetBSD__) || defined(__DragonFly__)
#include <sys/sysctl.h>
#endif

BOOL GWIsDiskImagePath(NSString *path)
{
  NSDictionary *attributes;
  NSString *extension = [[path pathExtension] lowercaseString];

  if (![@[ @"iso", @"img", @"raw" ] containsObject:extension]) {
    return NO;
  }
  attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL];
  return [[attributes fileType] isEqual:NSFileTypeRegular] && [attributes fileSize] > 0 &&
         [[NSFileManager defaultManager] isReadableFileAtPath:path];
}

NSString *GWDiskSizeText(unsigned long long size)
{
  /* Decimal units, as the sizes printed on disks. */
  if (size >= 1000ULL * 1000 * 1000 * 1000) {
    return [NSString stringWithFormat:@"%.1f TB", (double)size / 1e12];
  }
  if (size >= 1000ULL * 1000 * 1000) {
    double gb = (double)size / 1e9;
    return gb >= 10 ? [NSString stringWithFormat:@"%.0f GB", gb]
                    : [NSString stringWithFormat:@"%.1f GB", gb];
  }
  return [NSString stringWithFormat:@"%.0f MB", (double)size / 1e6];
}

#pragma mark Disks

@interface GWDisk ()
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *wholeDisk;
@property (nonatomic, copy) NSString *device;
@property (nonatomic, copy) NSString *model;
@property (nonatomic) unsigned long long size;
@property (nonatomic) BOOL removable;
@property (nonatomic) BOOL readOnly;
@property (nonatomic) BOOL held;
@property (nonatomic, copy) NSString *systemReason;
@property (nonatomic, copy) NSArray *volumes;
@end

/* Where the system lives: a disk with one of these is never erased. */
static NSArray *SystemMountPoints(void)
{
  return @[ @"/", @"/boot", @"/boot/efi", @"/efi", @"/usr", @"/var" ];
}

@implementation GWDisk

- (NSString *)title
{
  NSString *name = [_model length] > 0 ? _model : _name;
  if (_size > 0) {
    return [NSString stringWithFormat:@"%@ (%@, %@)", name, GWDiskSizeText(_size), _device];
  }
  return [NSString stringWithFormat:@"%@ (%@)", name, _device];
}

- (NSString *)refusalForFormatting
{
  if (_systemReason != nil) {
    return _systemReason;
  }
  if (_held) {
    return GWLocalized(@"The system uses it for a volume group or a RAID.",
                       @"why a disk cannot take an image");
  }
  if (_readOnly) {
    return GWLocalized(@"It is read-only.", @"why a disk cannot take an image");
  }
  return nil;
}

- (NSString *)refusalForImageSize:(unsigned long long)size
{
  NSString *refusal = [self refusalForFormatting];
  if (refusal != nil) {
    return refusal;
  }
  if (!_removable) {
    return GWLocalized(@"It is not a removable disk.", @"why a disk cannot take an image");
  }
  if (_size > 0 && size > _size) {
    return [NSString stringWithFormat:GWLocalized(@"It is too small (%@) for the image (%@).",
                                                  @"why a disk cannot take an image: sizes"),
                                      GWDiskSizeText(_size), GWDiskSizeText(size)];
  }
  return nil;
}

@end

static NSString *ReadText(NSString *path)
{
  NSString *text = [NSString stringWithContentsOfFile:path
                                             encoding:NSUTF8StringEncoding
                                                error:NULL];
  return [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static BOOL HasEntries(NSString *directory)
{
  return [[[NSFileManager defaultManager] contentsOfDirectoryAtPath:directory
                                                              error:NULL] count] > 0;
}

@implementation GWDiskScanner {
  GWSystem _system;
}

- (instancetype)initWithSystem:(GWSystem)system
{
  self = [super init];
  if (self != nil) {
    _system = system;
    _sysBlockPath = @"/sys/block";
    _swapsPath = @"/proc/swaps";
    _fstabPath = @"/etc/fstab";
    _tableReader = ^NSArray *(void) {
      return [GWMountEntry currentEntries];
    };
    _geomText = ^NSString *(void) {
#if defined(__FreeBSD__) || defined(__DragonFly__)
      size_t length = 0;
      if (sysctlbyname("kern.geom.conftxt", NULL, &length, NULL, 0) == 0 && length > 0) {
        NSMutableData *data = [NSMutableData dataWithLength:length];
        if (sysctlbyname("kern.geom.conftxt", [data mutableBytes], &length, NULL, 0) == 0) {
          return [[NSString alloc] initWithBytes:[data bytes]
                                          length:strnlen([data bytes], length)
                                        encoding:NSUTF8StringEncoding];
        }
      }
#endif
      return nil;
    };
    _diskNames = ^NSString *(void) {
#if defined(__OpenBSD__)
      int mib[2] = { CTL_HW, HW_DISKNAMES };
      size_t length = 0;
      if (sysctl(mib, 2, NULL, &length, NULL, 0) == 0 && length > 0) {
        NSMutableData *data = [NSMutableData dataWithLength:length];
        if (sysctl(mib, 2, [data mutableBytes], &length, NULL, 0) == 0) {
          return [[NSString alloc] initWithBytes:[data bytes]
                                          length:strnlen([data bytes], length)
                                        encoding:NSUTF8StringEncoding];
        }
      }
#endif
      return nil;
    };
  }
  return self;
}

/* The devices that hold swap, from the kernel's list and from fstab. */
- (NSSet *)swapDevices
{
  NSMutableSet *devices = [NSMutableSet set];
  NSString *swaps = [NSString stringWithContentsOfFile:_swapsPath
                                              encoding:NSUTF8StringEncoding
                                                 error:NULL];
  NSString *fstab = [NSString stringWithContentsOfFile:_fstabPath
                                              encoding:NSUTF8StringEncoding
                                                 error:NULL];
  NSCharacterSet *blanks = [NSCharacterSet whitespaceCharacterSet];

  for (NSString *line in [swaps componentsSeparatedByString:@"\n"]) {
    if ([line hasPrefix:@"/dev/"]) {
      [devices addObject:[[line componentsSeparatedByCharactersInSet:blanks] firstObject]];
    }
  }
  for (NSString *line in [fstab componentsSeparatedByString:@"\n"]) {
    NSMutableArray *fields = [NSMutableArray array];
    for (NSString *field in [line componentsSeparatedByCharactersInSet:blanks]) {
      if ([field length] > 0) {
        [fields addObject:field];
      }
    }
    if ([fields count] >= 3 && [[fields firstObject] hasPrefix:@"/dev/"] &&
        ([[fields objectAtIndex:2] isEqual:@"swap"] ||
         [[fields objectAtIndex:1] isEqual:@"none"])) {
      [devices addObject:[fields firstObject]];
    }
  }
  return devices;
}

- (NSArray *)linuxDisks
{
  NSFileManager *files = [NSFileManager defaultManager];
  NSMutableArray *disks = [NSMutableArray array];
  NSArray *skipped = @[ @"loop", @"ram", @"zram", @"dm-", @"md", @"sr", @"fd", @"nbd" ];

  for (NSString *name in [[files contentsOfDirectoryAtPath:_sysBlockPath error:NULL]
           sortedArrayUsingSelector:@selector(compare:)]) {
    NSString *base = [_sysBlockPath stringByAppendingPathComponent:name];
    NSString *real = [base stringByResolvingSymlinksInPath];
    NSString *vendor = ReadText([base stringByAppendingPathComponent:@"device/vendor"]);
    NSString *model = ReadText([base stringByAppendingPathComponent:@"device/model"]);
    GWDisk *disk = [[GWDisk alloc] init];
    BOOL skip = NO;
    for (NSString *prefix in skipped) {
      skip = skip || ([name hasPrefix:prefix] &&
                      !(_includesLoopDevices && [prefix isEqualToString:@"loop"]));
    }
    if (skip) {
      continue;
    }
    disk.name = name;
    disk.wholeDisk = [@"/dev" stringByAppendingPathComponent:name];
    disk.device = disk.wholeDisk;
    /* sysfs counts 512-byte sectors whatever the disk's own size. */
    disk.size = (unsigned long long)[ReadText([base stringByAppendingPathComponent:@"size"])
                    longLongValue] *
                512ULL;
    disk.readOnly = [ReadText([base stringByAppendingPathComponent:@"ro"]) isEqual:@"1"];
    /* Many USB disks do not set the flag; their path through USB says it. */
    disk.removable = [ReadText([base stringByAppendingPathComponent:@"removable"]) isEqual:@"1"] ||
                     [real rangeOfString:@"/usb"].location != NSNotFound ||
                     [name hasPrefix:@"mmcblk"];
    if ([model length] > 0) {
      disk.model = [vendor length] > 0 && ![model hasPrefix:vendor]
                       ? [NSString stringWithFormat:@"%@ %@", vendor, model]
                       : model;
    }
    disk.held = HasEntries([base stringByAppendingPathComponent:@"holders"]);
    for (NSString *child in [files contentsOfDirectoryAtPath:base error:NULL]) {
      NSString *partition = [base stringByAppendingPathComponent:child];
      if ([files fileExistsAtPath:[partition stringByAppendingPathComponent:@"partition"]] &&
          HasEntries([partition stringByAppendingPathComponent:@"holders"])) {
        disk.held = YES;
      }
    }
    [disks addObject:disk];
  }
  return disks;
}

- (NSArray *)freeBSDDisks
{
  NSMutableArray *disks = [NSMutableArray array];

  /* "0 DISK da0 16008609792 512 hd 255 sc 63": the disks of the GEOM
   * configuration, whatever their partitions. */
  for (NSString *line in [_geomText() componentsSeparatedByString:@"\n"]) {
    NSArray *fields = [line componentsSeparatedByString:@" "];
    GWDisk *disk;
    if ([fields count] < 4 || ![[fields objectAtIndex:1] isEqual:@"DISK"]) {
      continue;
    }
    disk = [[GWDisk alloc] init];
    disk.name = [fields objectAtIndex:2];
    disk.wholeDisk = [@"/dev" stringByAppendingPathComponent:disk.name];
    disk.device = disk.wholeDisk;
    disk.size = (unsigned long long)[[fields objectAtIndex:3] longLongValue];
    disk.removable = [disk.name hasPrefix:@"da"] || [disk.name hasPrefix:@"mmcsd"];
    if ([disk.name hasPrefix:@"cd"] || [disk.name hasPrefix:@"md"]) {
      continue;
    }
    [disks addObject:disk];
  }
  return disks;
}

- (NSArray *)openBSDDisks
{
  NSMutableArray *disks = [NSMutableArray array];

  /* "sd0:3f2a...,sd1:,cd0:": the size needs the raw device, which needs
   * privileges; the helper checks it. */
  for (NSString *entry in [_diskNames() componentsSeparatedByString:@","]) {
    NSString *name = [[entry componentsSeparatedByString:@":"] firstObject];
    GWDisk *disk;
    if ([name length] == 0 || [name hasPrefix:@"cd"] || [name hasPrefix:@"vnd"] ||
        [name hasPrefix:@"rd"]) {
      continue;
    }
    disk = [[GWDisk alloc] init];
    disk.name = name;
    disk.wholeDisk = [@"/dev" stringByAppendingPathComponent:name];
    /* The raw node of the whole disk is the "c" partition. */
    disk.device = [NSString stringWithFormat:@"/dev/r%@c", name];
    disk.removable = [name hasPrefix:@"sd"];
    [disks addObject:disk];
  }
  return disks;
}

- (NSArray *)disks
{
  NSArray *disks;
  NSSet *swaps = [self swapDevices];
  NSArray *entries = _tableReader();
  NSArray *systemPoints = SystemMountPoints();
  GWVolumeClassifier *classifier = [[GWVolumeClassifier alloc] initWithSystem:_system
                                                                         user:NSUserName()
                                                             labelDirectories:@[]];

  switch (_system) {
    case GWSystemLinux:
      disks = [self linuxDisks];
      break;
    case GWSystemFreeBSD:
      disks = [self freeBSDDisks];
      break;
    case GWSystemOpenBSD:
      disks = [self openBSDDisks];
      break;
    default:
      disks = @[];
      break;
  }
  for (GWDisk *disk in disks) {
    NSMutableArray *volumes = [NSMutableArray array];
    for (GWMountEntry *entry in entries) {
      NSString *device = [entry device];
      if (![device hasPrefix:@"/dev/"]) {
        continue;
      }
      if (![GWWholeDiskOfDevice(device, _system) isEqual:disk.wholeDisk]) {
        NSString *real = [device stringByResolvingSymlinksInPath];
        if (![GWWholeDiskOfDevice(real, _system) isEqual:disk.wholeDisk]) {
          continue;
        }
      }
      if ([systemPoints containsObject:[entry mountPoint]] && disk.systemReason == nil) {
        disk.systemReason =
            [entry.mountPoint isEqual:@"/"]
                ? GWLocalized(@"It holds the startup volume.", @"why a disk cannot take an image")
                : [NSString stringWithFormat:GWLocalized(@"It holds the system folder %@.",
                                                         @"why a disk cannot take an image"),
                                             [entry mountPoint]];
      }
      [volumes addObject:[classifier volumeFromEntry:entry]];
    }
    for (NSString *swap in swaps) {
      if ([GWWholeDiskOfDevice(swap, _system) isEqual:disk.wholeDisk] && disk.systemReason == nil) {
        disk.systemReason =
            GWLocalized(@"The system uses it for swap.", @"why a disk cannot take an image");
      }
    }
    disk.volumes = volumes;
  }
  return disks;
}

@end

#pragma mark Unmounting before the write (S-ISO-102)

GWDisk *GWDiskWithVolumeAt(NSArray *disks, NSString *mountPoint)
{
  NSString *wanted = [mountPoint stringByStandardizingPath];
  if ([wanted length] == 0 || [wanted isEqualToString:@"/"]) {
    return nil;
  }
  for (GWDisk *disk in disks) {
    for (GWVolume *volume in disk.volumes) {
      if ([[volume.mountPoint stringByStandardizingPath] isEqualToString:wanted]) {
        return disk;
      }
    }
  }
  return nil;
}

BOOL GWUnmountDiskForWriting(GWVolumes *volumes, GWDisk *disk, NSString **message)
{
  for (GWVolume *volume in disk.volumes) {
    NSString *reason = nil;
    BOOL gone = YES;
    if ([volumes unmountVolume:volume force:NO error:&reason] == GWUnmountDone) {
      continue;
    }
    /* A race with a disk that was unmounted meanwhile: its mount point
     * left the table, so it counts as unmounted. */
    for (GWMountEntry *entry in volumes.tableReader()) {
      if ([[entry mountPoint] isEqual:[volume mountPoint]]) {
        gone = NO;
      }
    }
    if (!gone) {
      if (message != NULL) {
        *message = [NSString
            stringWithFormat:[reason length] > 0
                                 ? GWLocalized(@"The volume \"%@\" could not be unmounted: %@",
                                               @"image write failure: volume, reason")
                                 : GWLocalized(@"The volume \"%@\" could not be unmounted.",
                                               @"image write failure: volume"),
                             [volume name], reason];
      }
      return NO;
    }
  }
  return YES;
}

NSArray *GWImageWriteArguments(NSString *helper, NSString *image, NSString *device, BOOL verify)
{
  NSMutableArray *arguments = [NSMutableArray arrayWithObjects:@"-A", helper, nil];
  if (verify) {
    [arguments addObject:@"--verify"];
  }
  /* "--" so a file name can never be read as an option. */
  [arguments addObjectsFromArray:@[ @"--", image, device ]];
  return arguments;
}

BOOL GWVolumeCanBeFormatted(GWVolume *volume)
{
  return volume != nil && [volume.device hasPrefix:@"/dev/"] && !volume.isFUSE &&
         !volume.readOnly &&
         (volume.kind == GWVolumeKindDisk || volume.kind == GWVolumeKindImage) &&
         ![SystemMountPoints() containsObject:volume.mountPoint];
}

NSString *GWDiskFATName(NSString *name)
{
  return GWVolumeLabelForName(name ?: @"", @"vfat", GWSystemLinux) ?: @"UNTITLED";
}

NSArray *GWDiskEraseArguments(NSString *helper, NSString *device, NSString *label)
{
  /* The name is the word after --erase, so one that starts with a hyphen
   * is never read as an option. */
  return @[ @"-A", helper, @"--erase", label, @"--", device ];
}

#pragma mark The helper's output (S-ISO-203)

@implementation GWImageHelperOutput {
  NSString *_firstError;
  NSString *_lastOther;
}

- (BOOL)takeLine:(NSString *)line
{
  NSArray *fields;

  line = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  if ([line length] == 0) {
    return NO;
  }
  fields = [line componentsSeparatedByString:@" "];
  if ([fields count] == 4 && [[fields firstObject] isEqual:@"PROGRESS"]) {
    _phase = [[fields objectAtIndex:1] isEqual:@"verify"] ? GWImagePhaseVerify : GWImagePhaseWrite;
    _done = (unsigned long long)[[fields objectAtIndex:2] longLongValue];
    _total = (unsigned long long)[[fields objectAtIndex:3] longLongValue];
    return YES;
  }
  if ([line hasPrefix:@"ERROR "]) {
    if (_firstError == nil) {
      _firstError = [line substringFromIndex:6];
    }
    return NO;
  }
  _lastOther = line;
  return NO;
}

- (NSString *)errorForStatus:(int)status
{
  if (status == 0) {
    return nil;
  }
  return _firstError
             ?: (_lastOther
                     ?: [NSString stringWithFormat:GWLocalized(@"The helper ended with "
                                                               @"status %d.",
                                                               @"image write failure"),
                                                   status]);
}

@end
