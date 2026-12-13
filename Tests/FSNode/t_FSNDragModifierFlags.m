/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Option copies and Command-Option makes an alias while icons are dragged,
 * but the keys were read from +[NSEvent modifierFlags], which this AppKit
 * leaves at 0: every drag moved.  The keys are now taken from the events
 * themselves; a timer tick carries none and changes nothing. */

#import "Testing.h"
#import <AppKit/AppKit.h>
#import "FSNFunctions.h"

static NSEvent *mouseEvent(NSEventType type, NSUInteger flags)
{
  return [NSEvent mouseEventWithType: type
                            location: NSZeroPoint
                       modifierFlags: flags
                           timestamp: 0
                        windowNumber: 0
                             context: nil
                         eventNumber: 0
                          clickCount: 1
                            pressure: 1.0];
}

static NSEvent *otherEvent(NSEventType type)
{
  return [NSEvent otherEventWithType: type
                            location: NSZeroPoint
                       modifierFlags: 0
                           timestamp: 0
                        windowNumber: 0
                             context: nil
                             subtype: 0
                               data1: 0
                               data2: 0];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSUInteger flags;

  flags = FSNModifierFlagsAfterEvent(mouseEvent(NSLeftMouseDragged, NSAlternateKeyMask), 0);
  PASS(flags == NSAlternateKeyMask, "a drag event brings the keys held with it");
  PASS(FSNDragOperationForModifierFlags(flags) == NSDragOperationCopy, "Option copies");

  flags = FSNModifierFlagsAfterEvent(otherEvent(NSPeriodic), flags);
  PASS(flags == NSAlternateKeyMask, "a timer tick keeps the keys the last event brought");

  flags = FSNModifierFlagsAfterEvent(mouseEvent(NSLeftMouseDragged, 0), flags);
  PASS(FSNDragOperationForModifierFlags(flags) == NSDragOperationMove,
       "with Option let go, the drag moves again");
  PASS(FSNDragOperationForModifierFlags(NSCommandKeyMask | NSAlternateKeyMask)
           == NSDragOperationLink,
       "Command-Option links");

  [pool release];
  return 0;
}
