/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Attaching disk images (S-PLAT-609).  The image tools a system has are
 * tried in turn; a failure of one is quiet until all have failed, then one
 * combined reason is given.  Every tool runs through the injectable runner
 * of GWVolumes, so tests attach nothing. */

#ifndef GW_DISK_IMAGES_H
#define GW_DISK_IMAGES_H

#import "GWVolumes.h"

/* Whether path names a disk image this application attaches, by its
 * extension: iso, img, dmg, squashfs, sqfs. */
BOOL GWIsAttachableImagePath(NSString *path);

@interface GWDiskImageAttacher : NSObject

/* As GWVolumes: tools are run, found and the table read through these. */
@property (nonatomic, copy) GWCommandRunner runner;
@property (nonatomic, copy) NSString * (^toolLocator)(NSString *name);
@property (nonatomic, copy) NSArray * (^tableReader)(void);
/* Where FUSE mount points are made; defaults to the user's runtime folder
 * ("gershwin-images" in it), else the cache folder. */
@property (nonatomic, copy) NSString *mountFolder;
/* How often and how long a mount is waited for after a tool succeeded. */
@property (nonatomic) NSUInteger retries;
@property (nonatomic) NSTimeInterval retryDelay;

/* The commands that would attach image, in the order tried, each an array
 * of the tool's absolute path and its arguments; only installed tools.
 * mountPoint is the folder a FUSE tool mounts on. */
- (NSArray *)commandsForImage:(NSString *)image mountPoint:(NSString *)mountPoint;

/* (S-OPS-707) The command that mounts archive read-only on mountPoint:
 * archivemount's, nil when it is not installed. */
- (NSArray *)commandForArchive:(NSString *)archive mountPoint:(NSString *)mountPoint;

/* Mounts archive on a folder called name and answers its mount point, or
 * nil with the reason in message.  Blocks: run it off the main thread. */
- (NSString *)attachArchive:(NSString *)archive named:(NSString *)name error:(NSString **)message;

/* The same on a background thread, completion as below. */
- (void)attachArchive:(NSString *)archive
                named:(NSString *)name
           completion:(void (^)(NSString *mountPoint, NSString *message))completion;

/* Attaches image and answers its mount point, or nil with the combined
 * reason in message.  Blocks: run it off the main thread. */
- (NSString *)attachImage:(NSString *)image error:(NSString **)message;

/* Attaches on a background thread; completion runs on the main thread,
 * also while a modal panel runs, half a second after the result. */
- (void)attachImage:(NSString *)image
         completion:(void (^)(NSString *mountPoint, NSString *message))completion;

@end

#endif
