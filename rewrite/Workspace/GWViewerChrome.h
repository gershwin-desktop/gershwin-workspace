/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The parts of a viewer window around its items (Views.md 4.2): toolbar,
 * path bar, status bar, sidebar, preview pane and the Item Flow carousel.
 * They draw and forward; the window controller decides. */

#import <AppKit/AppKit.h>
#import <GWCore/GWCore.h>

/* Validates the actions of the toolbar as the menus are validated
 * (S-VIEW-310). */
@protocol GWToolbarValidator <NSObject>
- (BOOL)validateToolbarAction:(SEL)action;
- (void)searchFieldChanged:(NSString *)text;
@end

@interface GWToolbarView : NSView
@property (nonatomic, weak) id<GWToolbarValidator> validator;
/* Revalidates every item; called after any change of the window. */
- (void)validateItems;
/* Shows which view the window shows (one of the viewAs... actions). */
- (void)selectViewAction:(SEL)action;
/* The items left to right: label, enabled, frame in this view. */
- (NSArray *)itemDescriptions;
- (NSTextField *)searchField;
@end

@protocol GWPathTarget <NSObject>
- (void)showFolderFromChrome:(NSString *)path;
/* (T-036) A search the sidebar lists under "Search For" (S-SRCH-001). */
- (void)showSearchFromChrome:(GWSearchSpec *)spec title:(NSString *)title;
@end

/* Path components at their natural width (S-VIEW-314). */
@interface GWPathBar : NSView
@property (nonatomic, weak) id<GWPathTarget> target;
@property (nonatomic, copy) NSString *path;
@end

/* Places, then disks (S-VIEW-312), then searches (S-SRCH-505). */
@interface GWSidebar : NSView
@property (nonatomic, weak) id<GWPathTarget> target;
@property (nonatomic, copy) NSString *highlightedPath;
@end

/* "N items" or "N of M selected", then ", X available" (S-VIEW-315). */
@interface GWStatusBar : NSView
@property (nonatomic, copy) NSString *text;
+ (NSString *)textForCount:(NSUInteger)count
                  selected:(NSUInteger)selected
                    folder:(NSString *)folder;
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
