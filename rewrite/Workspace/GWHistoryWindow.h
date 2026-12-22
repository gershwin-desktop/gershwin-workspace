/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Go > Recents: a small "History" window listing the folders the active
 * window has shown, in its Back and Forward order, with the one it shows
 * selected, as the old application lists them.  A double click takes that
 * window to the folder, as Back and Forward would. */

#import <AppKit/AppKit.h>

/* What a window offers the History window: its Back and Forward list. */
@protocol GWHistorySource <NSObject>
/* The folders, oldest first. */
- (NSArray *)historyPaths;
/* The index of the folder shown. */
- (NSInteger)historyPosition;
/* Shows the folder at index, as steps of Back or Forward would. */
- (void)goToHistoryPosition:(NSInteger)position;
@end

/* Posted by a source when its list or position changed. */
extern NSString *const GWHistoryDidChangeNotification;

/* The row of a folder: its name, then the folder it is in ("fx -
 * /home/me"; the root is "System Disk - /"). */
NSString *GWHistoryEntryTitle(NSString *path);

@interface GWHistoryWindow : NSWindowController <NSTableViewDataSource, NSTableViewDelegate>
+ (instancetype)sharedHistory;
/* Shows the window with the list of source; it follows whichever window
 * with a history becomes key later. */
- (void)showHistoryOf:(id<GWHistorySource>)source;
@end
