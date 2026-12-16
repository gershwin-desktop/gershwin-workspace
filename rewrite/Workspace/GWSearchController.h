/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The search of one viewer window (Search.md section 1): the bar with its
 * scope, match and criteria rows built from the criteria table, the query
 * it runs and the results it hands the window.  A search is a view of a
 * query, never a folder: the window keeps its folder and shows the results
 * in its list layout while the search lasts (S-SRCH-002, S-SRCH-400). */

#import <AppKit/AppKit.h>
#import <GWCore/GWCore.h>

@protocol GWSearchHost <NSObject>
/* The folder the window shows; the search starts there (S-SRCH-011). */
- (NSString *)searchFolderPath;
/* The results, the title or the bar's height changed. */
- (void)searchDidChange;
/* The user ended the search by emptying a plain text search (S-SRCH-002). */
- (void)searchShouldEnd;
@end

@interface GWSearchController : NSObject

- (instancetype)initWithHost:(id<GWSearchHost>)host;

@property (nonatomic, readonly, getter=isActive) BOOL active;
/* The bar above the results (S-SRCH-010); nil while no search is shown. */
@property (nonatomic, readonly, strong) NSView *bar;
@property (nonatomic, readonly) CGFloat barHeight;
/* "Searching" and the folder's name in curly quotes (S-SRCH-001). */
@property (nonatomic, readonly, copy) NSString *windowTitle;
/* The results found so far, as items, in the order found. */
@property (nonatomic, readonly, copy) NSArray *resultItems;
@property (nonatomic, readonly, strong) GWMetadataQuery *query;
/* The field in the bar, for a window without a toolbar search field. */
@property (nonatomic, readonly, strong) NSTextField *barField;

/* Adds a search field to the bar, for a window without a toolbar. */
- (void)addBarField;
/* File > Find: a search of folder, nothing to find yet. */
- (void)beginInFolder:(NSString *)folder;
/* Stops the query and drops the bar and the results. */
- (void)end;
/* The text of the search field; a search runs after a pause (S-SRCH-201). */
- (void)fieldTextChanged:(NSString *)text;

@end
