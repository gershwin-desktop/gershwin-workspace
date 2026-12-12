/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

/* What the View Options panel shows and edits: the options Finder keeps per
 * folder in .DS_Store (icvp, lsvp, vstl), as one value that moves onto an
 * icon or list view, back from them, and into a folder's records.  No user
 * interface in here, so it can be tested without one. */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "DSStore.h"
#import "FSNIconsView.h"

@class DSStoreInfo;
@class FSNIconsView;
@class FSNListViewDataSource;
@class FSNColumnViewOptions;

/* Which kind of view the panel edits. */
typedef NS_ENUM (NSInteger, GWViewOptionsKind) {
  GWViewOptionsIconView = 0,
  GWViewOptionsListView,
  GWViewOptionsColumnView
};

@interface GWViewOptionsModel : NSObject
{
  int iconSize;
  CGFloat gridSpacing;
  int textSize;
  BOOL labelOnRight;
  BOOL showsItemInfo;
  BOOL showsIconPreview;
  NSString *arrangeBy;
  DSStoreBackgroundType backgroundType;
  NSColor *backgroundColor;
  NSString *backgroundImagePath;
  NSData *backgroundImageAlias;

  int listTextSize;
  BOOL listLargeIcons;
  NSSet *visibleColumns;
  BOOL usesRelativeDates;
  BOOL calculatesAllSizes;

  int columnTextSize;
  BOOL columnShowsIcons;
  BOOL columnShowsIconPreview;
  BOOL columnShowsPreviewColumn;
  FSNIconsArrangement columnArrangement;

  BOOL alwaysOpen;
  DSStoreViewStyle alwaysOpenStyle;
}

/* Icon size 16 to 512 points; a value outside is brought to the nearest. */
- (int)iconSize;
- (void)setIconSize:(int)size;
/* Space between icons, 54 to 100 as Finder's slider [G: Finder 10.6 range]. */
- (CGFloat)gridSpacing;
- (void)setGridSpacing:(CGFloat)spacing;
/* Name text size, 10 to 16. */
- (int)textSize;
- (void)setTextSize:(int)size;
- (BOOL)labelOnRight;
- (void)setLabelOnRight:(BOOL)flag;
- (BOOL)showsItemInfo;
- (void)setShowsItemInfo:(BOOL)flag;
- (BOOL)showsIconPreview;
- (void)setShowsIconPreview:(BOOL)flag;
/* One of +arrangeByValues. */
- (NSString *)arrangeBy;
- (void)setArrangeBy:(NSString *)value;
- (DSStoreBackgroundType)backgroundType;
- (void)setBackgroundType:(DSStoreBackgroundType)type;
- (NSColor *)backgroundColor;
- (void)setBackgroundColor:(NSColor *)color;
- (NSString *)backgroundImagePath;
/* Choosing another image drops the alias record kept for the old one. */
- (void)setBackgroundImagePath:(NSString *)path;
/* The alias record a folder came with.  A picture that is not on this
 * system has a path of nil but keeps its alias, so saving the folder does
 * not lose the picture a Mac set. */
- (NSData *)backgroundImageAlias;
- (void)setBackgroundImageAlias:(NSData *)alias;

/* List text size, 10 to 16. */
- (int)listTextSize;
- (void)setListTextSize:(int)size;
/* Large icons are 32 points, small ones 16 [O:E5]. */
- (BOOL)listLargeIcons;
- (void)setListLargeIcons:(BOOL)flag;
/* Finder ids of the shown columns apart from the name, which is always
 * shown. */
- (NSSet *)visibleColumns;
- (void)setVisibleColumns:(NSSet *)ids;
- (BOOL)usesRelativeDates;
- (void)setUsesRelativeDates:(BOOL)flag;
- (BOOL)calculatesAllSizes;
- (void)setCalculatesAllSizes:(BOOL)flag;

/* Column view options: the same for all folders, as Finder keeps them
 * [O:E30], so they are not part of a folder's records. */
- (int)columnTextSize;
- (void)setColumnTextSize:(int)size;
- (BOOL)columnShowsIcons;
- (void)setColumnShowsIcons:(BOOL)flag;
/* Has no effect while icons are off. */
- (BOOL)columnShowsIconPreview;
- (void)setColumnShowsIconPreview:(BOOL)flag;
- (BOOL)columnShowsPreviewColumn;
- (void)setColumnShowsPreviewColumn:(BOOL)flag;
- (FSNIconsArrangement)columnArrangement;
- (void)setColumnArrangement:(FSNIconsArrangement)value;

/* "Always open in <view>": the folder keeps its view style (vstl), which
 * Finder stores only for this [O:E5]. */
- (BOOL)alwaysOpen;
- (void)setAlwaysOpen:(BOOL)flag;
- (DSStoreViewStyle)alwaysOpenStyle;
- (void)setAlwaysOpenStyle:(DSStoreViewStyle)style;

/* The arrangements in the order the pop-up lists them: none, grid, name,
 * kind, dateModified, dateCreated, size, label. */
+ (NSArray *)arrangeByValues;
/* The list columns that can be ticked, in Finder's order. */
+ (NSArray *)optionalListColumnIds;

/* Every option the record has; the others keep their value. */
- (void)takeFromInfo:(DSStoreInfo *)info;
- (void)takeFromIconsView:(FSNIconsView *)view;
- (void)takeFromListDataSource:(FSNListViewDataSource *)dataSource;
- (void)takeFromColumnViewOptions:(FSNColumnViewOptions *)options;

- (void)applyToIconsView:(FSNIconsView *)view;
- (void)applyToListDataSource:(FSNListViewDataSource *)dataSource;
/* Changes the shared options, which every column view follows at once and
 * keeps in the defaults. */
- (void)applyToColumnViewOptions:(FSNColumnViewOptions *)options;

/* The options of the kind of view shown into the record: the icon view
 * options or the list view options, never the ones of a view the user has
 * not set up.  The view style is stored only with "Always open in", and
 * dropped without. */
- (void)putIntoInfo:(DSStoreInfo *)info forListView:(BOOL)list;

/* A column view has no options of its own in a folder: only the view
 * style, with "Always open in". */
- (void)putIntoInfo:(DSStoreInfo *)info forViewKind:(GWViewOptionsKind)kind;

/* Both kinds. */
- (void)putIntoInfo:(DSStoreInfo *)info;

/* Where the panel comes back: the upper left corner of its frame in screen
 * pixels and its width in points, as one string for the defaults.  The
 * upper corner, because the panel is as tall as the options of the view it
 * edits and grows or shrinks at its bottom edge.
 * The window system's own frame autosave stores the frame, which loses the
 * theme's border (8 pixels of width, 4 of position) each time the panel is
 * reopened, so what is kept here is what stays the same across a restart. */
+ (NSString *)placementStringWithCorner:(NSPoint)corner width:(CGFloat)width;
/* NO for a string that is not one; the width is brought into the limits the
 * panel can have, 520 to 800. */
+ (BOOL)getPlacement:(NSString *)string corner:(NSPoint *)corner width:(CGFloat *)width;
+ (CGFloat)minimumPanelWidth;
+ (CGFloat)maximumPanelWidth;

@end
