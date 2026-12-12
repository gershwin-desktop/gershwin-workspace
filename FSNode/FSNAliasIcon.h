/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#ifndef _FSNALIASICON_H_
#define _FSNALIASICON_H_

#import <Foundation/Foundation.h>

#import <Foundation/NSGeometry.h>

@class NSImage;

/* The icon an alias file carries in its resource fork as 'icns' -16496, drawn
 * here from our own artwork: a generic document or folder with the alias
 * arrow.  It needs no display, so alias files can be written by tools. */
@interface FSNAliasIcon : NSObject

/* icns container with 128 and 256 pixel PNG images ('ic07', 'ic08'). */
+ (NSData *)icnsDataForDirectory:(BOOL)isDirectory;

/* A copy of image with the link badge on its lower left corner, as the
 * views show an alias file or a symbolic link: the icon of its original,
 * marked. */
+ (NSImage *)badgedImage:(NSImage *)image;

/* The badge alone, side pixels square, and where it goes on an icon drawn
 * in r, for drawing it over an icon (the Dock). */
+ (NSImage *)badgeOfSide:(CGFloat)side;
+ (NSRect)badgeRectInRect:(NSRect)r;

@end

#endif
