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

/* Every how many looks a comparison is asked for even though the folder's
 * own times did not move, so a change inside an entry still shows; 4 by
 * default. */
@property (nonatomic) NSUInteger forcedLookEvery;

/* Whether the folder is looked at on a thread of its own, for a volume
 * that can stop answering: the main thread never waits for it, and a look
 * still out on a stalled volume is not followed by another.  NO by
 * default. */
@property (nonatomic) BOOL detached;

@end
