/* FSNMetadataProvider.h
 *
 * Protocol through which FSNode obtains Finder-style file metadata (label
 * colour, invisibility, custom icon, icon position) without depending on any
 * concrete metadata implementation.  The Workspace application registers a
 * concrete provider on FSNodeRep at startup; when no provider is set, FSNode
 * degrades gracefully (no labels/custom icons, nothing hidden by metadata).
 *
 * This keeps the generic file-representation framework decoupled from the
 * macOS-interop metadata stack (AppleDouble / xattr / .DS_Store).
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef FSN_METADATA_PROVIDER_H
#define FSN_METADATA_PROVIDER_H

#import <Foundation/Foundation.h>

@class NSImage;
@class NSColor;

@protocol FSNMetadataProvider <NSObject>

/* Finder label colour for the file, or nil when it has no label.  Returning
 * the colour (rather than the raw 0..7 number) keeps the label->colour
 * mapping out of FSNode. */
- (NSColor *)labelColorForPath:(NSString *)path;

/* YES if the file is marked invisible in its Finder metadata. */
- (BOOL)isInvisibleAtPath:(NSString *)path;

/* Custom icon image for the file, or nil if it has none. */
- (NSImage *)customIconForPath:(NSString *)path;

/* Stored icon position as DS_Store/fdLocation top-left CENTER coordinates,
 * or (-1, -1) when no position is stored. */
- (NSPoint)iconPositionForPath:(NSString *)path;

/* Drop cached metadata of the named entries of a folder, or of all of it
 * when names is nil (called by FSNode when a folder is read again or its
 * entries change, so the next read reflects the change).  Only that
 * folder's: re-reading every window's items costs a round trip per
 * attribute on a network volume. */
- (void)invalidateCachesInDirectory:(NSString *)directory names:(NSArray *)names;

@optional

/* Finder label number 0..7 (0 = none); the order the list view's Label column
 * sorts by. */
- (NSInteger)labelIndexForPath:(NSString *)path;

/* Finder label name ("Red", ...), or nil when the file has no label. */
- (NSString *)labelNameForPath:(NSString *)path;

/* Finder comment, or nil when there is none. */
- (NSString *)commentForPath:(NSString *)path;

/* YES if the file's Finder metadata asks to show its name without the
 * extension. */
- (BOOL)isExtensionHiddenForPath:(NSString *)path;

/* YES if the file's Finder metadata marks its name as not renameable. */
- (BOOL)isNameLockedForPath:(NSString *)path;

/* The file the custom icon of path is read from, nil when path has none,
 * without decoding the icon: the thumbnail store validates its copy of
 * the icon against this file. *watchCTime is set when the icon lives in
 * extended attributes, whose changes touch ctime but not mtime. */
- (NSString *)customIconSourceForPath:(NSString *)path
                           watchCTime:(BOOL *)watchCTime;

@end

#endif /* FSN_METADATA_PROVIDER_H */
