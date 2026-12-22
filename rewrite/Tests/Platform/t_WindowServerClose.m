/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* A window server closed on a worker thread leaves the rest of the process
 * alone.  The Dock reads client windows on a thread with a connection of
 * its own and closes it there; closing must not touch the observers other
 * objects registered, which the notification center's catch-all removal
 * retains and autoreleases on the calling thread.  The last release of a
 * window then came on the worker and freed it under the main thread, which
 * crashed the application at random. */

#import "GWWindowServer.h"
#import "Testing.h"

/* Counts the retains it gets on any thread but the main one. */
@interface Watcher : NSObject {
@public
  int foreignRetains;
}
- (void)noticed:(NSNotification *)note;
@end

@implementation Watcher
- (id)retain
{
  if (![NSThread isMainThread]) {
    __sync_fetch_and_add(&foreignRetains, 1);
  }
  return [super retain];
}

- (void)noticed:(NSNotification *)note
{
}
@end

@interface Closer : NSObject {
@public
  volatile BOOL done;
}
- (void)closeOnWorker:(id)unused;
@end

@implementation Closer
- (void)closeOnWorker:(id)unused
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  /* No display: what close does with the notification center is the
   * same with or without one. */
  GWWindowServer *server = [[GWWindowServer alloc] initWithDisplayName:@":wtp-no-such-display"];
  [server close];
  [server release];
  [pool release];
  done = YES;
}
@end

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("closing on a worker thread")
  Watcher *named = [Watcher new];
  Watcher *any = [Watcher new];
  NSObject *sender = [[NSObject new] autorelease];
  Closer *closer = [[Closer new] autorelease];
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:10];

  [[NSNotificationCenter defaultCenter] addObserver:named
                                           selector:@selector(noticed:)
                                               name:@"WTPSomeNotification"
                                             object:nil];
  /* Of every notification of one sender: a nil object as well would get
   * the ones the worker thread itself posts as it ends. */
  [[NSNotificationCenter defaultCenter] addObserver:any
                                           selector:@selector(noticed:)
                                               name:nil
                                             object:sender];
  [NSThread detachNewThreadSelector:@selector(closeOnWorker:) toTarget:closer withObject:nil];
  while (!closer->done && [deadline timeIntervalSinceNow] > 0) {
    [NSThread sleepForTimeInterval:0.01];
  }
  PASS(closer->done, "the worker closed its window server");
  PASS(named->foreignRetains == 0,
       "an observer of a named notification is not retained on the worker (%d)",
       named->foreignRetains);
  PASS(any->foreignRetains == 0,
       "an observer of every notification of a sender is not retained there (%d)",
       any->foreignRetains);
  [[NSNotificationCenter defaultCenter] removeObserver:named];
  [[NSNotificationCenter defaultCenter] removeObserver:any];
  [named release];
  [any release];
  END_SET("closing on a worker thread")

  [pool release];
  return 0;
}
