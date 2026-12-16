/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_NeedsWTP.m - cards whose test needs a WTP call that does not exist yet.
 * Each set states what it will check; it skips with the missing call.  See
 * WTP-NEEDS.md. */

#import "Testing.h"
#import "WTPExpect.h"
#import "MiscSupport.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client = [WTPClient connectWithTimeout: 3.0];

  START_SET("Q-C-0035 / Q-C-0046 background picture alias")
    /* Choose a background picture for a folder, then parse the pict record:
     * an alias record whose volume name is the mount point name of the root
     * volume, with the older path records written as well.  The WTP call
     * exists (setViewOption), but the old application builds the alias from
     * the volume list, which does not resolve in the isolated test session,
     * so the record cannot be observed there. */
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    SKIP("needs a test session in which the volume list resolves the picture's mount point")
  END_SET("Q-C-0035 / Q-C-0046 background picture alias")

  START_SET("Q-B-0018 one icon change reaches every presentation")
    /* Show a folder with a picture in icon, list and column view; once the
     * preview icon arrived, every presentation shows it, not the generic icon. */
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    SKIP("needs WTP: item description key naming the icon shown (generic or preview)")
  END_SET("Q-B-0018 one icon change reaches every presentation")

  START_SET("Q-B-0189 stack order")
    /* The Dock stack of a folder lists items in the same order as the folder
     * window (the window half is in t_Navigation.m). */
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    SKIP("needs WTP: open a Dock stack and list its items")
  END_SET("Q-B-0189 stack order")

  START_SET("Q-B-0190 stack scroller")
    /* A stack whose document is exactly as tall as its view keeps a visible,
     * non-auto-hiding scroller and does not re-tile in a loop. */
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    SKIP("needs WTP: open a Dock stack and report its scroller state")
  END_SET("Q-B-0190 stack scroller")

  START_SET("Q-B-0211 hidden desktop does not redraw")
    /* Hide the desktop, change files on it, count redraws: none. */
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    SKIP("needs WTP: a per-window redraw counter, and a way to hide the desktop window")
  END_SET("Q-B-0211 hidden desktop does not redraw")

  [pool release];
  return 0;
}
