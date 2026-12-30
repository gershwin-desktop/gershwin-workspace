/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Owns the windows: the desktop and the viewers, with the one open entry
 * point every way of opening a folder goes through (S-VIEW-305).  Also the
 * last stop of the responder chain for window commands, so a menu item
 * reaches the active viewer even while no viewer is key. */

#import "GWOperations.h"
#import "GWViewerWindowController.h"
#import <AppKit/AppKit.h>

@class GWDesktopWindowController, GWDockWindowController;

@interface GWAppDelegate : NSObject <NSApplicationDelegate, GWViewerOwner, GWOperationsHost>
@property (nonatomic, readonly) NSArray *viewers;
@property (nonatomic, readonly) GWDesktopWindowController *desktop;
@property (nonatomic, readonly) GWDockWindowController *dock;
/* YES until what the start left for its rest is done (S-VIEW-437). */
@property (nonatomic, readonly) BOOL warmPending;
/* Who performs window commands: the desktop while it has the focus, else
 * the active viewer (S-DESK-033). */
- (id)commandTarget;
/* The key viewer, else the one that was key last. */
@property (nonatomic, readonly) GWViewerWindowController *activeViewer;

/* Opens a folder as a double click would, or in a new browsing window. */
- (GWViewerWindowController *)openFolderAtPath:(NSString *)path newBrowser:(BOOL)newBrowser;
- (BOOL)validateMenuItem:(NSMenuItem *)item;
@end
