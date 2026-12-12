/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* A search shown in a folder window: the query the window's search bar
 * and search field edit, the search tool that runs it, and the results
 * it hands to the window's list.  The window owns one while it shows
 * search results and lays out the bar and the list itself. */

#ifndef GW_SEARCH_CONTROLLER_H
#define GW_SEARCH_CONTROLLER_H

#import "GWSearchBar.h"
#import "GWSearchEngine.h"
#import "GWSearchQuery.h"
#import <AppKit/AppKit.h>

@class GWSearchController;
@class GWSearchResultSet;
@class GWSearchResultsView;

/* What the window that shows the search is asked to do. */
@protocol GWSearchControllerWindow
/* The search bar changed its height. */
- (void)searchControllerNeedsLayout:(GWSearchController *)controller;
/* The title of the search changed. */
- (void)searchControllerDidChangeTitle:(GWSearchController *)controller;
/* The search bar's Save button was pressed. */
- (void)searchControllerSave:(GWSearchController *)controller;
/* The number of results changed. */
- (void)searchControllerDidChangeResults:(GWSearchController *)controller;
@end

@interface GWSearchController : NSObject <GWSearchBarDelegate, GWSearchEngineDelegate> {
  id<GWSearchControllerWindow> window; /* not retained, it owns the controller */
  GWSearchQuery *query;
  GWSearchEngine *engine;
  GWSearchResultSet *found;
  GWSearchBar *bar;
  GWSearchResultsView *resultsView; /* not retained, the window's scroll view has it */
  NSString *smartFolderPath;
  NSString *smartFolderName;
}

- (id)initWithQuery:(GWSearchQuery *)aQuery window:(id<GWSearchControllerWindow>)aWindow;

- (GWSearchQuery *)query;
- (GWSearchBar *)bar;

/* The list the results go to; a new list gets the results found so far. */
- (void)setResultsView:(GWSearchResultsView *)view;

/* The text of the window's search field. */
- (void)setText:(NSString *)text;

/* Runs the query again from the start, as after a file was saved. */
- (void)restart;
- (void)stop;
- (BOOL)isSearching;

/* The smart folder the search was opened from or saved as, or nil. */
- (NSString *)smartFolderPath;
- (void)setSmartFolderPath:(NSString *)path;

/* The name of a search shown by name, such as one in the sidebar; nil
 * for one that is called after where it looks. */
- (NSString *)name;
- (void)setName:(NSString *)name;

/* What the window is called while it shows the search. */
- (NSString *)title;

/* Files changed: results that are gone leave the list and the count. */
- (void)resultsDidChange;

/* Stops the search for good, before the window lets go of it. */
- (void)invalidate;

@end

#endif /* GW_SEARCH_CONTROLLER_H */
