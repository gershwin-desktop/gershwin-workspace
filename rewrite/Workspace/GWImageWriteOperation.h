/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Writing a disk image to a disk as an operation (Network.md part 2):
 * File > Write Image to Disk asks which disk, confirms the erase, unmounts
 * the disk's volumes and runs the privileged helper; the write has a row
 * in the shared progress window with Stop, and ends with one alert. */

#import <AppKit/AppKit.h>
#import <GWCore/GWCore.h>
#import <GWPlatform/GWPlatform.h>

/* S-ISO-301: an operation the progress window shows like a copy of the
 * image to the disk.  It is not on the operations queue: it locks no
 * files, and its work is the helper's. */
@interface GWImageWriteOperation : GWOperation
- (instancetype)initWithImage:(NSString *)image
                         disk:(GWDisk *)disk
                       verify:(BOOL)verify
                       helper:(NSString *)helper
                     elevator:(NSString *)elevator;
/* Shows the row and starts the helper (main thread). */
- (void)begin;
@end

@interface GWImageWriter : NSObject
/* S-ISO-001: the one selected item is a disk image. */
+ (BOOL)canWritePaths:(NSArray *)paths;
/* The whole dialogue: disk, confirmation, unmount, then the operation. */
+ (void)writeImageAtPath:(NSString *)path;
/* S-ISO-005: a drop of one image onto the volume mounted at mountPoint
 * writes the image to that volume's disk after the erase question.  NO,
 * doing nothing, when the drop is no image or mountPoint is no volume of a
 * disk; YES when it was taken (a refusal is told). */
+ (BOOL)writeDroppedPaths:(NSArray *)paths ontoVolume:(NSString *)mountPoint;
@end
