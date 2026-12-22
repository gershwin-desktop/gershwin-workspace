/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The one Summary Info window for more than ten items (S-INSP-401,
 * S-INSP-402): totals counted in the background and a label for all. */

#import <AppKit/AppKit.h>

/* The picture at the top (S-INSP-401): the multiple-selection picture for
 * several items, the item's own for one. */
NSImage *GWSummaryPicture(NSArray *paths);

@interface GWInspectorSummary : NSWindowController <NSWindowDelegate>
+ (instancetype)sharedSummary;
/* Shows the totals of paths, reusing the window. */
- (void)showPaths:(NSArray *)paths;
@end
