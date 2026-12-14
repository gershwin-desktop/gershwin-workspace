/* SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 *
 * Workspace, the indexer and its preferences share state files guarded by
 * distributed locks.  A holder that died leaves its lock behind, so a lock
 * older than the stale age is broken; a live holder is waited for briefly.
 */

#import <Foundation/Foundation.h>
#import <sys/time.h>
#import "Testing.h"
#import "FSNFunctions.h"

static void
ageLock(NSString *path, NSTimeInterval seconds)
{
  struct timeval times[2];

  gettimeofday(&times[0], NULL);
  times[0].tv_sec -= (time_t)seconds;
  times[1] = times[0];
  utimes([path fileSystemRepresentation], times);
}

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *path = [NSString stringWithFormat: @"%@/fsnlock_t_%d.lock",
			     NSTemporaryDirectory(), (int)getpid()];
  NSDistributedLock *holder = [NSDistributedLock lockWithPath: path];
  NSDistributedLock *waiter = [NSDistributedLock lockWithPath: path];
  NSDate *start;

  PASS(FSNLockDistributedLock(waiter), "a free lock is taken at once");
  [waiter unlock];

  PASS([holder tryLock], "another holder takes the lock");
  start = [NSDate date];
  PASS(FSNLockDistributedLock(waiter) == NO, "a lock a live holder keeps is not taken");
  PASS([[NSDate date] timeIntervalSinceDate: start] >= 0.9,
       "the holder is waited for through every retry before giving up");

  /* The holder stands for a process that died: it is never deallocated,
   * since releasing a lock someone else broke raises. */
  [holder retain];
  ageLock(path, 60);
  PASS(FSNLockDistributedLock(waiter), "a lock left behind by a holder that died is broken");
  NS_DURING
    {
      [waiter unlock];
      PASS(YES, "the lock taken over is unlocked by its new holder");
    }
  NS_HANDLER
    {
      PASS(NO, "the lock taken over is unlocked by its new holder (%s)",
	   [[localException reason] UTF8String]);
    }
  NS_ENDHANDLER

  [arp release];
  return 0;
}
