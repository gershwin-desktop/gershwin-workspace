/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The list view (Views.md section 2): rows under a header of the store's
 * columns.  Every column keeps its own sort direction; the header stays at
 * the top of the visible part while the rows scroll under it. */

#import "GWLayoutHost.h"

@class GWListLayout;

@protocol GWListLayoutDelegate <NSObject>
/* The user sorted by another column or turned the direction. */
- (void)listLayoutDidChangeSort:(GWListLayout *)list;
@end

@interface GWListLayout : NSView <GWLayoutView>
@property (nonatomic, weak) id<GWListLayoutDelegate> delegate;
@property (nonatomic) CGFloat textSize;
@property (nonatomic) CGFloat iconSize;
@property (nonatomic) BOOL useRelativeDates;
/* The lsvp "columns" dictionary: name -> {index, width, visible, ascending}. */
@property (nonatomic, copy) NSDictionary *columns;
@property (nonatomic, copy) NSString *sortColumn;

/* The store names of the columns shown, left to right. */
- (NSArray *)visibleColumnNames;
- (CGFloat)headerHeight;
/* Clicks the header of a column as the user would (S-VIEW-109). */
- (void)sortByColumn:(NSString *)name;
@end
