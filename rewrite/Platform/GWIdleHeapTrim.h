/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Gives freed memory back to the system once the application has nothing
 * to do (S-PLAT-650, Q-A-0221, Q-B-0081).  glibc keeps the memory of a
 * closed large folder inside the process, because it returns only the top
 * of its heap on its own.  The rule belongs to the Platform layer: the
 * other systems have no such call and the request does nothing there. */

#ifndef GW_IDLE_HEAP_TRIM_H
#define GW_IDLE_HEAP_TRIM_H

#import <Foundation/Foundation.h>

/* Hands the free memory of the process back to the system now.  YES when
 * the system has the call (glibc) and it was made; NO elsewhere. */
BOOL GWHeapTrimNow(void);

/* Keeps the heaps of the threads few (S-PLAT-654).  glibc gives every
 * thread that finds the others busy a heap of its own, up to eight per
 * processor, and the free memory of each stays in the process; the
 * application's threads wait for files and do little allocating, so two
 * heaps serve them.  Called first thing in main, before any thread; YES
 * when the limit was set (glibc), NO elsewhere. */
BOOL GWLimitHeapArenas(void);

@interface GWIdleHeapTrim : NSObject

/* The one the application uses. */
+ (GWIdleHeapTrim *)sharedTrimmer;

/* Asks for a trim at the next idle point of the run loop of this thread
 * (main thread only): after the pending events are handled and before the
 * loop waits.  Requests made before that point are one trim, and every
 * handled event keeps the trim waiting, so it never runs between the
 * events of a burst of work.  Not a timer. */
- (void)requestTrim;

/* What a trim does, called at the idle point; by default GWHeapTrimNow
 * on a thread of its own (S-PLAT-651).  Tests count calls. */
@property (nonatomic, copy) void (^trimAction)(void);

@end

#endif
