/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The change source used until a platform notification service (inotify,
 * kqueue) is wired in: it looks at each watched folder on a timer.  It
 * cannot name the entries that changed, so it always asks the model for a
 * full comparison (S-CORE-040). */

#import "GWFolderModel.h"
#import <Foundation/Foundation.h>

@interface GWPollingChangeSource : NSObject <GWChangeSource>

/* Seconds between looks; 1 by default. */
@property (nonatomic) NSTimeInterval interval;

@end
