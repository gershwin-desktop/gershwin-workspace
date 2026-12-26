/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Files of the classic systems (Blue runs them).  Their type, creator and
 * resource fork come in several forms: extended attributes, the "._name"
 * AppleDouble file, and the helper files ".finf/name" and ".rsrc/name" that
 * Blue's file sharing writes beside an item. */

#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, GWClassicRole) {
  /* No usable classic type, or a file of this system. */
  GWClassicRoleNone = 0,
  /* A classic application (type APPL). */
  GWClassicRoleApplication,
  /* A document with a classic type. */
  GWClassicRoleDocument
};

/* The helper folders' names, ".finf" and ".rsrc". */
NSArray *GWClassicHelperNames(void);
BOOL GWIsClassicHelperName(NSString *name);
/* "folder/kind/name" for the item "folder/name". */
NSString *GWClassicHelperPath(NSString *path, NSString *kind);

/* Brings the helper files of source to destination, which must be free:
 * a helper found at the destination's name is stale and goes.  Empty helper
 * folders left by a move are removed.  NO with errno set when a helper could
 * not be brought. */
BOOL GWCarryClassicHelpers(NSString *source, NSString *destination, BOOL move);
/* Removes the helpers of an item that is gone. */
void GWRemoveClassicHelpers(NSString *path);

/* The 32 bytes of Finder information and the resource fork, wherever they
 * are kept; nil when there are none. */
NSData *GWClassicFinderInfo(NSString *path);
NSData *GWClassicResourceFork(NSString *path);

/* What the regular file at path (links followed) is to a classic system.
 * A program or script of this system is never classic. */
GWClassicRole GWClassicRoleOfFile(NSString *path);

/* Whether path is a .dsk, .iso, .toast or .img disk image of a classic
 * system that this system has no use for: HFS (plain, partitioned or in a
 * DiskCopy 4.2 file) or MFS.  A CD that also carries an ISO 9660 side
 * counts only as .dsk or .toast. */
BOOL GWIsClassicDiskImage(NSString *path);

/* The 32x32 RGBA picture a classic file carries for itself: its custom icon,
 * or for an application the icon its bundle gives the application itself.
 * nil when it has none. */
NSData *GWClassicIconPixels(NSString *path);
