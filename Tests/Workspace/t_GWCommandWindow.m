/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Which window a View command such as Clean Up works on. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "GWCommandWindow.h"

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSWindow *folder, *desktop, *other;
  NSMenuItem *item;

  if (getenv("DISPLAY") == NULL)
    {
      printf("no DISPLAY, skipping\n");
      [arp release];
      return 0;
    }
  [NSApplication sharedApplication];
  folder = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 100, 100)
                                       styleMask: NSTitledWindowMask
                                         backing: NSBackingStoreBuffered
                                           defer: YES];
  desktop = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 100, 100)
                                        styleMask: NSBorderlessWindowMask
                                          backing: NSBackingStoreBuffered
                                            defer: YES];
  other = [[NSWindow alloc] initWithContentRect: NSMakeRect(0, 0, 100, 100)
                                      styleMask: NSTitledWindowMask
                                        backing: NSBackingStoreBuffered
                                          defer: YES];
  item = [[NSMenuItem alloc] initWithTitle: @"Clean Up" action: NULL keyEquivalent: @""];

  [item setRepresentedObject: folder];
  PASS(GWWindowForCommand(item, nil) == folder,
       "a context menu item works on the window it was opened in, with no window in front");
  PASS(GWWindowForCommand(item, desktop) == folder,
       "a context menu item of a folder window does not tidy the Desktop in front of it");

  [item setRepresentedObject: @"/home/tester"];
  PASS(GWWindowForCommand(item, other) == other,
       "an item naming no window works on the window the menu bar acts on");
  [item setRepresentedObject: nil];
  PASS(GWWindowForCommand(item, folder) == folder, "so does a menu bar item");
  PASS(GWWindowForCommand(nil, nil) == nil, "without any window there is none");

  [item release];
  [folder release];
  [desktop release];
  [other release];
  [arp release];
  return 0;
}
