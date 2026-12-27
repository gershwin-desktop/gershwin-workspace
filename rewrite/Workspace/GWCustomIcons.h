/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Custom icons in the application (S-INSP-209, S-INSP-303): the pictures
 * of GWCustomIcon's icon families for the views, and the writer the Info
 * window's icon well uses.  Every change posts the custom-icon notice, on
 * which the cache forgets the item and every window draws again. */

#import <AppKit/AppKit.h>
#import <GNUstepGUI/GSTheme.h>
#import <GWCore/GWCore.h>

/* Draws every window's contents again. */
static inline void GWRedrawAllWindows(void)
{
  for (NSWindow *window in [NSApp windows]) {
    [[window contentView] setNeedsDisplay:YES];
  }
}

/* A cache of pictures held for at most limit entries, the ones used longest ago dropped first (the
 * pictures are large, and a long session visits many folders, so an unbounded cache only grows),
 * emptied when a theme is activated because its pictures come from the old theme.  The windows are
 * drawn again to show the new ones (Q-A-0285, Q-A-0287, S-PLAT-653). */
static inline GWBoundedCache *GWThemedIconCache(NSUInteger limit)
{
  GWBoundedCache *cache = [[GWBoundedCache alloc] initWithCountLimit:limit totalCostLimit:0];
  [[NSNotificationCenter defaultCenter] addObserverForName:GSThemeDidActivateNotification
                                                    object:nil
                                                     queue:nil
                                                usingBlock:^(NSNotification *note) {
                                                  [cache removeAllObjects];
                                                  GWRedrawAllWindows();
                                                }];
  return cache;
}

/* The pasteboard type of an icon family. */
extern NSString *const GWIconFamilyPboardType;

/* The item's custom icon at size, nil when it has none or it cannot be
 * read. */
NSImage *GWCustomIconForItem(GWItem *item, CGFloat size);

/* Whether the well may change the item's icon: not a disk, Finder
 * information writable, the item writable, no alias file. */
BOOL GWCanChangeCustomIcon(NSString *path);

/* Gives path the icon on the pasteboard: an icon family, a picture, or
 * one file whose icon is taken.  NO when the pasteboard holds none of
 * them or the write failed (the reason in error, nil for no picture). */
BOOL GWPasteCustomIcon(NSString *path, NSPasteboard *board, NSString **error);
/* Puts path's custom icon on the pasteboard as an icon family and a
 * picture; NO when it has none. */
BOOL GWCopyCustomIcon(NSString *path, NSPasteboard *board);
/* Restores the item's own icon. */
BOOL GWRemoveCustomIcon(NSString *path, NSString **error);
