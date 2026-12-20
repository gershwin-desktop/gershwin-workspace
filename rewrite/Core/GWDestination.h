/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Where a copy writes to and how its data reaches the device
 * (S-OPS-306, S-OPS-307, S-OPS-310).  The classification reads only what
 * the kernel already knows (the mount table and, on Linux, sysfs): no
 * stat of the destination, no sync, no automount, so a dead server is
 * never contacted to classify it. */

#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, GWDestinationClass) {
  GWDestinationLocal = 0,
  GWDestinationRemovable,
  GWDestinationNetwork
};

/* One mount of the table: the fields the classification needs. */
@interface GWDestinationMount : NSObject
@property (nonatomic, copy) NSString *mountPoint;
@property (nonatomic, copy) NSString *fileSystemType;
@property (nonatomic, copy) NSString *source;    /* "/dev/sdb1", "server:/export" */
@property (nonatomic, copy) NSString *deviceKey; /* "8:17" on Linux, else the source */
@end

/* The Linux mountinfo format, octal escapes undone, in table order. */
NSArray *GWDestinationMountsFromMountInfo(NSString *mountInfo);

/* The mount holding path: the longest mount point that is a directory
 * prefix of path, and of two on one point the later one.  nil when none. */
GWDestinationMount *GWDestinationMountOfPath(NSArray *mounts, NSString *path);

/* The class of a mount.  sysRoot is the root of sysfs ("/sys"); nil skips
 * the device checks.  Network: a share.  Removable: a FAT or exFAT file
 * system, or a device the kernel marks removable, on a USB port, on a
 * removable slot, or an SD card.  Everything else, unknown types
 * included, is local. */
GWDestinationClass GWDestinationClassOfMount(GWDestinationMount *mount, NSString *sysRoot);

/* The class of the destination folder path on the running system; results
 * are cached per device.  Safe on any thread. */
GWDestinationClass GWDestinationClassOfPath(NSString *path);

/* For tests: paths at or below prefix have class (prefix nil clears every
 * override). */
void GWDestinationSetClassForTesting(NSString *prefix, GWDestinationClass destinationClass);

/* For tests: stands in for the flush of a device, so one can be slow or
 * fail.  The block returns 0 or an errno.  nil restores the real flush. */
void GWDestinationSetFlushForTesting(int (^flush)(void));

/* S-OPS-307: the window after one flush of bytes that took seconds.  The
 * aim is a flush of about a quarter of a second, half a second on a share
 * (a flush there costs a round trip); never more than a doubling or less
 * than a halving per step, and within the bounds below. */
unsigned long long GWWriteThroughNextWindow(unsigned long long window, unsigned long long bytes,
                                            double seconds, BOOL network);
extern const unsigned long long GWWriteThroughMinimumWindow;
extern const unsigned long long GWWriteThroughMaximumWindow;

/* The write-through state of one operation (S-OPS-307).  The copier
 * flushes a file in windows that it waits for; data of files smaller than
 * a window waits for one flush of the whole file system, which is made
 * when that data adds up to a window, before a question (S-OPS-310) and
 * at the end of the operation.  Used by the operation's own thread. */
@interface GWWriteThrough : NSObject
- (instancetype)initWithFolder:(NSString *)folder network:(BOOL)network;
@property (nonatomic, readonly) BOOL network;
@property (nonatomic, readonly) unsigned long long windowSize;
/* Bytes written but not yet known to be on the device. */
@property (nonatomic, readonly) unsigned long long pendingBytes;
/* How many waited-for flushes were made, for tests. */
@property (nonatomic, readonly) NSUInteger flushCount;
/* A window of a big file was flushed: the window adapts. */
- (void)noteFlushOf:(unsigned long long)bytes seconds:(double)seconds;
/* A small file's data now waits for the file system flush; flushes at
 * once when a window has added up. */
- (void)notePendingBytes:(unsigned long long)bytes;
/* Writes everything waiting to the device and waits for it; 0, or the
 * errno of a failed flush (S-OPS-210). */
- (int)flushAll;
@end
