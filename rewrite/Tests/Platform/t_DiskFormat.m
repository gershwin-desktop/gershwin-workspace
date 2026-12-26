/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Format Disk (Network.md 2.6, S-ISO-501 to S-ISO-505) on fixtures only:
 * which volumes are offered, the FAT name, the partition node and program
 * of each system, and the new partition table written into a regular
 * file.  No device is ever opened. */

#import "GWFileSystemTools.h"
#import "GWImageWrite.h"
#import "Testing.h"
#include <fcntl.h>
#include <unistd.h>

static GWVolume *Volume(NSString *device, NSString *point, NSString *type, NSString *options)
{
  GWVolumeClassifier *classifier = [[[GWVolumeClassifier alloc] initWithSystem:GWSystemLinux
                                                                          user:@"me"
                                                              labelDirectories:@[]] autorelease];
  GWMountEntry *entry = [[[GWMountEntry alloc] initWithMountPoint:point
                                                           device:device
                                                   fileSystemType:type
                                                          options:options] autorelease];
  return [classifier volumeFromEntry:entry];
}

static NSString *Partition(unsigned system, const char *disk)
{
  char path[64];
  if (GWImagePartitionPath(system, disk, path, sizeof(path)) != 0) {
    return nil;
  }
  return [NSString stringWithUTF8String:path];
}

static unsigned Little32(const unsigned char *p)
{
  return (unsigned)p[0] | ((unsigned)p[1] << 8) | ((unsigned)p[2] << 16) | ((unsigned)p[3] << 24);
}

static BOOL AllBytes(NSData *data, NSRange range, unsigned char value)
{
  const unsigned char *bytes = [data bytes];
  for (NSUInteger i = range.location; i < NSMaxRange(range); i++) {
    if (bytes[i] != value) {
      return NO;
    }
  }
  return YES;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_DiskFormat-%d", (int)getpid()]];
  NSFileManager *files = [NSFileManager defaultManager];
  [files createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:NULL];

  START_SET("S-ISO-501 Format Disk is offered for writable volumes on a disk device")
  PASS(GWVolumeCanBeFormatted(Volume(@"/dev/sdb1", @"/media/me/STICK", @"vfat", @"rw,nosuid")),
       "a writable volume of a disk");
  PASS(GWVolumeCanBeFormatted(Volume(@"/dev/loop3", @"/media/me/IMG", @"ext4", @"rw")),
       "a writable volume on a loop device is a volume on a block device too");
  PASS(Volume(@"/dev/sdb1", @"/media/me/RO", @"vfat", @"ro,nosuid").readOnly &&
           !GWVolumeCanBeFormatted(Volume(@"/dev/sdb1", @"/media/me/RO", @"vfat", @"ro,nosuid")),
       "not a volume mounted read-only");
  PASS(!GWVolumeCanBeFormatted(Volume(@"/dev/sda2", @"/", @"ext4", @"rw")),
       "not the startup volume");
  PASS(!GWVolumeCanBeFormatted(Volume(@"/dev/sda1", @"/boot/efi", @"vfat", @"rw")),
       "not a system volume");
  PASS(!GWVolumeCanBeFormatted(Volume(@"fuseiso", @"/media/me/CD", @"fuse.fuseiso", @"rw")),
       "not a disc image a FUSE program serves");
  PASS(!GWVolumeCanBeFormatted(Volume(@"server:/x", @"/media/me/NFS", @"nfs", @"rw")),
       "not a network share");
  PASS(!GWVolumeCanBeFormatted(nil), "nothing for no volume");
  END_SET("S-ISO-501 Format Disk is offered for writable volumes on a disk device")

  START_SET("S-ISO-502 the disk of a loop volume is found")
  NSString *sys = [root stringByAppendingPathComponent:@"sys"];
  [files createDirectoryAtPath:[sys stringByAppendingPathComponent:@"loop3"]
      withIntermediateDirectories:YES
                       attributes:nil
                            error:NULL];
  [@"131072\n" writeToFile:[sys stringByAppendingPathComponent:@"loop3/size"]
                atomically:NO
                  encoding:NSUTF8StringEncoding
                     error:NULL];
  GWDiskScanner *scanner = [[[GWDiskScanner alloc] initWithSystem:GWSystemLinux] autorelease];
  scanner.sysBlockPath = sys;
  scanner.swapsPath = @"/nonexistent";
  scanner.fstabPath = @"/nonexistent";
  scanner.tableReader = [[^NSArray *(void) {
    return @[ [[[GWMountEntry alloc] initWithMountPoint:@"/media/me/IMG"
                                                 device:@"/dev/loop3"
                                         fileSystemType:@"ext4"
                                                options:@"rw"] autorelease] ];
  } copy] autorelease];
  PASS([[scanner disks] count] == 0, "images are never written to a loop device (S-ISO-002)");
  scanner.includesLoopDevices = YES;
  GWDisk *loop = GWDiskWithVolumeAt([scanner disks], @"/media/me/IMG");
  PASS(loop != nil && [loop.device isEqual:@"/dev/loop3"] && loop.size == 64ULL << 20 &&
           [loop.volumes count] == 1,
       "formatting finds the loop device of the volume");
  PASS([loop refusalForFormatting] == nil, "and may format it although it is not removable");
  END_SET("S-ISO-502 the disk of a loop volume is found")

  START_SET("S-ISO-503 the name FAT keeps")
  PASS([GWDiskFATName(@"STICK") isEqual:@"STICK"], "a short name in capitals stays");
  PASS([GWDiskFATName(@"my stick: big") isEqual:@"MY STICK_ B"],
       "capitals, refused characters as underscores, eleven at most");
  PASS([GWDiskFATName(@"") isEqual:@"UNTITLED"] && [GWDiskFATName(nil) isEqual:@"UNTITLED"],
       "no name is UNTITLED");
  PASS([GWDiskFATName(@"\u00c4pfel") isEqual:@"APFEL"], "accents go, the letter stays");
  PASS(GWLabelIsValid(GWFileSystemToolFor("vfat", GWFileSystemOnLinux),
                      [GWDiskFATName(@"-x*y") UTF8String]),
       "the helper takes every name the application makes");
  END_SET("S-ISO-503 the name FAT keeps")

  START_SET("S-ISO-504 the new partition of each system")
  PASS([Partition(GWFileSystemOnLinux, "/dev/sdb") isEqual:@"/dev/sdb1"], "Linux: sdb1");
  PASS([Partition(GWFileSystemOnLinux, "/dev/mmcblk0") isEqual:@"/dev/mmcblk0p1"],
       "Linux: a disk named with a digit gets p1");
  PASS([Partition(GWFileSystemOnLinux, "/dev/loop3") isEqual:@"/dev/loop3p1"], "Linux: loop3p1");
  PASS([Partition(GWFileSystemOnFreeBSD, "/dev/da0") isEqual:@"/dev/da0s1"], "FreeBSD: slice 1");
  PASS([Partition(GWFileSystemOnOpenBSD, "/dev/rsd1c") isEqual:@"/dev/rsd1i"],
       "OpenBSD: the raw node of the first foreign partition, i");
  PASS(Partition(GWFileSystemOnLinux, "/etc/passwd") == nil, "nothing outside /dev");
  const char *argv[10];
  NSMutableArray *words = [NSMutableArray array];
  const GWFATFormatter *onLinux = GWFATFormatterFor(GWFileSystemOnLinux);
  int count =
      GWFileSystemCommand("/sbin/mkfs.vfat", onLinux->arguments, "/dev/sdb1", "STICK", argv, 10);
  for (int i = 0; i < count; i++) {
    [words addObject:[NSString stringWithUTF8String:argv[i]]];
  }
  PASS(strcmp(onLinux->program, "mkfs.vfat") == 0 &&
           [words isEqual:(@[ @"/sbin/mkfs.vfat", @"-F", @"32", @"-n", @"STICK", @"/dev/sdb1" ])],
       "Linux makes FAT32 with mkfs.vfat -F 32 -n NAME PARTITION (%s)",
       [[words description] UTF8String]);
  PASS(strcmp(GWFATFormatterFor(GWFileSystemOnFreeBSD)->program, "newfs_msdos") == 0 &&
           strcmp(GWFATFormatterFor(GWFileSystemOnFreeBSD)->arguments[2], "-L") == 0 &&
           GWFATFormatterFor(GWFileSystemOnOpenBSD) == GWFATFormatterFor(GWFileSystemOnFreeBSD),
       "the BSDs with newfs_msdos -F 32 -L");
  PASS(GWFATFormatterFor(0) == NULL, "no program for another system");
  END_SET("S-ISO-504 the new partition of each system")

  START_SET("S-ISO-505 the new partition table")
  NSString *path = [root stringByAppendingPathComponent:@"disk.img"];
  unsigned long long size = 8ULL << 20;
  NSMutableData *full = [NSMutableData dataWithLength:(NSUInteger)size];
  memset([full mutableBytes], 0xAB, (size_t)size);
  [full writeToFile:path atomically:NO];
  int fd = open([path fileSystemRepresentation], O_RDWR);
  char error[256] = "";
  PASS(GWImagePrepareDisk(fd, size, 512, 1, error, sizeof(error)) == 0, "the table is written");
  close(fd);
  NSData *disk = [NSData dataWithContentsOfFile:path];
  const unsigned char *b = [disk bytes];
  PASS([disk length] == size, "the disk keeps its size");
  PASS(b[510] == 0x55 && b[511] == 0xAA, "sector 0 is a boot record");
  PASS(b[446] == 0 && b[450] == 0x0C, "one partition, FAT32 with LBA");
  PASS(Little32(b + 454) == 2048 && Little32(b + 458) == (unsigned)(size / 512) - 2048,
       "from 1 MiB to the end of the disk");
  PASS(Little32(b + 462) == 0 && Little32(b + 466) == 0 && Little32(b + 478) == 0,
       "no other partition");
  PASS(AllBytes(disk, NSMakeRange(512, (1 << 20) - 512), 0),
       "the rest of the first MiB is cleared (old tables and signatures)");
  PASS(AllBytes(disk, NSMakeRange((NSUInteger)size - (1 << 20), 1 << 20), 0),
       "the last MiB is cleared (a backup partition table)");
  PASS(AllBytes(disk, NSMakeRange(1 << 20, (NSUInteger)size - (2 << 20)), 0xAB),
       "nothing between is touched");
  fd = open([path fileSystemRepresentation], O_RDWR);
  PASS(GWImagePrepareDisk(fd, size, 512, 0, error, sizeof(error)) == 0 && b != NULL,
       "a disk that holds no partitions is only cleared");
  close(fd);
  disk = [NSData dataWithContentsOfFile:path];
  PASS(AllBytes(disk, NSMakeRange(0, 1 << 20), 0), "then sector 0 is empty too");
  fd = open([path fileSystemRepresentation], O_RDWR);
  PASS(GWImagePrepareDisk(fd, 1ULL << 20, 512, 1, error, sizeof(error)) != 0 && error[0] != 0,
       "a disk under 2 MiB is refused with a reason");
  close(fd);
  NSArray *arguments = GWDiskEraseArguments(@"/app/gwimagewrite", @"/dev/sdb", @"-STICK");
  PASS([arguments
           isEqual:(@[ @"-A", @"/app/gwimagewrite", @"--erase", @"-STICK", @"--", @"/dev/sdb" ])],
       "the helper gets the name and the disk as words of their own");
  END_SET("S-ISO-505 the new partition table")

  [files removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
