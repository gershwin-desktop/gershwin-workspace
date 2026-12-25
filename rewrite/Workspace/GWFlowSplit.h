/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* How the Item Flow pane and the list below it share the item area of a
 * browsing window (S-VIEW-380).  Plain functions, so the rules are tested
 * without a window. */

#import <Foundation/Foundation.h>

/* The share of the area the pane takes: what the earlier Workspace
 * always gave it. */
extern const double GWFlowDefaultShare;
/* The pane never gets less, unless the list would get less than its own
 * minimum. */
extern const CGFloat GWFlowMinimumHeight;
/* The list under the pane keeps at least this much: its header and a few
 * rows.  It wins over the pane's minimum. */
extern const CGFloat GWFlowListMinimumHeight;

/* The pane's height in an item area of height area when it takes share
 * of it, in whole points, within the two minimums. */
CGFloat GWFlowPaneHeight(CGFloat area, double share);
