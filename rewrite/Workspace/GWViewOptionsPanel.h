/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The one view options panel; it follows the front viewer window
 * (S-VIEW-308).  Only its width can be changed (Q-C-0251). */

#import <AppKit/AppKit.h>

@class GWViewerWindowController;

@interface GWViewOptionsPanel : NSPanel
+ (instancetype)sharedPanel;
/* Shows the options of viewer, or nothing useful for nil. */
- (void)followViewer:(GWViewerWindowController *)viewer;
@end
