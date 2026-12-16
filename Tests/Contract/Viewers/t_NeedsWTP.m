/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_NeedsWTP.m - cards of the Viewers batch whose contract needs something
 * the Workspace Test Protocol cannot do yet.  Each card has its own set that
 * skips with the missing piece named; the scenario to write once it exists
 * is in the comment above the set.  The same list is in WTP-NEEDS.md. */

#import "ViewersCommon.h"

#define NEEDS(card, what) \
  START_SET(card) \
    SKIP("needs WTP: " what) \
  END_SET(card)

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  /* Nothing is asked of the application here, so the skips hold with or
   * without one; they are listed so the missing protocol pieces stay visible. */

  /* Smart folder opens over the folder it searches, a second request raises
   * the open one: needs a way to create and open a saved search. */
  NEEDS("Q-B-0244", "creating and opening a saved search (-openFolder: on a saved search file)")
  /* Hidden state: scroll offset of a window restored after open. */
  NEEDS("Q-C-0094", "reading and setting the scroll offset of a viewer")
  /* Right click on empty space and on an unselected row. */
  NEEDS("Q-C-0107", "-contextMenuAtPoint:inWindow: (right click) and the menu items it yields")
  NEEDS("Q-C-0109", "-contextMenuAtPoint:inWindow: (right click) and the selection after it")
  /* Sidebar rows, highlight, option-activation, volume events. */
  NEEDS("Q-C-0115", "-sidebarItemsInWindow: and a way to mount or change a volume root")
  NEEDS("Q-C-0117", "-sidebarItemsInWindow: with the highlighted row, and a saved search")
  NEEDS("Q-C-0118", "-sidebarItemsInWindow: and a way to mount or change a volume root")
  NEEDS("Q-C-0119", "a mount event delivered by the test, and the window list after it")
  NEEDS("Q-C-0120", "-activateSidebarItem:inWindow:modifiers:")
  /* Toolbar items. */
  NEEDS("Q-C-0092", "-toolbarItemsInWindow: with their enabled state")
  NEEDS("Q-C-0122", "-toolbarItemsInWindow: with their enabled state")
  NEEDS("Q-C-0125", "-typeIntoSearchField:inWindow: and -toolbarItemsInWindow:")
  NEEDS("Q-C-0126", "-pathMenuItemsInWindow: and an identity of the open menu")
  NEEDS("Q-C-0128", "-customizeToolbar and reading the toolbar configuration key from the defaults")
  /* Drag details, animation, services. */
  NEEDS("Q-C-0130", "-dragItems:... with a dwell time over a folder (spring-loading) and a confirmation panel")
  NEEDS("Q-C-0142", "-openAnimationsInProgress with the icon each animation grows from")
  NEEDS("Q-C-0145", "a network service entry in a folder listing")
  /* Layout of the preview pane. */
  NEEDS("Q-C-0077", "-previewPaneFrameInWindow: (the pane is not in any window description)")
  NEEDS("Q-C-0090", "-previewPaneFrameInWindow: (the pane is not in any window description)")

  [pool release];
  return 0;
}
