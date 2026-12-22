/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The parts of a viewer window around its items (Views.md 4.2): toolbar,
 * status bar, preview pane and the Item Flow carousel; the sidebar and
 * the path bar are in GWSidebar.h.  They draw and forward; the window
 * controller decides. */

#import "GWSidebar.h"
#import <AppKit/AppKit.h>
#import <GWCore/GWCore.h>

/* Validates the actions of the toolbar as the menus are validated
 * (S-VIEW-310). */
@protocol GWToolbarValidator <NSObject>
- (BOOL)validateToolbarAction:(SEL)action;
- (void)searchFieldChanged:(NSString *)text;
/* Escape in the search field or its cancel button: the field empties,
 * which leaves a plain text search (S-SRCH-002). */
- (void)searchFieldCancelled;
@end

/* The toolbar of a browsing window: one identifier for all of them, so a
 * change made through the customization palette reaches every window and
 * is stored once (S-VIEW-309). */
/* The stored identifiers: the toolbar's, the default set and the items of
 * the palette (S-VIEW-309). */
extern NSString *const GWToolbarIdentifier;
NSArray *GWToolbarDefaultIdentifiers(void);
NSArray *GWToolbarAllowedIdentifiers(void);
/* The picture buttons: identifier -> label, picture name, width, action. */
NSDictionary *GWToolbarButtonSpecs(void);
/* Whether the button of that action name opens its menu when the mouse goes
 * down, not when it is released: Action and Path (S-VIEW-311). */
BOOL GWToolbarActionOpensOnPress(NSString *action);
/* The search field's width in the palette and in a wide window. */
extern const CGFloat GWToolbarSearchMinWidth;
extern const CGFloat GWToolbarSearchMaxWidth;
/* What the window says where the palette says "Back/Forward". */
extern NSString *const GWToolbarBackForwardLabel;

@interface GWToolbar : NSObject <NSToolbarDelegate>
@property (nonatomic, weak) id<GWToolbarValidator> validator;
/* To hand to the window; the toolkit places it above the content. */
- (NSToolbar *)toolbar;
/* Hiding keeps the configuration. */
- (void)setShown:(BOOL)shown;
/* Revalidates every item; called after any change of the window. */
- (void)validateItems;
/* Shows which view the window shows (one of the viewAs... actions). */
- (void)selectViewAction:(SEL)action;
/* The controls left to right: label, enabled, frame in the window. */
- (NSArray *)itemDescriptions;
/* Nil when the user took the item out. */
- (NSTextField *)searchField;
/* The palette of View > Customize Toolbar... */
- (BOOL)isCustomizing;
- (void)customize;
/* Closes the palette; the window whose toolbar it customizes is going. */
- (void)endCustomizing;
@end

/* The sidebar takes the whole height of the content at the left (sidebarWidth
 * 0 without one); the search bar (barHeight 0 without one) sits beside it,
 * above what is left, which is answered (S-SRCH-400). */
NSRect GWSplitSidebarAndSearchBar(NSRect area, CGFloat sidebarWidth, CGFloat barHeight,
                                  NSRect *sidebar, NSRect *bar);

/* "N items" or "N of M selected", then ", X available" (S-VIEW-315). */
@interface GWStatusBar : NSView
@property (nonatomic, copy) NSString *text;
+ (NSString *)textForCount:(NSUInteger)count
                  selected:(NSUInteger)selected
                    folder:(NSString *)folder;
/* Shows that line.  Only a folder not shown before is asked for its room
 * on the calling thread; later calls show what is known and ask again off
 * the main thread, so a selection never waits for a slow disk. */
- (void)showCount:(NSUInteger)count selected:(NSUInteger)selected folder:(NSString *)folder;
/* Search results count in digits ("0 items") and say nothing of free space,
 * as the search bar does. */
+ (NSString *)textForResultCount:(NSUInteger)count selected:(NSUInteger)selected;
/* The count of search results, with no room left, at once; a read still
 * under way no longer shows. */
- (void)showResultCount:(NSUInteger)count selected:(NSUInteger)selected;
/* While a slow folder is still being read. */
- (void)showLoading;
@end

/* The bar over the Trash's items: its name and the Empty button, which the
 * window turns on while the Trash holds anything (S-VIEW-306). */
extern const CGFloat GWTrashHeaderHeight;
@interface GWTrashHeader : NSView
- (void)setEmptyEnabled:(BOOL)enabled;
@end

/* The selected item, large, with its facts; never fails on odd items
 * (S-VIEW-317). */
@interface GWPreviewPane : NSView
@property (nonatomic, strong) GWItem *item;
/* (T-035) The selection: one item is previewed, several are counted
 * (S-LOOK-200). */
- (void)setItems:(NSArray *)items;
@end

/* The carousel over the list of an Item Flow view (S-VIEW-344). */
@interface GWCarouselView : NSView
@property (nonatomic, copy) NSArray *items;
@property (nonatomic, strong) GWItem *frontItem;
@end
