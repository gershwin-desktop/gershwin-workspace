/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The icon view (Views.md section 1): an icon above or beside a name plate,
 * on a grid or where the user put it.  It lays out, draws and hit-tests;
 * what a press or a key means is the collection controller's business.
 * Places are icon centres in the store's coordinates (origin top left, y
 * down), which are this flipped view's own. */

#import "GWLayoutHost.h"

@class GWIconGrid;

/* An item that brings its own picture, such as a disk on the desktop,
 * whose path alone would give a folder's. */
@protocol GWItemPicture
- (NSImage *)itemPicture;
@end

/* A title keeps this much free on its left (S-VIEW-023). */
extern const CGFloat GWPlateTitleMargin;
/* Where a plate's text is drawn: the plate less the margin on both sides, so a
 * left aligned title never touches the edge. */
NSRect GWPlateTitleRect(NSRect plate);

@protocol GWIconLayoutDelegate <NSObject>
/* The places the user changed by dragging icons inside the view. */
- (void)iconLayoutDidMoveItems;
@end

@interface GWIconLayout : NSView <GWLayoutView>
@property (nonatomic, weak) id<GWIconLayoutDelegate> delegate;

/* The grid rules; a subclass with other rules (the desktop) names its own
 * class, and configures the instance through -grid. */
+ (Class)gridClass;
@property (nonatomic, readonly) GWIconGrid *grid;
/* Paints behind the icons: white, unless a subclass paints a picture. */
- (void)drawBackgroundInRect:(NSRect)rect;
/* Names drawn light with a shadow, readable over a picture (S-DESK-025). */
@property (nonatomic) BOOL lightNames;

/* The widest a line of a name may be, its title margins not counted. */
- (CGFloat)plateWidth;

/* View options (S-VIEW-001, S-VIEW-007, S-VIEW-008). */
@property (nonatomic) CGFloat iconSize;
@property (nonatomic) CGFloat textSize;
@property (nonatomic) CGFloat gridSpacing;
@property (nonatomic) BOOL labelOnRight;
/* Cells wider than tall with the label below, as folder windows lay them
 * out (S-VIEW-001); the desktop keeps square ones. */
@property (nonatomic) BOOL wideCells;
@property (nonatomic) BOOL showItemInfo;
@property (nonatomic) BOOL snapToGrid;
/* Icons kept in the folder's order, stored places ignored (S-VIEW-015). */
@property (nonatomic) BOOL arranged;
/* (T-036) Pictures of content rather than type icons (S-PREF-301,
 * S-VIEW-009). */
@property (nonatomic) BOOL showsIconPreview;
/* (T-036) Items flying to the Trash: icon and name are not drawn
 * (S-OPS-409). */
@property (nonatomic, copy) NSSet *flyingPaths;

/* Stored places by item name. */
@property (nonatomic, copy) NSDictionary *storedPlaces;
/* The place to lay a stored one out at, nil for the grid (S-VIEW-033). */
- (NSValue *)usablePlaceForStored:(NSValue *)stored;
/* The place of every shown item, as the layout shows it. */
- (NSDictionary *)shownPlaces;
/* Puts items on the grid in this order and stores the places (Clean Up). */
- (void)placeOnGridInOrder:(NSArray *)items;
/* Items that will appear by these names land at point (S-VIEW-035 b). */
- (void)expectNames:(NSArray *)names atPoint:(NSPoint)point;

/* Re-tiles for the visible size of the scroll view (S-VIEW-006). */
- (void)tileForVisibleSize:(NSSize)size;
- (void)setBandRect:(NSRect)band;
/* Moves items by offset and stores their places (S-CORE-087). */
- (void)moveItems:(NSArray *)items by:(NSSize)offset;
@end
