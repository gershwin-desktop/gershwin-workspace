/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Writing a disk image to a disk (Network.md part 2): which images and
 * disks qualify, unmounting before the write, the helper's arguments and
 * output.  The write itself is GWImageCopy.c in the helper. */

#ifndef GW_IMAGE_WRITE_H
#define GW_IMAGE_WRITE_H

#import <Foundation/Foundation.h>

#import "GWImageCopy.h"
#import "GWVolumes.h"

/* S-ISO-001: a regular, readable, non-empty .iso, .img or .raw file. */
BOOL GWIsDiskImagePath(NSString *path);

/* Sizes as drive vendors label them: "16 GB", "700 MB". */
NSString *GWDiskSizeText(unsigned long long size);

/* One whole disk (S-ISO-002). */
@interface GWDisk : NSObject
@property (nonatomic, readonly, copy) NSString *name;      /* "sdb", "da0", "sd1" */
@property (nonatomic, readonly, copy) NSString *wholeDisk; /* as volumes name it: "/dev/sdb" */
@property (nonatomic, readonly, copy) NSString *device;    /* what is written: "/dev/rsd1c" */
@property (nonatomic, readonly, copy) NSString *model;     /* nil when unknown */
@property (nonatomic, readonly) unsigned long long size;   /* 0 when unknown */
@property (nonatomic, readonly) BOOL removable;
@property (nonatomic, readonly) BOOL readOnly;
/* Partitions held by the device mapper or RAID. */
@property (nonatomic, readonly) BOOL held;
/* Why it holds the system (S-ISO-003), nil when it does not. */
@property (nonatomic, readonly, copy) NSString *systemReason;
/* The volumes mounted from it. */
@property (nonatomic, readonly, copy) NSArray *volumes;
/* "SanDisk Cruzer (16 GB, /dev/sdb)". */
- (NSString *)title;
/* S-ISO-003: nil when an image of size may be written to it, else why
 * not. */
- (NSString *)refusalForImageSize:(unsigned long long)size;
@end

/* S-ISO-002, S-ISO-003: the disks of the system.  Every source can be
 * replaced by a fixture. */
@interface GWDiskScanner : NSObject
- (instancetype)initWithSystem:(GWSystem)system;
@property (nonatomic, copy) NSString *sysBlockPath;        /* Linux: /sys/block */
@property (nonatomic, copy) NSString *swapsPath;           /* Linux: /proc/swaps */
@property (nonatomic, copy) NSString *fstabPath;           /* swap entries: /etc/fstab */
@property (nonatomic, copy) NSString * (^geomText)(void);  /* FreeBSD: kern.geom.conftxt */
@property (nonatomic, copy) NSString * (^diskNames)(void); /* OpenBSD: hw.disknames */
@property (nonatomic, copy) NSArray * (^tableReader)(void);
- (NSArray *)disks;
@end

/* S-ISO-005: the disk of disks that has a volume mounted at mountPoint,
 * nil when none has. */
GWDisk *GWDiskWithVolumeAt(NSArray *disks, NSString *mountPoint);

/* S-ISO-102: unmounts (never ejects) every volume of disk.  A volume whose
 * unmount failed but which left the mount table counts as unmounted.  NO
 * and the volume's name when one stays. */
BOOL GWUnmountDiskForWriting(GWVolumes *volumes, GWDisk *disk, NSString **message);

/* S-ISO-201: the arguments of the elevation tool: askpass, the helper,
 * then the image and the device as words of their own. */
NSArray *GWImageWriteArguments(NSString *helper, NSString *image, NSString *device, BOOL verify);

/* S-ISO-203: the helper's output, line by line. */
@interface GWImageHelperOutput : NSObject
@property (nonatomic, readonly) int phase; /* GWImagePhaseWrite or GWImagePhaseVerify */
@property (nonatomic, readonly) unsigned long long done;
@property (nonatomic, readonly) unsigned long long total;
/* YES when the line was a progress line. */
- (BOOL)takeLine:(NSString *)line;
/* nil for status 0; else the first error line, the last line that is not
 * a progress line, or the exit status. */
- (NSString *)errorForStatus:(int)status;
@end

#endif
