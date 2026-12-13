/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GWTerminationSignal - SIGTERM ends Workspace from its run loop, never
 * from inside the signal handler.  The X11 backend's handler sent
 * -terminate: from the handler itself; a signal that landed while the main
 * thread was in Xlib left terminate: waiting forever for the display lock
 * the interrupted call held, and Workspace only went away with kill -9. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "GWTerminationSignal.h"

#include <signal.h>

static int terminateCalls;
static BOOL calledInsideHandler;
static volatile sig_atomic_t inHandler;

@interface RecordingApplication : NSApplication
@end

@implementation RecordingApplication
- (void)terminate:(id)sender
{
  terminateCalls++;
  if (inHandler)
    {
      calledInsideHandler = YES;
    }
}
@end

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
#ifndef _WIN32
  NSDate *limit;
  struct sigaction installed;

  [RecordingApplication sharedApplication];
  GWTerminateOnSignalsFromRunLoop();

  /* The handler that ran must be ours: mark the time it runs by wrapping
   * the raise, which runs the handler before it returns. */
  inHandler = 1;
  raise(SIGTERM);
  inHandler = 0;
  PASS(terminateCalls == 0 && calledInsideHandler == NO,
       "the signal handler itself does not terminate");

  limit = [NSDate dateWithTimeIntervalSinceNow: 5.0];
  while (terminateCalls == 0 && [limit timeIntervalSinceNow] > 0)
    {
      [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
                               beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];
    }
  PASS(terminateCalls == 1, "the run loop terminates the application");

  /* A modal panel runs the loop in its own mode; the signal must still
   * get through there. */
  raise(SIGINT);
  limit = [NSDate dateWithTimeIntervalSinceNow: 5.0];
  while (terminateCalls == 1 && [limit timeIntervalSinceNow] > 0)
    {
      [[NSRunLoop currentRunLoop] runMode: NSModalPanelRunLoopMode
                               beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.1]];
    }
  PASS(terminateCalls == 2, "SIGINT is handled the same way, in a modal panel too");

  sigaction(SIGTERM, NULL, &installed);
  PASS(installed.sa_handler != SIG_DFL && installed.sa_handler != SIG_IGN,
       "SIGTERM stays handled for the next signal");
#else
  PASS(1, "Windows has no SIGTERM from a session manager");
#endif
  [arp release];
  return 0;
}
