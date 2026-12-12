/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_DockTeardown.m - the Dock's timers and its launch refresh thread
 * retain it, so a Dock its owner released was never freed, and the
 * cleanup in its -dealloc (stopping them) could never run: they kept
 * firing on a Dock nobody had. -invalidate stops them, and the owner
 * calls it before releasing the Dock.
 *
 * Compiles Dock.m and its categories in-process, linked like
 * t_DockInsertionRemoval (see GNUmakefile.preamble), on a bare
 * [Dock alloc] as t_DockLaunchRefreshThread does. */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Testing.h"
#include "../../Workspace/Desktop/Dock/Dock.m"
#include "../../Workspace/Desktop/Dock/Dock+NodeRepContainer.m"
#include "../../Workspace/Desktop/Dock/Dock+Dragging.m"
#include "../../Workspace/Desktop/Dock/Dock+Miniatures.m"
#include "../../Workspace/Desktop/Dock/Dock+Insertion.m"

/* The Dock's services are not started on a bare Dock; stopping them is a
 * no-op, as it is in Workspace for a service that never started. */
void DockServiceStop(void)
{
}

#if HAVE_DBUS
void DockServiceDBusStop(void)
{
}
#endif

static BOOL dockFreed = NO;

@interface TornDownDock : Dock
- (void)startRunning;
@end

@implementation TornDownDock

/* What -initForManager: starts: the periodic launch refresh and the
 * thread its rounds run on. */
- (void)startRunning
{
  launchRefreshTimer = [NSTimer scheduledTimerWithTimeInterval: 2.0
                                                        target: self
                                                      selector: @selector(_launchRefreshTimerFired:)
                                                      userInfo: nil
                                                       repeats: YES];
  [self ensureLaunchRefreshThreadRunning];
}

- (void)dealloc
{
  dockFreed = YES;
  [super dealloc];
}

@end

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  TornDownDock *dock = [TornDownDock alloc];
  NSDate *deadline;

  [dock startRunning];
  [dock invalidate];
  [dock release];

  /* The thread notices it is to stop within a second of its run loop. */
  deadline = [NSDate dateWithTimeIntervalSinceNow: 5.0];
  while (dockFreed == NO && [deadline timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
                             beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
  }
  PASS(dockFreed, "a Dock released after -invalidate is freed");

  [pool release];
  return 0;
}
