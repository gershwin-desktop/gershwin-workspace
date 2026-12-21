/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Removable and network destinations: the classification (S-OPS-306),
 * writing through in windows (S-OPS-307), deferred removal of the sources
 * of a move (S-OPS-309) and the flush before a question (S-OPS-310). */

#import "GWDestination.h"
#import "GWFileCopier.h"
#import "OpsTestSupport.h"
#import "Testing.h"
#include <unistd.h>

static void Link(NSString *target, NSString *path)
{
  [[NSFileManager defaultManager] createDirectoryAtPath:[path stringByDeletingLastPathComponent]
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  symlink([target fileSystemRepresentation], [path fileSystemRepresentation]);
}

static void Put(NSString *path, NSString *text)
{
  [[NSFileManager defaultManager] createDirectoryAtPath:[path stringByDeletingLastPathComponent]
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  WriteText(path, text);
}

static GWDestinationMount *Mount(NSString *type, NSString *source, NSString *key)
{
  GWDestinationMount *mount = [[[GWDestinationMount alloc] init] autorelease];
  mount.mountPoint = @"/media/x";
  mount.fileSystemType = type;
  mount.source = source;
  mount.deviceKey = key;
  return mount;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = MakeTempFolder();

  START_SET("S-OPS-306 the mount holding a path")
  NSString *table = @"22 1 0:21 / / rw - ext4 /dev/nvme0n1p2 rw\n"
                    @"30 22 8:17 / /media/USB\\040Stick rw - vfat /dev/sdb1 rw\n"
                    @"31 22 0:40 / /media rw - tmpfs tmpfs rw\n"
                    @"32 22 0:41 / /net/share rw - nfs4 server:/export rw\n"
                    @"33 22 0:42 / /net/share rw - cifs //server/x rw\n"
                    @"garbage line\n";
  NSArray *mounts = GWDestinationMountsFromMountInfo(table);
  PASS([mounts count] == 5, "every well-formed line is a mount")
  GWDestinationMount *usb = GWDestinationMountOfPath(mounts, @"/media/USB Stick/Docs");
  PASS([usb.mountPoint isEqual:@"/media/USB Stick"] && [usb.deviceKey isEqual:@"8:17"],
       "the longest mount point wins and escapes are undone")
  PASS([GWDestinationMountOfPath(mounts, @"/media/USB Sticky").mountPoint isEqual:@"/media"],
       "a mount point is a directory prefix, not a string prefix")
  PASS([GWDestinationMountOfPath(mounts, @"/net/share/a").fileSystemType isEqual:@"cifs"],
       "of two mounts on one point the later one holds the path")
  PASS([GWDestinationMountOfPath(mounts, @"/home/u").mountPoint isEqual:@"/"],
       "everything else is on the root")
  END_SET("S-OPS-306 the mount holding a path")

  START_SET("S-OPS-306 classification")
  PASS(GWDestinationClassOfMount(Mount(@"nfs4", @"server:/x", @"0:41"), nil) ==
           GWDestinationNetwork,
       "a share is a network destination")
  PASS(GWDestinationClassOfMount(Mount(@"fuse.sshfs", @"u@h:", @"0:42"), nil) ==
           GWDestinationNetwork,
       "a secure-shell mount is a network destination")
  PASS(GWDestinationClassOfMount(Mount(@"exfat", @"/dev/sdc1", @"8:33"), nil) ==
           GWDestinationRemovable,
       "an exFAT file system is removable")
  PASS(GWDestinationClassOfMount(Mount(@"zfs", @"pool/home", @"0:50"), nil) == GWDestinationLocal,
       "an unknown file system is local")

#if defined(__linux__)
  NSString *sys = P(root, @"sys");
  /* A USB stick that does not set the removable bit. */
  Put(P(sys, @"devices/pci0/usb2/2-1/host6/block/sdb/sdb1/partition"), @"1");
  Put(P(sys, @"devices/pci0/usb2/2-1/host6/block/sdb/removable"), @"0");
  Link(P(sys, @"devices/pci0/usb2/2-1/host6/block/sdb/sdb1"), P(sys, @"dev/block/8:17"));
  /* An internal disk. */
  Put(P(sys, @"devices/pci0/nvme/nvme0/block/nvme0n1/removable"), @"0");
  Put(P(sys, @"devices/pci0/nvme/nvme0/block/nvme0n1/nvme0n1p2/partition"), @"2");
  Link(P(sys, @"devices/pci0/nvme/nvme0/block/nvme0n1/nvme0n1p2"), P(sys, @"dev/block/259:2"));
  /* An SD card in a reader on the board. */
  Put(P(sys, @"devices/platform/mmc0/mmc0:1/block/mmcblk0/device/type"), @"SD");
  Link(P(sys, @"devices/platform/mmc0/mmc0:1/block/mmcblk0"), P(sys, @"dev/block/179:0"));
  /* A disk behind a hot-pluggable slot that says so. */
  Put(P(sys, @"devices/pci1/slot3/removable"), @"removable");
  Put(P(sys, @"devices/pci1/slot3/nvme1/block/nvme1n1/removable"), @"0");
  Link(P(sys, @"devices/pci1/slot3/nvme1/block/nvme1n1"), P(sys, @"dev/block/259:8"));
  /* A disk the kernel marks removable. */
  Put(P(sys, @"devices/pci0/ata1/block/sdd/removable"), @"1");
  Link(P(sys, @"devices/pci0/ata1/block/sdd"), P(sys, @"dev/block/8:48"));

  PASS(GWDestinationClassOfMount(Mount(@"ext4", @"/dev/sdb1", @"8:17"), sys) ==
           GWDestinationRemovable,
       "a disk on a USB port is removable without the removable bit")
  PASS(GWDestinationClassOfMount(Mount(@"ext4", @"/dev/nvme0n1p2", @"259:2"), sys) ==
           GWDestinationLocal,
       "an internal disk is local")
  PASS(GWDestinationClassOfMount(Mount(@"ext4", @"/dev/mmcblk0", @"179:0"), sys) ==
           GWDestinationRemovable,
       "an SD card is removable")
  PASS(GWDestinationClassOfMount(Mount(@"xfs", @"/dev/nvme1n1", @"259:8"), sys) ==
           GWDestinationRemovable,
       "a disk in a removable slot is removable")
  PASS(GWDestinationClassOfMount(Mount(@"ext4", @"/dev/sdd", @"8:48"), sys) ==
           GWDestinationRemovable,
       "a disk the kernel marks removable is removable")
  PASS(GWDestinationClassOfMount(Mount(@"ext4", @"/dev/sde", @"8:64"), sys) == GWDestinationLocal,
       "a device sysfs does not know is local")
#endif
  GWDestinationSetClassForTesting(P(root, @"stick"), GWDestinationRemovable);
  PASS(GWDestinationClassOfPath(P(root, @"stick/a")) == GWDestinationRemovable &&
           GWDestinationClassOfPath(P(root, @"sticky")) == GWDestinationLocal,
       "a test can stand a folder in for a removable device")
  GWDestinationSetClassForTesting(nil, GWDestinationLocal);
  END_SET("S-OPS-306 classification")

  START_SET("Q-A-0335 FAT and exFAT count as removable")
  /* No sysfs is given, so only the file system type can decide. */
  NSArray *fat = @[ @"vfat", @"msdos", @"msdosfs", @"exfat", @"fuse.exfat", @"fat" ];
  for (NSString *type in fat) {
    PASS(GWDestinationClassOfMount(Mount(type, @"/dev/sdz1", @"8:225"), nil) ==
             GWDestinationRemovable,
         "%s counts as removable", [type UTF8String])
  }
  PASS(GWDestinationClassOfMount(Mount(@"ext4", @"/dev/sdz1", @"8:225"), nil) == GWDestinationLocal,
       "an ordinary Linux file system does not")
  END_SET("Q-A-0335 FAT and exFAT count as removable")

  START_SET("S-OPS-307 the window")
  unsigned long long w = GWWriteThroughMinimumWindow;
  unsigned long long next = GWWriteThroughNextWindow(w, w, 0.0001, NO);
  PASS(next == 2 * w, "a fast flush at most doubles the window")
  next = GWWriteThroughNextWindow(8 * w, 8 * w, 100, NO);
  PASS(next == 4 * w, "a slow flush at most halves it")
  PASS(GWWriteThroughNextWindow(w, w, 100, NO) == GWWriteThroughMinimumWindow,
       "never below the smallest window")
  PASS(GWWriteThroughNextWindow(GWWriteThroughMaximumWindow, GWWriteThroughMaximumWindow, 0.0001,
                                NO) == GWWriteThroughMaximumWindow,
       "never above the largest window")
  unsigned long long local = GWWriteThroughNextWindow(2 * w, 4 * w, 1.0, NO);
  unsigned long long share = GWWriteThroughNextWindow(2 * w, 4 * w, 1.0, YES);
  PASS(share > local, "a flush on a share is costed higher, so its windows are bigger")
  END_SET("S-OPS-307 the window")

  START_SET("S-OPS-307 writing through")
  NSString *dir = P(root, @"through");
  MakeFolder(root, @"through");
  NSUInteger size = 3 * 1024 * 1024 + 123;
  NSMutableData *data = [NSMutableData dataWithLength:size];
  for (NSUInteger i = 0; i < size; i += 4096) {
    ((unsigned char *)[data mutableBytes])[i] = (unsigned char)(i / 4096);
  }
  [data writeToFile:P(dir, @"big") atomically:NO];
  GWWriteThrough *through = [[[GWWriteThrough alloc] initWithFolder:dir network:NO] autorelease];
  __block unsigned long long reported = 0;
  __block unsigned long long largest = 0;
  BOOL ok = GWCopyFileDataThrough(
      P(dir, @"big"), P(dir, @"big copy"), nil,
      ^(unsigned long long bytes) {
        reported += bytes;
        largest = bytes > largest ? bytes : largest;
      },
      through, NULL, NULL);
  PASS(ok && [[NSData dataWithContentsOfFile:P(dir, @"big copy")] isEqual:data],
       "a big file is copied whole")
  PASS(reported == size, "every byte is reported once")
  PASS(through.flushCount >= 2 && through.pendingBytes == 0,
       "a big file is flushed in windows before it counts as copied")
  PASS(largest <= 2 * GWWriteThroughMaximumWindow, "progress moves a window at a time")

  GWWriteThrough *small = [[[GWWriteThrough alloc] initWithFolder:dir network:NO] autorelease];
  WriteText(P(dir, @"s.txt"), @"small");
  ok = GWCopyFileDataThrough(P(dir, @"s.txt"), P(dir, @"s copy.txt"), nil, nil, small, NULL, NULL);
  PASS(ok && small.flushCount == 0 && small.pendingBytes == 5,
       "a small file waits for the one flush of the operation")
  [small flushAll];
  PASS(small.flushCount == 1 && small.pendingBytes == 0, "the flush writes what waited")
  END_SET("S-OPS-307 writing through")

  START_SET("S-OPS-305 dropping the source from the cache")
  /* Dropping dirty pages starts their writeback and blocks until it is
   * submitted, so a source written moments ago is left in the cache. */
  PASS(!GWSourceCacheMayBeDropped(1000.0, 1010.0), "a file written 10 seconds ago may be dirty")
  PASS(!GWSourceCacheMayBeDropped(1000.0, 1000.0), "a file written just now may be dirty")
  PASS(!GWSourceCacheMayBeDropped(1010.0, 1000.0), "a time in the future may be dirty")
  PASS(GWSourceCacheMayBeDropped(1000.0, 1000.0 + GWSourceCleanAfterSeconds + 1.0),
       "a file untouched for a while is clean")
  END_SET("S-OPS-305 dropping the source from the cache")

  START_SET("S-OPS-309 deferred removal")
  NSString *src = P(root, @"src");
  NSString *dst = P(root, @"stick");
  MakeFolder(root, @"src");
  MakeFolder(root, @"stick");
  MakeFolder(src, @"tree");
  WriteText(P(src, @"tree/a.txt"), @"a");
  WriteText(P(src, @"tree/b.txt"), @"b");
  WriteText(P(src, @"._tree"), @"sidecar");
  WriteText(P(src, @"c.txt"), @"c");
  WriteText(P(dst, @"c.txt"), @"old c");
  GWDestinationSetClassForTesting(dst, GWDestinationRemovable);
  GWOperationQueue *queue = MakeQueue(root);
  queue.treatsMovesAsCrossVolume = YES;
  ScriptedDelegate *delegate = [[ScriptedDelegate new] autorelease];
  delegate.holdConflict = YES;
  GWOperation *op = [queue addRequest:[GWOperationRequest requestWithKind:GWOperationKindMove
                                                                   source:src
                                                              destination:dst
                                                                    names:@[ @"tree", @"c.txt" ]]
                             delegate:delegate
                                error:NULL];
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:10];
  while (delegate.heldConflictReply == nil && [limit timeIntervalSinceNow] > 0) {
    SpinRunLoop(0.02);
  }
  PASS(delegate.heldConflictReply != nil && Exists(P(dst, @"tree/a.txt")) &&
           Exists(P(src, @"tree/a.txt")) && Exists(P(src, @"tree/b.txt")),
       "nothing is deleted while the move still writes")
  /* Written to after its copy started: it must stay. */
  sleep(1);
  WriteText(P(src, @"tree/a.txt"), @"a changed");
  delegate.heldConflictReply(GWConflictChoiceSkip, NO);
  SpinUntilDone(@[ op ], 15);
  PASS(op.state == GWOperationStateDone, "the move ends")
  PASS(!Exists(P(src, @"tree/b.txt")) && Exists(P(dst, @"tree/b.txt")),
       "an unchanged source is deleted once its copy is on the device")
  PASS([ReadText(P(src, @"tree/a.txt")) isEqual:@"a changed"] && Exists(P(src, @"tree")),
       "a source written to since stays, and so does its folder")
  BOOL reportedChange = NO;
  for (NSError *error in delegate.errors) {
    if ([error code] == GWOperationErrorSourceChanged) {
      reportedChange = YES;
    }
  }
  PASS(reportedChange, "the changed source is reported")
  PASS(Exists(P(src, @"c.txt")), "a skipped item stays")

  /* A move of unchanged items leaves nothing behind, sidecars included. */
  MakeFolder(src, @"whole");
  WriteText(P(src, @"whole/x.txt"), @"x");
  WriteText(P(src, @"._whole"), @"sidecar");
  op = Run(queue, GWOperationKindMove, src, dst, @[ @"whole" ], nil);
  PASS(op.state == GWOperationStateDone && !Exists(P(src, @"whole")) &&
           !Exists(P(src, @"._whole")) && [ReadText(P(dst, @"whole/x.txt")) isEqual:@"x"],
       "an unchanged tree goes with its sidecar once copied")

  /* A link swapped in for a folder is not followed by the deletion. */
  MakeFolder(src, @"swap");
  WriteText(P(src, @"swap/y.txt"), @"y");
  NSString *elsewhere = P(root, @"elsewhere");
  MakeFolder(root, @"elsewhere");
  WriteText(P(elsewhere, @"y.txt"), @"y");
  delegate = [[ScriptedDelegate new] autorelease];
  delegate.holdConflict = YES;
  WriteText(P(dst, @"zz.txt"), @"old");
  WriteText(P(src, @"zz.txt"), @"new");
  op = [queue addRequest:[GWOperationRequest requestWithKind:GWOperationKindMove
                                                      source:src
                                                 destination:dst
                                                       names:@[ @"swap", @"zz.txt" ]]
                delegate:delegate
                   error:NULL];
  limit = [NSDate dateWithTimeIntervalSinceNow:10];
  while (delegate.heldConflictReply == nil && [limit timeIntervalSinceNow] > 0) {
    SpinRunLoop(0.02);
  }
  [[NSFileManager defaultManager] removeItemAtPath:P(src, @"swap") error:NULL];
  Link(elsewhere, P(src, @"swap"));
  delegate.heldConflictReply(GWConflictChoiceSkip, NO);
  SpinUntilDone(@[ op ], 15);
  PASS(Exists(P(elsewhere, @"y.txt")), "deletion never follows a link put in place of a folder")
  queue.treatsMovesAsCrossVolume = NO;
  GWDestinationSetClassForTesting(nil, GWDestinationLocal);
  END_SET("S-OPS-309 deferred removal")

  RemoveFolder(root);
  [pool release];
  return 0;
}
