/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Writing images to disks (Network.md part 2) on fixtures only: a fake
 * sysfs, GEOM text, disk names, mount tables and an injected unmount
 * runner.  The copy and the verification run on regular files; no device
 * is ever opened for writing. */

#import "GWImageWrite.h"
#import "ISOWriteState.h"
#import "Testing.h"
#include <fcntl.h>
#include <unistd.h>

static NSString *root;

static void Put(NSString *relative, NSString *text)
{
  NSString *path = [root stringByAppendingPathComponent:relative];
  [[NSFileManager defaultManager] createDirectoryAtPath:[path stringByDeletingLastPathComponent]
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  [text writeToFile:path atomically:NO encoding:NSUTF8StringEncoding error:NULL];
}

static void Folder(NSString *relative)
{
  [[NSFileManager defaultManager]
            createDirectoryAtPath:[root stringByAppendingPathComponent:relative]
      withIntermediateDirectories:YES
                       attributes:nil
                            error:NULL];
}

static GWMountEntry *Entry(NSString *device, NSString *point)
{
  return [[[GWMountEntry alloc] initWithMountPoint:point
                                            device:device
                                    fileSystemType:@"ext4"
                                           options:@"rw"] autorelease];
}

static GWDisk *Named(NSArray *disks, NSString *name)
{
  for (GWDisk *disk in disks) {
    if ([disk.name isEqual:name]) {
      return disk;
    }
  }
  return nil;
}

static int progressCalls;
static int CountProgress(void *context, int phase, unsigned long long done,
                         unsigned long long total)
{
  progressCalls++;
  return 0;
}

static int StopAtOnce(void *context, int phase, unsigned long long done, unsigned long long total)
{
  return 1;
}

int main(void)
{
  @autoreleasepool {
    NSFileManager *files = [NSFileManager defaultManager];
    root = [[NSTemporaryDirectory()
        stringByAppendingPathComponent:[NSString stringWithFormat:@"t_ImageWrite-%d",
                                                                  (int)getpid()]] retain];
    [files createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:NULL];
    GWDisk *stick = nil;
    __block NSArray *table = nil;
    char reason[256];

    START_SET("S-ISO-001 images")
    Put(@"a.iso", @"data");
    Put(@"b.IMG", @"data");
    Put(@"empty.iso", @"");
    Put(@"c.txt", @"data");
    Folder(@"folder.iso");
    PASS(GWIsDiskImagePath([root stringByAppendingPathComponent:@"a.iso"]) &&
             GWIsDiskImagePath([root stringByAppendingPathComponent:@"b.IMG"]),
         "iso and img files of any case qualify");
    PASS(!GWIsDiskImagePath([root stringByAppendingPathComponent:@"empty.iso"]) &&
             !GWIsDiskImagePath([root stringByAppendingPathComponent:@"c.txt"]) &&
             !GWIsDiskImagePath([root stringByAppendingPathComponent:@"folder.iso"]),
         "empty files, other extensions and folders do not");
    PASS([GWDiskSizeText(16008609792ULL) isEqual:@"16 GB"] &&
             [GWDiskSizeText(4700000000ULL) isEqual:@"4.7 GB"] &&
             [GWDiskSizeText(700000000ULL) isEqual:@"700 MB"],
         "sizes are decimal, as printed on disks");
    END_SET("S-ISO-001 images")

    START_SET("S-ISO-002, S-ISO-003 Linux disks")
    NSString *sys = [root stringByAppendingPathComponent:@"sys/block"];
    /* sda: the system disk; sdb: a USB stick without the removable flag;
     * sdc: read-only card; sdd: removable but held by the device mapper;
     * nvme0n1: fixed, with swap; loop0: never a disk. */
    Put(@"devices/pci0/ata1/sda/size", @"500118192\n");
    Put(@"devices/pci0/ata1/sda/removable", @"0\n");
    Put(@"devices/pci0/usb1/1-1/sdb/size", @"31266816\n");
    Put(@"devices/pci0/usb1/1-1/sdb/removable", @"0\n");
    Put(@"devices/pci0/usb1/1-1/sdb/device/vendor", @"SanDisk\n");
    Put(@"devices/pci0/usb1/1-1/sdb/device/model", @"Cruzer Blade\n");
    Put(@"devices/pci0/mmc/sdc/size", @"1000\n");
    Put(@"devices/pci0/mmc/sdc/removable", @"1\n");
    Put(@"devices/pci0/mmc/sdc/ro", @"1\n");
    Put(@"devices/pci0/x/sdd/size", @"1000\n");
    Put(@"devices/pci0/x/sdd/removable", @"1\n");
    Put(@"devices/pci0/x/sdd/sdd1/partition", @"1\n");
    Put(@"devices/pci0/x/sdd/sdd1/holders/dm-0", @"");
    Put(@"devices/pci0/nvme/nvme0n1/size", @"1000\n");
    Put(@"devices/virtual/loop0/size", @"1000\n");
    [files createDirectoryAtPath:sys withIntermediateDirectories:YES attributes:nil error:NULL];
    for (NSArray *link in @[
           @[ @"sda", @"pci0/ata1/sda" ], @[ @"sdb", @"pci0/usb1/1-1/sdb" ],
           @[ @"sdc", @"pci0/mmc/sdc" ], @[ @"sdd", @"pci0/x/sdd" ],
           @[ @"nvme0n1", @"pci0/nvme/nvme0n1" ], @[ @"loop0", @"virtual/loop0" ]
         ]) {
      [files createSymbolicLinkAtPath:[sys stringByAppendingPathComponent:[link objectAtIndex:0]]
                  withDestinationPath:[[root stringByAppendingPathComponent:@"devices"]
                                          stringByAppendingPathComponent:[link objectAtIndex:1]]
                                error:NULL];
    }
    Put(@"swaps", @"Filename Type Size Used Priority\n/dev/nvme0n1p3 partition 8388604 0 -2\n");
    GWDiskScanner *scanner = [[[GWDiskScanner alloc] initWithSystem:GWSystemLinux] autorelease];
    table = [@[
      Entry(@"/dev/sda2", @"/"), Entry(@"/dev/sda1", @"/boot/efi"),
      Entry(@"/dev/sdb1", @"/media/ada/STICK"), Entry(@"proc", @"/proc")
    ] retain];
    scanner.sysBlockPath = sys;
    scanner.swapsPath = [root stringByAppendingPathComponent:@"swaps"];
    scanner.fstabPath = [root stringByAppendingPathComponent:@"no-fstab"];
    scanner.tableReader = [[^NSArray *(void) {
      return table;
    } copy] autorelease];
    NSArray *disks = [scanner disks];
    PASS([disks count] == 5 && Named(disks, @"loop0") == nil, "loop devices are never disks");
    stick = [Named(disks, @"sdb") retain];
    PASS(stick.removable && stick.size == 31266816ULL * 512 &&
             [[stick title] isEqual:@"SanDisk Cruzer Blade (16 GB, /dev/sdb)"],
         "a USB disk is removable by its path, with its size and model");
    PASS([stick.volumes count] == 1 &&
             [[[stick.volumes firstObject] mountPoint] isEqual:@"/media/ada/STICK"],
         "the volumes of a disk come from the mount table");
    PASS([stick refusalForImageSize:1000000] == nil, "an image that fits may be written");
    PASS([[stick refusalForImageSize:32000000000ULL] rangeOfString:@"too small"].location !=
             NSNotFound,
         "an image larger than the disk is refused");
    PASS([[Named(disks, @"sda") refusalForImageSize:1] rangeOfString:@"startup"].location !=
             NSNotFound,
         "the disk holding the root is never offered (Q-C-0187)");
    PASS([Named(disks, @"nvme0n1").systemReason rangeOfString:@"swap"].location != NSNotFound,
         "nor the disk holding swap");
    PASS([[Named(disks, @"sdc") refusalForImageSize:1] rangeOfString:@"read-only"].location !=
             NSNotFound,
         "a read-only disk is refused");
    PASS(Named(disks, @"sdd").held && [Named(disks, @"sdd") refusalForImageSize:1] != nil,
         "a disk the device mapper holds is refused");
    PASS([[Named(disks, @"nvme0n1") refusalForImageSize:1] length] > 0, "a fixed disk is refused");
    /* (T-035) S-ISO-005 */
    PASS(GWDiskWithVolumeAt(disks, @"/media/ada/STICK/") == stick,
         "a drop on a volume finds the disk it is mounted from");
    PASS(GWDiskWithVolumeAt(disks, @"/media/ada") == nil && GWDiskWithVolumeAt(disks, @"/") == nil,
         "a folder that is no volume, or the root, finds no disk");
    END_SET("S-ISO-002, S-ISO-003 Linux disks")

    START_SET("S-ISO-002, S-ISO-003 BSD disks")
    GWDiskScanner *freebsd = [[[GWDiskScanner alloc] initWithSystem:GWSystemFreeBSD] autorelease];
    NSArray *bsdTable = @[ Entry(@"/dev/ada0p2", @"/"), Entry(@"/dev/da0s1", @"/media/STICK") ];
    freebsd.fstabPath = [root stringByAppendingPathComponent:@"no-fstab"];
    freebsd.swapsPath = [root stringByAppendingPathComponent:@"no-swaps"];
    freebsd.geomText = [[^NSString *(void) {
      return @"0 DISK ada0 256060514304 512 hd 16 sc 63\n1 PART ada0p2 255000000000 512 i 2\n"
              "0 DISK da0 16008609792 512 hd 255 sc 63\n0 DISK cd0 0 2048\n";
    } copy] autorelease];
    freebsd.tableReader = [[^NSArray *(void) {
      return bsdTable;
    } copy] autorelease];
    NSArray *bsdDisks = [freebsd disks];
    PASS([bsdDisks count] == 2 && [Named(bsdDisks, @"da0") refusalForImageSize:1] == nil &&
             [Named(bsdDisks, @"da0").volumes count] == 1,
         "FreeBSD disks come from the GEOM configuration, partitions from the table");
    PASS(Named(bsdDisks, @"ada0").systemReason != nil, "the FreeBSD system disk is refused");
    GWDiskScanner *openbsd = [[[GWDiskScanner alloc] initWithSystem:GWSystemOpenBSD] autorelease];
    NSArray *obsdTable = @[ Entry(@"/dev/sd0a", @"/"), Entry(@"/dev/sd1i", @"/media/STICK") ];
    openbsd.fstabPath = [root stringByAppendingPathComponent:@"fstab"];
    openbsd.swapsPath = [root stringByAppendingPathComponent:@"no-swaps"];
    Put(@"fstab", @"/dev/sd0a / ffs rw 1 1\n/dev/sd2b none swap sw 0 0\n");
    openbsd.diskNames = [[^NSString *(void) {
      return @"sd0:3f2a91,sd1:,sd2:,cd0:";
    } copy] autorelease];
    openbsd.tableReader = [[^NSArray *(void) {
      return obsdTable;
    } copy] autorelease];
    NSArray *obsdDisks = [openbsd disks];
    PASS([obsdDisks count] == 3 && [Named(obsdDisks, @"sd1").device isEqual:@"/dev/rsd1c"],
         "OpenBSD disks are written through their raw whole-disk node");
    PASS(Named(obsdDisks, @"sd0").systemReason != nil &&
             [Named(obsdDisks, @"sd2").systemReason rangeOfString:@"swap"].location != NSNotFound &&
             [Named(obsdDisks, @"sd1") refusalForImageSize:1] == nil,
         "root and swap from fstab are refused, the stick is offered");
    END_SET("S-ISO-002, S-ISO-003 BSD disks")

    START_SET("S-ISO-102 unmounting before the write")
    __block NSMutableArray *ran = [NSMutableArray array];
    GWVolumeClassifier *classifier = [[[GWVolumeClassifier alloc] initWithSystem:GWSystemLinux
                                                                            user:@"ada"
                                                                labelDirectories:@[]] autorelease];
    GWVolumes *volumes = [[[GWVolumes alloc] initWithSystem:GWSystemLinux
                                                 classifier:classifier] autorelease];
    volumes.toolLocator = [[^NSString *(NSString *name) {
      return [@"/usr/bin" stringByAppendingPathComponent:name];
    } copy] autorelease];
    volumes.runner = [[^int(NSString *tool, NSArray *arguments, NSString **output) {
      [ran addObject:[tool lastPathComponent]];
      if (output != NULL) {
        *output = @"umount: not mounted";
      }
      return 1;
    } copy] autorelease];
    volumes.tableReader = [[^NSArray *(void) {
      return @[];
    } copy] autorelease];
    PASS(GWUnmountDiskForWriting(volumes, stick, NULL) && [ran containsObject:@"umount"] &&
             ![ran containsObject:@"eject"],
         "a failed unmount of a volume that left the table counts as done, nothing is ejected");
    volumes.tableReader = [[^NSArray *(void) {
      return table;
    } copy] autorelease];
    NSString *message = nil;
    PASS(!GWUnmountDiskForWriting(volumes, stick, &message) &&
             [message rangeOfString:@"STICK"].location != NSNotFound,
         "a volume that stays mounted stops the write, named");
    END_SET("S-ISO-102 unmounting before the write")

    START_SET("S-ISO-201 to S-ISO-203 the helper")
    PASS([GWImageWriteArguments(@"/app/gwimagewrite", @"/home/a b/x.iso", @"/dev/sdb", YES)
             isEqual:(@[
               @"-A", @"/app/gwimagewrite", @"--verify", @"--", @"/home/a b/x.iso", @"/dev/sdb"
             ])],
         "askpass, the helper, then image and device as words of their own");
    GWImageHelperOutput *output = [[[GWImageHelperOutput alloc] init] autorelease];
    PASS([output takeLine:@"PROGRESS write 4194304 16777216\n"] && output.done == 4194304 &&
             output.total == 16777216 && output.phase == GWImagePhaseWrite,
         "a progress line gives the bytes written");
    PASS([output takeLine:@"PROGRESS verify 1 3"] && output.phase == GWImagePhaseVerify,
         "and the verification");
    PASS([output errorForStatus:0] == nil, "status 0 is success");
    PASS([[output errorForStatus:1] isEqual:@"The helper ended with status 1."],
         "a failure without a message names the status (Q-C-0194)");
    [output takeLine:@"sudo: a password is required"];
    PASS([[output errorForStatus:1] isEqual:@"sudo: a password is required"],
         "else the last line that is no progress line");
    [output takeLine:@"ERROR The disk is in use."];
    [output takeLine:@"ERROR later"];
    PASS([[output errorForStatus:1] isEqual:@"The disk is in use."], "else the first error line");
    PASS(GWImageCheckTarget(
             [[root stringByAppendingPathComponent:@"a.iso"] fileSystemRepresentation], reason,
             sizeof(reason)) != 0,
         "a file outside /dev is never a target (S-ISO-202)");
    PASS(GWImageCheckTarget("/dev/../tmp/x", reason, sizeof(reason)) != 0,
         "nor a path that leaves /dev");
#if defined(__linux__)
    PASS(GWImageCheckTarget("/dev/null", reason, sizeof(reason)) != 0,
         "nor a device that is not a disk");
#endif
    END_SET("S-ISO-201 to S-ISO-203 the helper")

    START_SET("S-ISO-401 copy and verification on regular files")
    NSMutableData *bytes = [NSMutableData dataWithLength:20000];
    for (NSUInteger i = 0; i < 20000; i++) {
      ((unsigned char *)[bytes mutableBytes])[i] = (unsigned char)(i * 7);
    }
    NSString *imagePath = [root stringByAppendingPathComponent:@"image.img"];
    NSString *targetPath = [root stringByAppendingPathComponent:@"target"];
    [bytes writeToFile:imagePath atomically:NO];
    [[NSData data] writeToFile:targetPath atomically:NO];
    int image = open([imagePath fileSystemRepresentation], O_RDONLY);
    int target = open([targetPath fileSystemRepresentation], O_RDWR);
    PASS(GWImageCopyData(image, target, 20000, 4096, CountProgress, NULL, reason, sizeof(reason)) ==
                 GWImageOK &&
             progressCalls == 5 && [[NSData dataWithContentsOfFile:targetPath] isEqual:bytes],
         "the image is copied in blocks, with progress after each");
    PASS(GWImageVerifyData(image, target, 20000, 4096, NULL, NULL, reason, sizeof(reason)) ==
             GWImageOK,
         "a faithful copy verifies");
    lseek(image, 0, SEEK_SET);
    lseek(target, 0, SEEK_SET);
    PASS(GWImageCopyData(image, target, 20000, 4096, StopAtOnce, NULL, reason, sizeof(reason)) ==
             GWImageStopped,
         "the progress answer stops the copy");
    pwrite(target, "X", 1, 10000);
    PASS(GWImageVerifyData(image, target, 20000, 4096, NULL, NULL, reason, sizeof(reason)) ==
                 GWImageFailed &&
             strstr(reason, "middle") != NULL,
         "a difference fails at the place it is found");
    pwrite(target, (const char *)[bytes bytes] + 10000, 1, 10000);
    ftruncate(target, 18000);
    PASS(GWImageVerifyData(image, target, 20000, 4096, NULL, NULL, reason, sizeof(reason)) ==
                 GWImageFailed &&
             strstr(reason, "end") != NULL,
         "a short read is a mismatch (Q-C-0196)");
    close(image);
    close(target);
    END_SET("S-ISO-401 copy and verification on regular files")

    START_SET("S-ISO-302 the state of a write")
    ISOWriteState state = ISOWriteStateIdle;
    ISOWriteEvent path[] = { ISOWriteEventValidate, ISOWriteEventConfirm, ISOWriteEventUnmount,
                             ISOWriteEventWrite, ISOWriteEventVerify };
    for (size_t i = 0; i < sizeof(path) / sizeof(path[0]); i++) {
      state = ISOWriteStateAfterEvent(state, path[i]);
    }
    PASS(state == ISOWriteStateVerifying, "the write goes through its steps in order");
    PASS(ISOWriteStateAfterEvent(state, ISOWriteEventStopped) == ISOWriteStateVerifying,
         "Stop during verification does nothing (S-ISO-402)");
    state = ISOWriteStateAfterEvent(state, ISOWriteEventSucceed);
    PASS(state == ISOWriteStateCompleted &&
             ISOWriteStateAfterEvent(state, ISOWriteEventFail) == ISOWriteStateCompleted,
         "completed is final");
    END_SET("S-ISO-302 the state of a write")

    START_SET("S-ISO-302 every transition of a write")
    PASS(ISOWriteStateAfterEvent(ISOWriteStateIdle, ISOWriteEventValidate) ==
                 ISOWriteStateValidating &&
             ISOWriteStateAfterEvent(ISOWriteStateValidating, ISOWriteEventConfirm) ==
                 ISOWriteStateConfirming &&
             ISOWriteStateAfterEvent(ISOWriteStateConfirming, ISOWriteEventUnmount) ==
                 ISOWriteStateUnmounting &&
             ISOWriteStateAfterEvent(ISOWriteStateUnmounting, ISOWriteEventWrite) ==
                 ISOWriteStateWriting,
         "each step follows only its predecessor");
    PASS(ISOWriteStateAfterEvent(ISOWriteStateConfirming, ISOWriteEventDecline) ==
             ISOWriteStateCancelled,
         "declining the erase question cancels");
    PASS(ISOWriteStateAfterEvent(ISOWriteStateIdle, ISOWriteEventWrite) == ISOWriteStateIdle &&
             ISOWriteStateAfterEvent(ISOWriteStateValidating, ISOWriteEventUnmount) ==
                 ISOWriteStateValidating &&
             ISOWriteStateAfterEvent(ISOWriteStateWriting, ISOWriteEventConfirm) ==
                 ISOWriteStateWriting,
         "a step out of order changes nothing");
    PASS(ISOWriteStateAfterEvent(ISOWriteStateWriting, ISOWriteEventStopped) ==
                 ISOWriteStateCancelled &&
             ISOWriteStateAfterEvent(ISOWriteStateUnmounting, ISOWriteEventStopped) ==
                 ISOWriteStateUnmounting,
         "Stop cancels a write, and only a write");
    PASS(ISOWriteStateAfterEvent(ISOWriteStateWriting, ISOWriteEventSucceed) ==
                 ISOWriteStateCompleted &&
             ISOWriteStateAfterEvent(ISOWriteStateVerifying, ISOWriteEventSucceed) ==
                 ISOWriteStateCompleted,
         "a helper that finished the image completes it, a late Stop or not");
    PASS(ISOWriteStateAfterEvent(ISOWriteStateUnmounting, ISOWriteEventFail) ==
                 ISOWriteStateFailed &&
             ISOWriteStateAfterEvent(ISOWriteStateVerifying, ISOWriteEventFail) ==
                 ISOWriteStateFailed,
         "any unfinished state can fail");
    {
      ISOWriteState finals[] = { ISOWriteStateCompleted, ISOWriteStateFailed,
                                 ISOWriteStateCancelled };
      BOOL stay = YES;
      for (size_t f = 0; f < 3; f++) {
        PASS(ISOWriteStateIsFinished(finals[f]), "completed, failed and cancelled are final");
        for (int e = ISOWriteEventValidate; e <= ISOWriteEventFail; e++) {
          if (ISOWriteStateAfterEvent(finals[f], (ISOWriteEvent)e) != finals[f]) {
            stay = NO;
          }
        }
      }
      PASS(stay, "no event leaves a final state");
    }
    END_SET("S-ISO-302 every transition of a write")

    [files removeItemAtPath:root error:NULL];
  }
  return 0;
}
