/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Custom icons in the application (S-INSP-209, S-INSP-303): the pictures
 * of GWCustomIcon's icon families for the views, and the writer the Info
 * window's icon well uses.  Every change posts the custom-icon notice, on
 * which the cache forgets the item and every window draws again. */

#import <AppKit/AppKit.h>
#import <GWCore/GWCore.h>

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
