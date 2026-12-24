/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The extension interface of WorkspaceNext (Extensions.md, S-EXT-001 to
 * S-EXT-030).  An extension is a bundle with the suffix .gwext whose
 * principal class adopts GWWorkspaceExtension.  It adds items to the
 * context menu of a selection and badges to icons.  Items are named by
 * absolute paths, so an extension needs no framework of the application;
 * it reaches the application only through the host it is given.
 *
 * Every call comes on the main thread and must return at once: work that
 * reads more than a few file attributes, runs a tool or talks to a server
 * goes to a thread or a task of the extension's own. */

#ifndef GW_EXTENSION_H
#define GW_EXTENSION_H

#import <AppKit/AppKit.h>

/* What the application offers an extension. */
@protocol GWExtensionHost <NSObject>
/* Opens the folder in a window, as a double click on it would. */
- (void)extensionOpenFolder:(NSString *)path;
/* Copies the paths into folder with the application's own Copy, with its
 * progress, conflict and error handling. */
- (void)extensionCopyPaths:(NSArray *)paths toFolder:(NSString *)folder;
/* Shows an error to the user in the application's alert. */
- (void)extensionShowError:(NSString *)message title:(NSString *)title;
/* Opens the address in the program that handles it (the web browser for a
 * page).  NO when nothing could be started. */
- (BOOL)extensionOpenURL:(NSURL *)url;
/* Opens a terminal in the folder, as Open in Terminal does. */
- (void)extensionOpenTerminalAtFolder:(NSString *)path;
/* The extension's badges changed: the icons are drawn again. */
- (void)extensionBadgesDidChange;
@end

@protocol GWWorkspaceExtension <NSObject>
@optional
/* Called once, after -init, with the host to keep (weakly). */
- (void)extensionDidLoadWithHost:(id<GWExtensionHost>)host;

/* YES to be asked for menu items for these paths (S-EXT-020). */
- (BOOL)extensionCanHandlePaths:(NSArray *)paths;
/* Appends items to menu, which holds only this extension's items. */
- (void)extensionAppendToContextMenu:(NSMenu *)menu forPaths:(NSArray *)paths;

/* A small picture drawn over the icon of path, or nil (S-EXT-025). */
- (NSImage *)extensionBadgeImageForPath:(NSString *)path;
/* A count drawn on the icon of path, 0 for none (S-EXT-025). */
- (NSInteger)extensionBadgeCountForPath:(NSString *)path;
/* A mark drawn over the middle of the icon of path as part of the icon
 * itself, or nil (S-EXT-029).  side is the side in points of the square it
 * is drawn in, so it can be drawn crisply at that size. */
- (NSImage *)extensionEmblemForPath:(NSString *)path side:(CGFloat)side;
@end

#endif
