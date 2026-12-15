/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_ViewOptionsPanelSaves - a change made in View Options is written to
 * the folder once, even when the panel moves to another window, or the
 * window closes, before the short wait for more changes is over. */

#import "GWViewOptionsPanel.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

@interface GWViewOptionsPanel (SavingUnderTest)
- (void)noteChangeWhileDragging:(BOOL)dragging;
- (void)flushPendingPersist;
@end

/* Counts the writes instead of making them: which folder is written, and
 * how, is GWViewOptionsModel's and GWViewSettingsManager's business. */
@interface CountingOptionsPanel : GWViewOptionsPanel
{
@public
  int writes;
}
@end

@implementation CountingOptionsPanel
- (void)persist
{
  writes++;
}
@end

static void
runFor(NSTimeInterval seconds)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: seconds];

  while ([until timeIntervalSinceNow] > 0)
    {
      [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode beforeDate: until];
    }
}

int
main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  CountingOptionsPanel *options;

  [NSApplication sharedApplication];
  options = [CountingOptionsPanel new];

  [options flushPendingPersist];
  PASS(options->writes == 0, "with nothing changed, moving on writes nothing");

  [options noteChangeWhileDragging: NO];
  [options flushPendingPersist];
  PASS(options->writes == 1, "a change is written when the panel moves on before the wait is over");
  runFor(0.6);
  PASS(options->writes == 1, "and not a second time when the wait would have been over");

  [options noteChangeWhileDragging: YES];
  [options flushPendingPersist];
  PASS(options->writes == 2, "a change still being dragged is written when the panel moves on");

  [options noteChangeWhileDragging: NO];
  [options noteChangeWhileDragging: NO];
  runFor(0.6);
  PASS(options->writes == 3, "changes in quick succession are written once after the wait");
  [options flushPendingPersist];
  PASS(options->writes == 3, "and moving on after that writes nothing more");

  [options release];
  [pool release];
  return 0;
}
