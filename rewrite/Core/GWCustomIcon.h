/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Custom icons in the form Finder keeps them (S-INSP-207, S-INSP-209): an
 * icon family resource ('icns', id -16455) in the resource fork and the
 * has-custom-icon bit in the Finder flags; for a folder the fork belongs
 * to an invisible file named "Icon" and a carriage return inside it.
 * Forks and Finder information go where GWAlias stores them: extended
 * attributes, else the "._" sidecar.  Pictures stay out of Core: the icon
 * family carries PNG images, which the application encodes and decodes. */

#import <Foundation/Foundation.h>

/* The Finder flag of an item with a custom icon. */
enum { GWFinderFlagHasCustomIcon = 0x0400 };

/* The resource id of a custom icon. */
enum { GWCustomIconResourceID = -16455 };

/* Posted on the main thread after a custom icon changed; the object is
 * the item's path (S-INSP-303). */
extern NSString *const GWCustomIconDidChangeNotification;

/* An icon family of PNG images: side (NSNumber, 128 or 256 and so on)
 * to PNG data.  Sides without a PNG element type are left out. */
NSData *GWIconFamilyWithPNGs(NSDictionary *pngBySide);
/* The largest PNG image of an icon family; nil when it holds none (older
 * families keep only uncompressed elements, which are not read). */
NSData *GWLargestPNGInIconFamily(NSData *family);

@interface GWCustomIcon : NSObject
/* The file that holds the fork: the item, or a folder's "Icon\r". */
+ (NSString *)iconFileOfPath:(NSString *)path;
/* The custom icon family of an item, nil when it has none. */
+ (NSData *)iconFamilyAtPath:(NSString *)path;
/* Gives the item the icon family, or takes its custom icon away for nil.
 * NO with a reason for an alias file, whose fork is its record. */
+ (BOOL)setIconFamily:(NSData *)family atPath:(NSString *)path error:(NSString **)error;
@end
