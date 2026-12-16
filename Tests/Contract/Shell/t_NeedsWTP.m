/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_NeedsWTP.m - the cards of the Shell batch that the test protocol
 * cannot observe yet.  Each set skips with the reason; WTP-NEEDS.md names
 * the protocol extension.  When the protocol grows, the check goes in the
 * set of its card. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "ShellHelpers.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Q-B-0089 context menu")
    SKIP("needs WTP: the items of a window's context menu (Q-B-0089)")
  END_SET("Q-B-0089 context menu")
  START_SET("Q-B-0079 icon position write")
    SKIP("needs WTP: move one icon inside an icon view (Q-B-0079)")
  END_SET("Q-B-0079 icon position write")
  START_SET("Q-B-0107 eject root")
    SKIP("needs WTP: select the root disk on the desktop and reach Eject (Q-B-0107)")
  END_SET("Q-B-0107 eject root")
  START_SET("Q-B-0217 volumes")
    SKIP("needs WTP: the mounted volumes as sidebar, desktop and Get Info show them (Q-B-0217)")
  END_SET("Q-B-0217 volumes")
  START_SET("Q-B-0111 start-up folders")
    SKIP("needs WTP: restart with a scratch HOME that lacks the standard folders (Q-B-0111)")
  END_SET("Q-B-0111 start-up folders")
  START_SET("Q-B-0239 X11 scan")
    SKIP("needs WTP: start the application with an X11 client already running (Q-B-0239)")
  END_SET("Q-B-0239 X11 scan")
  START_SET("Q-C-0237 Dock preferences")
    SKIP("needs WTP: read the controls of the Dock preference panel (Q-C-0237)")
  END_SET("Q-C-0237 Dock preferences")
  START_SET("Q-C-0220 discovery start")
    SKIP("needs WTP: observe when network discovery starts after launch (Q-C-0220)")
  END_SET("Q-C-0220 discovery start")

  [pool release];
  return 0;
}
