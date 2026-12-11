/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* The list a folder window shows its search results in: the files found
 * in many folders, as rows of the window's own list view.  The folder the
 * search started in is the list's shown node; the rows are not its items. */

#import "GWViewerListView.h"
#import <Foundation/Foundation.h>

@interface GWSearchResultsDataSource : GWViewerListViewDataSource {
  NSMutableArray *results; /* FSNode, in the order found */
}

/* Starts an empty list for a search that starts in folder. */
- (void)showResultsOfSearchInNode:(FSNode *)folder;

/* Adds found files; paths already listed are skipped. */
- (void)addResultPaths:(NSArray *)paths;

/* Removes the rows of these paths. */
- (void)removeResultPaths:(NSArray *)paths;

- (NSUInteger)resultCount;

@end

@interface GWSearchResultsView : GWViewerListView

- (id)initWithFrame:(NSRect)rect forViewer:(id)vwr;

- (void)showResultsOfSearchInNode:(FSNode *)folder;
- (void)addResultPaths:(NSArray *)paths;
- (void)removeResultPaths:(NSArray *)paths;
- (NSUInteger)resultCount;

@end
