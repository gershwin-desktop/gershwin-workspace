/*
 * DiskFormatOperation.h
 *
 * Copyright (c) 2026 Simon Peter
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef DISKFORMATOPERATION_H
#define DISKFORMATOPERATION_H

#import <Foundation/Foundation.h>

#import "GWProgressPanel.h"

@class BlockDeviceInfo;

@interface DiskFormatOperation : NSObject <GWProgressRowDelegate>
{
  NSString *_mountPoint;
  NSString *_launchPath;
  NSArray *_arguments;
  GWProgressRow *_row;
  NSString *_error;
}

+ (BlockDeviceInfo *)deviceInfoForMountPoint:(NSString *)mountPoint
									   error:(NSString **)errorMessage;

/* Unmounts and erases the disk at mountPoint as FAT32. Returns once the
 * work has started; a row of the progress window shows it, and an alert
 * says how it ended. */
+ (void)formatMountPoint:(NSString *)mountPoint;

@end

#endif /* DISKFORMATOPERATION_H */
