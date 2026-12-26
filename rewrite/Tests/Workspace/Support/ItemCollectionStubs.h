/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* What the operations stand-in was asked to rename: pairs of the old path
 * and the new name. */

#import <Foundation/Foundation.h>

NSMutableArray *GWStubRenameRequests(void);
/* The rectangles (in the layout's view) the open animation was asked to
 * start from, in order (S-PLAT-311). */
NSMutableArray *GWStubOpenAnimations(void);
/* What Open With was asked: pairs of the application and the paths. */
NSMutableArray *GWStubOpenedWith(void);
/* Paths starting with this are "in the Trash" for the stand-in; nil for none. */
extern NSString *GWStubTrashedPrefix;

#import "GWLayoutHost.h"

/* A row of items, 100 points apart, each 80 wide: the icon above the name.
 * With extendsRanges it behaves as a list (Up and Down reach the ends when
 * nothing is selected), without it as an icon view (any arrow reaches the
 * first item). */
@interface GWFakeLayout : NSObject <GWLayoutView>
@property (nonatomic, copy) NSArray *items;
@property (nonatomic) BOOL listLike;
@property (nonatomic, strong) NSView *view;
@property (nonatomic) NSRect lastBand;
/* What -rowsShowingItems: answers, as a list sorting its rows and showing
 * those of expanded folders would; nil shows the items as they come. */
@property (nonatomic, copy) NSArray *shownRows;
- (NSPoint)pointInItemAtIndex:(NSUInteger)index;
- (NSPoint)pointInLabelAtIndex:(NSUInteger)index;
@end
