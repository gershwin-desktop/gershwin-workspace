/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Owns the windows: the desktop and the viewers.  Also the last stop of
 * the responder chain for the window commands, so a menu item reaches the
 * active viewer even while no viewer is key. */

#import "GWViewerWindowController.h"
#import <AppKit/AppKit.h>

@class GWDesktopWindowController;

@interface GWAppDelegate : NSObject <NSApplicationDelegate, GWViewerOwner>
@property (nonatomic, readonly) NSArray *viewers;
@property (nonatomic, readonly) GWDesktopWindowController *desktop;
/* The key viewer, else the one that was key last. */
@property (nonatomic, readonly) GWViewerWindowController *activeViewer;

/* Opens or raises the window of a folder. */
- (GWViewerWindowController *)openFolderAtPath:(NSString *)path;
@end
