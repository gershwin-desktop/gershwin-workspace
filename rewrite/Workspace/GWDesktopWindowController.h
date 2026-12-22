/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The desktop (Desktop.md section 1): one window over the whole screen
 * behind everything else, showing the root disk, the mounted volumes and
 * the Desktop folder as icons over the background.  Its icons are the
 * icon layout's, driven by the same item collection controller as a
 * folder window, so selection, renaming, Cut and drops behave alike. */

#import "GWDesktopLayout.h"
#import "GWItemCollectionController.h"
#import <AppKit/AppKit.h>

/* Posted by the Dock when the part of the screen it takes changes; the
 * info holds GWDockEdgeKey (NSNumber of a GWScreenEdge) and
 * GWDockThicknessKey (points, 0 when the Dock is hidden). */
extern NSString *const GWDockReservationDidChangeNotification;
extern NSString *const GWDockEdgeKey;
extern NSString *const GWDockThicknessKey;

@protocol GWDesktopOwner <NSObject>
/* Opens a folder as a double click on it in a window would. */
- (void)desktopOpenFolder:(NSString *)path;
/* The desktop took the focus: its commands go to it (S-DESK-033). */
- (void)desktopDidBecomeActive;
/* Find on the desktop searches its folder, in a window of that folder. */
- (void)desktopFindInFolder:(NSString *)path;
@end

@interface GWDesktopWindowController : NSWindowController <NSWindowDelegate>
- (instancetype)init;

@property (nonatomic, weak) id<GWDesktopOwner> desktopOwner;
@property (nonatomic, readonly, strong) GWItemCollectionController *collection;
/* When something last changed on screen; the idle check waits for quiet. */
@property (nonatomic, readonly, strong) NSDate *lastActivity;

/* Shows the window first thing at start-up (S-DESK-008). */
- (void)showDesktop;

/* For the test protocol, as a viewer window answers them. */
- (id<GWLayoutView>)layout;
/* The disks first, then the files (WTP -itemsInWindow:). */
- (NSArray *)protocolItems;
- (NSRect)screenRectOfPart:(GWItemPart)part forItem:(GWItem *)item;
- (BOOL)itemIsVisible:(GWItem *)item;
- (NSArray *)selectedPaths;
- (BOOL)hasSelectedPaths;
/* Selects exactly the named items; answers the first name not found. */
- (NSString *)selectItemsNamed:(NSArray *)names;
/* Reads the folder again and selects the names a finished operation made. */
- (void)selectResultNames:(NSArray *)names;
- (NSPoint)documentPointForScreenPoint:(NSPoint)point;

/* A press at point (screen) put away a Dock stack and went no further; on
 * the empty desktop it clears the selection as a press there does
 * (S-DESK-005).  window, one of ours, takes the pointer only in area
 * (screen). */
- (void)stackPutAwayByPressAt:(NSPoint)point window:(NSWindow *)window takesPointerIn:(NSRect)area;

/* The view that takes drops on the desktop, for a drag the Dock's window
 * hands on from beside its bar (S-DOCK-005). */
- (NSView *)dropView;

/* Ejects the volumes mounted at paths, as File > Eject does. */
- (void)ejectPaths:(NSArray *)paths;

- (BOOL)validateMenuItem:(NSMenuItem *)item;
@end
