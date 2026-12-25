/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* How the Item Flow pane and the list below it share the item area of a
 * browsing window (S-VIEW-380), and where the share the divider leaves is
 * kept (S-VIEW-381).  Plain functions, so the rules are tested without a
 * window. */

#import <Foundation/Foundation.h>

@class GWFolderViewState;

/* The share of a window without a stored one: what the earlier Workspace
 * always gave the pane. */
extern const double GWFlowDefaultShare;
/* The pane never gets less, unless the list would get less than its own
 * minimum. */
extern const CGFloat GWFlowMinimumHeight;
/* The list under the pane keeps at least this much: its header and a few
 * rows.  It wins over the pane's minimum. */
extern const CGFloat GWFlowListMinimumHeight;
/* The remainder key of a folder's view state the share is kept under. */
extern NSString *const GWFlowShareKey;

/* The pane's height in an item area of height area when it takes share
 * of it, in whole points, within the two minimums. */
CGFloat GWFlowPaneHeight(CGFloat area, double share);

/* The share a pane dragged to height takes of area, held within the
 * minimums; the default when there is no area. */
double GWFlowShareForHeight(CGFloat height, CGFloat area);

/* The share stored for a folder's window; the default when none or no
 * usable one is stored. */
double GWFlowStoredShare(GWFolderViewState *state);
void GWFlowStoreShare(GWFolderViewState *state, double share);
