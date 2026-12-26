/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The stack of a folder tile (Desktop.md 2.7): the folder's items shown
 * beside the Dock as a fan, a grid or a menu, opened by a click and put
 * away by the next press elsewhere. */

#import <AppKit/AppKit.h>
#import <GWPlatform/GWPlatform.h>

/* Stored codes in `folderstacks`; they are user data and never change
 * (S-DOCK-045). */
typedef NS_ENUM(NSInteger, GWDockStackView) {
  GWDockStackAutomatic = 0,
  GWDockStackFan = 1,
  GWDockStackGrid = 2,
  GWDockStackList = 3
};

typedef NS_ENUM(NSInteger, GWDockStackSort) {
  GWDockStackByName = 0,
  GWDockStackByDateAdded = 1,
  GWDockStackByDateModified = 2,
  GWDockStackByKind = 3
};

/* S-DOCK-045: the view a stack of count items really takes.  A fan needs
 * a Dock at the bottom; Automatic is a fan for up to 12 items there and a
 * grid otherwise. */
GWDockStackView GWDockStackResolvedView(GWDockStackView view, NSUInteger count, GWScreenEdge edge);

/* The most items a view shows: 15 in a fan, 60 in a menu (S-DOCK-045,
 * S-DOCK-046); a grid scrolls and shows all. */
NSUInteger GWDockStackLimit(GWDockStackView view);

/* The shown items of folder (GWItem) in the stack's order, by the same
 * rules as a folder window (S-DOCK-046). */
NSArray *GWDockStackItems(NSString *folder, GWDockStackSort sort);

/* Items (GWItem) put in the stack's order. */
NSArray *GWDockStackSortedItems(NSArray *items, GWDockStackSort sort);

/* S-DOCK-045: how a folder tile looks, stored as `display` in
 * `folderstacks`: the folder's own icon, or a pile of its first items. */
typedef NS_ENUM(NSInteger, GWDockStackDisplay) { GWDockStackAsFolder = 0, GWDockStackAsStack = 1 };

/* The most items the pile shows. */
extern const NSUInteger GWDockStackPileCount;

/* The picture of a tile shown as a stack: the icons (the first item's
 * first) piled on each other, the first on top, each a little turned;
 * nil for no icons. */
NSImage *GWDockStackPicture(NSArray *icons);

/* Opens menu with its top left corner at point in view and runs it until
 * it is done.  The toolkit places a context menu where its event was, so
 * the event is made for the point. */
void GWDockPopUpMenu(NSMenu *menu, NSPoint point, NSView *view);

/* The size menu will have on the screen. */
NSSize GWDockMenuSize(NSMenu *menu);

@class GWDockStack;

@protocol GWDockStackOwner <NSObject>
/* An item was chosen: it opens as a double click would open it.  Whether
 * the open was committed (S-VIEW-339). */
- (BOOL)stack:(GWDockStack *)stack openPath:(NSString *)path;
/* The stack went away, by whatever cause. */
- (void)stackDidClose:(GWDockStack *)stack;
/* The stack was put away by a press outside it, at point on the screen,
 * which went no further (S-DOCK-047); told after stackDidClose:, so the
 * owner may judge what lies under the press (S-DESK-005). */
- (void)stack:(GWDockStack *)stack putAwayByPressAt:(NSPoint)point;
@end

@interface GWDockStack : NSObject
/* tileRect is the tile's frame on the screen. */
- (instancetype)initWithFolder:(NSString *)folder
                          view:(GWDockStackView)view
                          sort:(GWDockStackSort)sort
                          edge:(GWScreenEdge)edge
                      tileRect:(NSRect)tileRect
                         owner:(id<GWDockStackOwner>)owner;
@property (nonatomic, readonly, copy) NSString *folder;
/* The view resolved for the folder's items. */
@property (nonatomic, readonly) GWDockStackView shownView;
/* Shows the stack.  A list is a menu that runs until it is done, in
 * view, the Dock's own view; it closes itself afterwards. */
- (void)showFromView:(NSView *)view;
/* Puts the stack away (S-DOCK-047); safe to call more than once. */
- (void)close;
@end
