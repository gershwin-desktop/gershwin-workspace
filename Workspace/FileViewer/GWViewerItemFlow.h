/*
 * GWViewerItemFlow.h - the carousel of a folder window in Item Flow view.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import <AppKit/AppKit.h>

@class FSNListView;
@class ItemFlowView;

/* Item Flow view is the list view with a carousel above it: the pictures
 * of the list's rows, in the list's order, the selected one in front with
 * its name under it.  The list stays the window's node view, so selecting,
 * opening, renaming and dragging work as they do in list view; the
 * carousel follows the list's selection, and browsing the carousel selects
 * in the list. */
@interface GWViewerItemFlow : NSObject {
  FSNListView *_listView;
  NSView *_view;
  ItemFlowView *_flowView;
  NSTextField *_nameField;
  NSTextField *_kindField;
  /* The slider under the captions, to run through the items quickly. */
  NSView *_slider;
  /* The nodes of the list's rows, and the picture made for each so far
   * (NSNull until it is needed). */
  NSArray *_nodes;
  NSMutableArray *_pictures;
  /* Set while the carousel is moved to the list's selection, so that the
   * move is not taken for the user browsing. */
  BOOL _followingList;
}

- (id)initWithListView:(FSNListView *)listView;

/* The carousel with the name and kind of the front item under it, for the
 * window to lay out above the list. */
- (NSView *)view;

/* Takes the list's rows again where they changed, and brings the first
 * selected one to the front. */
- (void)listDidChange;

@end
