/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The key of a Go place that has a counterpart in the other domain also
 * chooses it with Option held, and the command then reads Option from that
 * key press as it reads it from the keyboard for a choice made in the menu
 * (S-VIEW-363, S-PLAT-403).  The toolkit matches a key equivalent only
 * with exactly the item's modifiers, so Shift-Command-A with Option was no
 * key of the menu at all.  A key with no counterpart stays unmatched with
 * Option, and the plain keys are as they were. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWCommandTable.h"
#import "Testing.h"

/* Takes the actions of the Go places and keeps the last one with the
 * modifier flags of the event it came with. */
@interface Recorder : NSObject {
@public
  NSString *action;
  NSUInteger flags;
}
@end

@implementation Recorder
- (void)note:(SEL)selector
{
  [action release];
  action = [NSStringFromSelector(selector) retain];
  flags = [[NSApp currentEvent] modifierFlags];
}
- (void)goToApplications:(id)sender
{
  [self note:_cmd];
}
- (void)goToHome:(id)sender
{
  [self note:_cmd];
}
- (void)goToComputer:(id)sender
{
  [self note:_cmd];
}
- (void)goToDesktop:(id)sender
{
  [self note:_cmd];
}
- (void)goToUtilities:(id)sender
{
  [self note:_cmd];
}
@end

static Recorder *recorder;

/* The action that key with flags performs through the menu bar, as the
 * application sends a key press to it; nil when it is no key of the menu. */
static NSString *Press(NSMenu *menu, NSString *key, NSUInteger flags)
{
  NSEvent *event = [NSEvent keyEventWithType:NSKeyDown
                                    location:NSZeroPoint
                               modifierFlags:flags
                                   timestamp:0
                                windowNumber:0
                                     context:nil
                                  characters:key
                 charactersIgnoringModifiers:key
                                   isARepeat:NO
                                     keyCode:0];
  [recorder->action release];
  recorder->action = nil;
  recorder->flags = 0;
  /* Taken from the queue as the run loop takes it, so that it is the
   * application's current event while the command runs. */
  [NSApp postEvent:event atStart:YES];
  [NSApp sendEvent:[NSApp nextEventMatchingMask:NSAnyEventMask
                                      untilDate:[NSDate distantFuture]
                                         inMode:NSDefaultRunLoopMode
                                        dequeue:YES]];
  return recorder->action;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("Option with the keys of the Go places")
  PASS(StartApplicationServer(), "an application can be created");
  NSMenu *main = [GWCommandTable buildMainMenu];
  [NSApp setMainMenu:main];
  recorder = [Recorder new];
  [NSApp setDelegate:(id)recorder];
  const NSUInteger cmd = NSCommandKeyMask, shift = NSShiftKeyMask, option = NSAlternateKeyMask;

  PASS_EQUAL(Press(main, @"A", cmd | shift),
             @"goToApplications:", "Shift-Command-A is Go > Applications");
  PASS((recorder->flags & option) == 0, "the plain key carries no Option to the command");
  PASS_EQUAL(Press(main, @"A", cmd | shift | option),
             @"goToApplications:", "Option-Shift-Command-A is Go > Applications too");
  PASS((recorder->flags & option) != 0,
       "the command reads Option from the key press, so it opens the other domain");
  PASS_EQUAL(Press(main, @"H", cmd | shift | option),
             @"goToHome:", "Option-Shift-Command-H is Go > Home, which then opens Computer");
  PASS_EQUAL(Press(main, @"C", cmd | shift | option),
             @"goToComputer:", "Option-Shift-Command-C is Go > Computer, which then opens Home");
  PASS(Press(main, @"D", cmd | shift | option) == nil,
       "Option-Shift-Command-D is no key: Desktop has no counterpart");
  PASS(Press(main, @"U", cmd | shift | option) == nil,
       "Option-Shift-Command-U is no key: Utilities has no counterpart");
  PASS_EQUAL(Press(main, @"D", cmd | shift), @"goToDesktop:", "Shift-Command-D is Go > Desktop");
  END_SET("Option with the keys of the Go places")
  [pool release];
  return 0;
}
