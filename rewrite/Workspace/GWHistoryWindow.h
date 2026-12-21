/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Go > Recents: a small window listing the folders the windows showed last,
 * newest first (the list of Go > Recent Folders).  A double click opens
 * the folder. */

#import "GWAppDelegate.h"
#import <AppKit/AppKit.h>

@interface GWHistoryWindow : NSWindowController <NSTableViewDataSource, NSTableViewDelegate>
+ (instancetype)sharedHistory;
/* Shows the window with the current list; owner opens the chosen folder. */
- (void)showForOwner:(GWAppDelegate *)owner;
@end
