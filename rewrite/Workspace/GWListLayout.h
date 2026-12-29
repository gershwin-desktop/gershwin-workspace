/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The list view (Views.md section 2): rows under a header of the store's
 * columns.  Every column keeps its own sort direction; the header is the
 * scroll view's, so the rows scroll under it (S-VIEW-127).  Nothing is made
 * per row: a row's place is arithmetic, and only the rows near the viewport
 * are decorated and keep their texts (S-VIEW-128). */

#import "GWLayoutHost.h"
#import <GWCore/GWCore.h>

@class GWListLayout;

@protocol GWListLayoutDelegate <NSObject>
/* The user sorted by another column or turned the direction. */
- (void)listLayoutDidChangeSort:(GWListLayout *)list;
@optional
/* A folder was expanded or folded. */
- (void)listLayoutDidChangeRows:(GWListLayout *)list;
@end

/* The list's text size is 10 to 16 points (S-VIEW-115). */
static inline CGFloat GWListTextSize(CGFloat size)
{
  return MIN(16, MAX(10, size));
}

@interface GWListLayout : NSView <GWLayoutView, GWFolderModelObserver>
@property (nonatomic, weak) id<GWListLayoutDelegate> delegate;
@property (nonatomic) CGFloat textSize;
@property (nonatomic) CGFloat iconSize;
@property (nonatomic) BOOL useRelativeDates;
/* The lsvp "columns" dictionary: name -> {index, width, visible, ascending}. */
@property (nonatomic, copy) NSDictionary *columns;
@property (nonatomic, copy) NSString *sortColumn;

/* The store names of the columns shown, left to right. */
- (NSArray *)visibleColumnNames;
/* The columns dictionary with every column's place, width, visibility
 * and direction as shown, numbered as one order (E21), for storing a
 * user's change of a folder that had no columns of its own. */
- (NSDictionary *)effectiveColumns;
/* Clicks the header of a column as the user would (S-VIEW-109): sorts by
 * it and shows the top of the list. */
- (void)sortByColumn:(NSString *)name;
/* The window shows another folder: the next first click on each column
 * sorts in its natural direction again (S-VIEW-109), and the Size column
 * forgets the room the last folder's sizes took (S-VIEW-108). */
- (void)forgetSortDirections;

/* Disclosure (S-VIEW-124): expands or folds the folder row at path;
 * recursive expands below it as an option-click does, at most
 * GWExpansionRowLimit rows (S-CORE-049), or folds it with all below. */
- (void)toggleFolder:(NSString *)path recursive:(BOOL)recursive;
/* Folds every folder, as when the window shows another folder. */
- (void)collapseAll;
/* 0 for the folder's own items, one more per expanded folder above. */
- (NSInteger)levelOfItem:(GWItem *)item;

/* Calculated folder sizes, path -> NSNumber (S-VIEW-122).  Setting them
 * redraws the cells only; the rows keep their order (S-CORE-024) until
 * -sortWhenSettled. */
@property (nonatomic, copy) NSDictionary *folderSizes;
/* Sorts again once no mouse button is held, so rows never move under the
 * pointer during a drag (S-VIEW-113). */
- (void)sortWhenSettled;

/* The text of every shown column of item, by column name. */
- (NSDictionary *)cellsOfItem:(GWItem *)item;
@end
