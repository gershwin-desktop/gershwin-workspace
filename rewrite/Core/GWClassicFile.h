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

/* Whether path is an encoded file or archive of the classic systems that
 * unar expands: StuffIt, Compact Pro, BinHex, MacBinary, or a
 * self-extracting archive that keeps its archive in the data fork.  Told by
 * name, then by content for ".bin" and ".sea", then by type. */
BOOL GWIsClassicArchive(NSString *path);

/* Whether it encodes just one item (BinHex, MacBinary), so that the item is
 * put beside it rather than in a folder. */
BOOL GWIsClassicEncoding(NSString *path);

/* What the listing "lsar -j" prints tells about each member: its path in the
 * archive to its 32 bytes of Finder information (empty when it has no
 * type).  nil when it cannot be read; *encrypted and *unsafe say why the
 * archive must not be expanded. */
NSDictionary *GWClassicArchiveMembers(NSData *listing, BOOL *encrypted, NSString **unsafe);

/* A resource fork on its own: the AppleDouble file or the plain fork dump
 * that a ".rsrc" file is.  NO when data is neither.  *fork is the fork,
 * *info the Finder information an AppleDouble file holds, else nil. */
BOOL GWClassicForkFile(NSData *data, NSData **fork, NSData **info);

/* Each resource type of a fork (a four letter string) and how many
 * resources it has; nil when the fork is damaged. */
NSDictionary *GWClassicResourceTypes(NSData *fork);

/* The data file that "name.rsrc" holds the resource fork of: "name" beside
 * it; nil when there is none. */
NSString *GWClassicForkOwner(NSString *path);

/* Whether the fork holds an application: code for a 68k processor, or a
 * fragment list naming the PowerPC. */
BOOL GWClassicForkIsApplication(NSData *fork, NSData *info);

/* Whether the application at path cannot run on a 68k processor. */
BOOL GWClassicNeedsPowerPC(NSString *path);

/* The backend Blue must be started with to run a program, nil when the one
 * that is chosen (nil for Blue's default) will do.  available are the names
 * of the backends it has. */
NSString *GWClassicBackendOverride(BOOL needsPowerPC, NSString *chosen, NSArray *available);

/* The 32x32 RGBA picture a classic file carries for itself: its custom icon,
 * or for an application the icon its bundle gives the application itself.
 * nil when it has none. */
NSData *GWClassicIconPixels(NSString *path);
