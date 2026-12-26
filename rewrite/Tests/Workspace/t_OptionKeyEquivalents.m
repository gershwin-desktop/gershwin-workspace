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
 * Option, and the plain keys are as they were.  A Shift item on a symbol
 * key (View > Show Hidden Files, Command-Shift-period) is the key's: the
 * press matches whatever character Shift makes of it on the layout, and the
 * key without Shift is not the item's (S-CORE-011). */

#import "../Platform/ApplicationTestSupport.h"
#import "GWCommandTable.h"
#import "Testing.h"
#include <X11/keysym.h>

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
- (void)toggleHiddenFiles:(id)sender
{
  [self note:_cmd];
}
- (void)moveToTrash:(id)sender
{
  [self note:_cmd];
}
- (void)emptyTrash:(id)sender
{
  [self note:_cmd];
}
@end

static Recorder *recorder;

/* The action that key with flags performs through the menu bar, as the
 * application sends a key press to it; nil when it is no key of the menu. */
static NSString *PressCode(NSString *key, unsigned short code, NSUInteger flags)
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
                                     keyCode:code];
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

static NSString *Press(NSMenu *menu, NSString *key, NSUInteger flags)
{
  return PressCode(key, 0, flags);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  const NSUInteger cmd = NSCommandKeyMask, shift = NSShiftKeyMask, option = NSAlternateKeyMask;
  START_SET("Option with the keys of the Go places")
  PASS(StartApplicationServer(), "an application can be created");
  NSMenu *main = [GWCommandTable buildMainMenu];
  [NSApp setMainMenu:main];
  recorder = [Recorder new];
  [NSApp setDelegate:(id)recorder];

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

  START_SET("Shift with a symbol key")
  Display *display = XOpenDisplay(NULL);
  unsigned short period = display != NULL ? XKeysymToKeycode(display, XK_period) : 0;
  PASS(period != 0, "the keyboard has a period key");
  PASS_EQUAL(PressCode(@">", period, cmd | shift), @"toggleHiddenFiles:",
             "Command-Shift-period is View > Show Hidden Files, as Shift types > on this layout");
  PASS_EQUAL(Press([NSApp mainMenu], @".", cmd | shift),
             @"toggleHiddenFiles:", "and so when the press says period itself");
  PASS(PressCode(@".", period, cmd) == nil, "Command-period is not the item's");
  PASS(PressCode(@">", period, cmd | shift | option) == nil, "nor is Option-Command-Shift-period");
  PASS_EQUAL(Press([NSApp mainMenu], @"\x7f", cmd), @"moveToTrash:",
             "a Shift item on a control key keeps the toolkit's rule: Command-Backspace is "
             "Move to Trash, not refused as Empty Trash without Shift");
  PASS_EQUAL(Press([NSApp mainMenu], @"\x7f", cmd | shift),
             @"emptyTrash:", "and Command-Shift-Backspace is Empty Trash");
  if (display != NULL) {
    XCloseDisplay(display);
  }
  END_SET("Shift with a symbol key")
  [pool release];
  return 0;
}
