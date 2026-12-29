/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The view-independent rules of the item collection (Core.md 2.3, 2.4)
 * and of the icon grid (Views.md 1.1, 1.2): pure functions over names and
 * rectangles, so they are tested without a window. */

#import <Foundation/Foundation.h>

/* Type-ahead (S-CORE-072, S-CORE-073): the typed prefix lives for the
 * timeout between keystrokes. */
@interface GWTypeSelect : NSObject
@property (nonatomic) NSTimeInterval timeout; /* 1.0 by default */
/* The text typed so far once characters were typed at time, or nil when
 * the keystroke is not text.  The caller finds the item it selects
 * (GWIndexOfTypedNameInItems). */
- (NSString *)textAfterTyping:(NSString *)characters atTime:(NSTimeInterval)time;
/* The index in names (in name order) to select after typing characters
 * at time, or NSNotFound when the keystroke is not text. */
- (NSUInteger)indexAfterTyping:(NSString *)characters
                        atTime:(NSTimeInterval)time
                       inNames:(NSArray *)names;
/* YES while a typed run is open at time: a space then is text, not Look
 * Inside (S-CORE-073). */
- (BOOL)isTypingAtTime:(NSTimeInterval)time;
- (void)reset;
@end

/* Arrow keys in a free layout (S-CORE-065): the index of the nearest rect
 * from rects[from] in direction (0 left, 1 right, 2 up, 3 down; y grows
 * downward), or NSNotFound.  Rects in line come first, then those within
 * 45 degrees of the arrow, the more off course the farther. */
NSUInteger GWNearestRectInDirection(NSArray *rects, NSUInteger from, NSInteger direction);

/* An icon grid (S-VIEW-001 to S-VIEW-006, S-VIEW-012 to S-VIEW-015,
 * S-VIEW-032).  Coordinates are those of the store: origin top left, y
 * down; a place is the icon centre. */
@interface GWIconGrid : NSObject
@property (nonatomic) CGFloat cellWidth;
@property (nonatomic) CGFloat cellHeight;
@property (nonatomic) CGFloat margin;
/* Offset of the icon centre from the top left of its cell. */
@property (nonatomic) NSPoint iconOffset;
/* The width that is filled before a new row starts. */
@property (nonatomic) CGFloat width;
/* Cell centres instead of stored places (S-VIEW-013). */
@property (nonatomic) BOOL snapToGrid;
/* Every icon in reading order, stored places ignored (S-VIEW-015). */
@property (nonatomic) BOOL arranged;

/* The cells in a row, at least one: only these change the places when the
 * width changes. */
- (NSUInteger)columns;
/* The centre of cell index in reading order. */
- (NSPoint)placeOfCell:(NSUInteger)index;
/* The cell whose centre is nearest point. */
- (NSUInteger)cellNearestPoint:(NSPoint)point;

/* Places for count items in order; stored holds an NSValue (NSPoint) or
 * NSNull per item.  Items without a usable place fill the free cells in
 * reading order; of two items claiming one stored place only the first
 * keeps it, unless snapping put them in one cell on purpose. */
- (NSArray *)placesForStoredPlaces:(NSArray *)stored;
/* The same places as plain points, so a big folder's layout makes no object
 * per item: stored is NULL when no item has a place of its own, else one
 * point per item with a negative coordinate for none. */
- (void)getPlaces:(NSPoint *)places forStoredPoints:(const NSPoint *)stored count:(NSUInteger)count;
@end

/* Text for decoration (S-VIEW-121, S-VIEW-118, S-VIEW-008). */
NSString *GWSizeText(unsigned long long bytes);

/* A string GWCore names but leaves for its caller to show, such as the
 * captions of GWItemInfo's rows, in the user's language from GWCore's own
 * table; the key itself when the table has none (S-SHELL-400). */
NSString *GWCoreLocalizedString(NSString *key);
NSString *GWItemCountText(NSUInteger count);

/* The count of search results: digits also for none ("0 items"), as the
 * search bar and the status line of a search say it (S-SRCH-400). */
NSString *GWResultCountText(NSUInteger count);

/* Whether an item may take name (S-CORE-080): not empty, "." or "..", at
 * most 255 bytes in UTF-8, without a slash, a colon or a control character. */
BOOL GWNameIsUsable(NSString *name);
NSString *GWDateText(NSDate *date, BOOL relative);
/* (S-VIEW-119) The date for a cell width wide: the whole text if measure says it fits, else the
 * day without its time, else the numeric short date (also when that does not fit either). */
NSString *GWDateTextFitting(NSDate *date, BOOL relative, CGFloat width,
                            CGFloat (^measure)(NSString *text));
