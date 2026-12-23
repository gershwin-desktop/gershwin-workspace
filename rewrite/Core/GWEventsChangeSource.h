/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The change source over the platform's change events (GWCoreServices):
 * one stream per watched folder, delivered on the main run loop.  A burst
 * of changes is one report, made as soon as the folder is quiet.  A folder the system
 * cannot watch (too many watches, a file system without notification) is
 * looked at on a timer instead, so a watch always works. */

#import "GWFolderModel.h"
#import <Foundation/Foundation.h>

@interface GWEventsChangeSource : NSObject <GWChangeSource>

/* The longest a change waits to be reported while the folder keeps
 * changing; 0.2 seconds by default.  The first change after a quiet period
 * is reported at once, the rest of its burst once the folder is quiet. */
@property (nonatomic) NSTimeInterval latency;

/* YES where the platform has a native change service, so this source is
 * better than looking on a timer. */
+ (BOOL)isAvailable;

@end
