/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Loads the extension bundles once at start-up and fans the context menu
 * and badge requests out to them (Extensions.md).  The application knows
 * nothing about any one extension. */

#import "GWExtension.h"

/* Posted on the local center when an extension's badges changed; icon
 * views draw again. */
extern NSString *const GWExtensionBadgesDidChangeNotification;
/* How long an extension's answer for a path is drawn without asking again. */
extern const NSTimeInterval GWExtensionBadgeLifetime;

@interface GWExtensionsManager : NSObject <GWExtensionHost>

+ (GWExtensionsManager *)sharedManager;

/* Loads the bundles of GWExtensionSearchFolders(), or of the folders in
 * the GWExtensionFolders default when set; once per process. */
- (void)loadExtensions;

/* The names of the loaded extensions in load order. */
- (NSArray *)loadedNames;

/* Appends the extensions' items for a selection to menu (S-EXT-020). */
- (void)appendItemsToMenu:(NSMenu *)menu forPaths:(NSArray *)paths;

/* The first badge picture and the first count of the extensions in load
 * order (S-EXT-025). */
- (NSImage *)badgeImageForPath:(NSString *)path;
- (NSInteger)badgeCountForPath:(NSString *)path;
/* The first emblem of the extensions for a square of side points
 * (S-EXT-029). */
- (NSImage *)emblemForPath:(NSString *)path side:(CGFloat)side;

/* Draws the badges of path over an icon drawn in iconRect of a flipped
 * or unflipped view (S-EXT-026).  The extensions are asked once per path:
 * their answers are kept until an extension says its badges changed
 * (-extensionBadgesDidChange), and for GWExtensionBadgeLifetime seconds at
 * most (S-EXT-025). */
- (void)drawBadgesForPath:(NSString *)path inIconRect:(NSRect)iconRect flipped:(BOOL)flipped;

@end
