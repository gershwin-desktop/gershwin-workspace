/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
/*
 * A viewer window that closes frees its objects, but the C library keeps
 * the freed pages for the next allocation; with many small objects mixed
 * into the same heap they are rarely handed back on their own.  Trimming
 * after every close would cost time while the user is working, so the
 * trim waits until Workspace has been quiet for a while: AppKit posts
 * NSApplicationDidUpdateNotification after every event it handled, and
 * each one moves the trim further out.
 */
#import <Foundation/Foundation.h>

@interface GWIdleHeapTrim : NSObject {
  NSTimeInterval _delay;
  id _target;
  SEL _action;
}

/* Sends action to target once delay seconds have passed without an
 * application update.  The target is not retained. */
- (instancetype)initWithDelay:(NSTimeInterval)delay target:(id)target action:(SEL)action;

/* Starts a quiet spell now, as an application update would. */
- (void)noteActivity;

/* Stops following the updates and drops a pending trim.  A pending trim
 * keeps the trimmer alive, so this must come before the last release. */
- (void)invalidate;

@end
