/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_NeedsWTP.m - cards of the Items batch whose scenario needs something
 * the Workspace Test Protocol cannot do yet.  Each card has its own set that
 * skips with the reason; WTP-NEEDS.md lists the same gaps.  When the
 * protocol grows the missing call, the set is replaced by the real test. */

#import <Foundation/Foundation.h>
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Q-A-0032")
    SKIP("Q-A-0032 needs WTP: setBackgroundPicture:ofWindow: (view option), then read the icvp record")
  END_SET("Q-A-0032")

  START_SET("Q-A-0033")
    SKIP("Q-A-0033 needs WTP: setListColumns:ofWindow: (names, visibility, order)")
  END_SET("Q-A-0033")

  START_SET("Q-A-0066")
    SKIP("Q-A-0066 needs WTP: setComment:forItem: (the Get Info comment field)")
  END_SET("Q-A-0066")

  START_SET("Q-A-0067")
    SKIP("Q-A-0067 needs WTP: setComment:forItem: plus a lock flag on the fixture")
  END_SET("Q-A-0067")

  START_SET("Q-A-0108")
    SKIP("Q-A-0108 needs WTP: answerPanel:inWindow: (press a named button of a modal panel)")
  END_SET("Q-A-0108")

  START_SET("Q-A-0158")
    SKIP("Q-A-0158 needs WTP: windows of kind drag-image plus a drag that can be held (dragItems:...hold:)")
  END_SET("Q-A-0158")

  START_SET("Q-A-0174")
    SKIP("Q-A-0174 needs WTP: setSearchScope:criteria:inWindow: (content, indexed or not)")
  END_SET("Q-A-0174")

  START_SET("Q-A-0178")
    SKIP("Q-A-0178 needs WTP: dragItems:inWindow:toPoint: (a screen point in the target window)")
  END_SET("Q-A-0178")

  START_SET("Q-A-0183")
    SKIP("Q-A-0183 needs WTP: scrollWindow:to: and a visible-rect query (WTPItemVisible exists, scrolling does not)")
  END_SET("Q-A-0183")

  START_SET("Q-A-0194")
    SKIP("Q-A-0194 needs WTP: mouseEvent:atPoint:inWindow: (down, drag, up, with modifiers)")
  END_SET("Q-A-0194")

  START_SET("Q-A-0195")
    SKIP("Q-A-0195 needs WTP: mouseEvent:atPoint:inWindow: with button and modifiers, and the context menu items")
  END_SET("Q-A-0195")

  START_SET("Q-A-0197")
    SKIP("Q-A-0197 needs WTP: mouseEvent:atPoint:inWindow: with click counts and timing")
  END_SET("Q-A-0197")

  START_SET("Q-A-0212")
    SKIP("Q-A-0212 needs WTP: column scroll offsets in windows (a columns query)")
  END_SET("Q-A-0212")

  START_SET("Q-A-0213")
    SKIP("Q-A-0213 needs WTP: columnsInWindow: (each column's folder or preview)")
  END_SET("Q-A-0213")

  START_SET("Q-A-0215")
    SKIP("Q-A-0215 needs WTP: mouseEvent:atPoint:inWindow: and column widths from columnsInWindow:")
  END_SET("Q-A-0215")

  START_SET("Q-A-0216")
    SKIP("Q-A-0216 needs WTP: operation animation hooks; the contract is the same ColumnLayout lookup by path")
  END_SET("Q-A-0216")

  START_SET("Q-A-0257")
    SKIP("Q-A-0257 needs WTP: mouseEvent:atPoint:inWindow: and the sort column of a list window")
  END_SET("Q-A-0257")

  START_SET("Q-A-0306")
    SKIP("Q-A-0306 needs WTP: dragItems:inWindow:hoverOver:forSeconds: and the windows it opens")
  END_SET("Q-A-0306")

  START_SET("Q-C-0207")
    SKIP("Q-C-0207 needs WTP: selectItems:inWindow: for the Desktop window (the viewer half is tested in t_LookInside)")
  END_SET("Q-C-0207")

  [pool release];
  return 0;
}
