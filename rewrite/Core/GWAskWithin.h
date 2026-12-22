/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* A file-system question a menu or a drag asks on the main thread: it is
 * answered on a thread of its own, and the caller waits only briefly, so a
 * hung volume never holds the application. */

#import <Foundation/Foundation.h>

/* Runs work on a thread of its own, then done (which may be nil) on the
 * main thread.  What the two capture is released on the main thread: a
 * window or a model must never be deallocated by a worker, which a thread
 * holding it as its target or argument can end up doing. */
void GWDetach(void (^work)(void), void (^done)(void));

/* The answer of question if it comes within limit seconds, else the last
 * answer for key, else fallback.  While an earlier question for key is
 * still out, no new one is asked and nothing is waited for.  question must
 * not return nil and must be safe off the main thread. */
id GWAskWithin(NSString *key, NSTimeInterval limit, id fallback, id (^question)(void));

/* The wait that a user does not notice. */
extern const NSTimeInterval GWAskLimit;
