/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The change source over the platform's change events (GWCoreServices):
 * one stream per watched folder, delivered on the main run loop.  Bursts
 * of changes are coalesced by the stream's latency.  A folder the system
 * cannot watch (too many watches, a file system without notification) is
 * looked at on a timer instead, so a watch always works. */

#import "GWFolderModel.h"
#import <Foundation/Foundation.h>

@interface GWEventsChangeSource : NSObject <GWChangeSource>

/* Seconds a burst of changes is collected for; 0.2 by default.  The first
 * change after a quiet period is reported at once. */
@property (nonatomic) NSTimeInterval latency;

/* YES where the platform has a native change service, so this source is
 * better than looking on a timer. */
+ (BOOL)isAvailable;

@end
