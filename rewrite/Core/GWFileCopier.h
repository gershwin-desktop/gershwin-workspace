/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The engine's file system primitives (S-OPS-301 to S-OPS-305, S-OPS-111,
 * S-OPS-302).  Plain functions with plain inputs, so the rules are unit
 * tested without an operation around them.  Errors are NSPOSIXErrorDomain
 * errors carrying the path, whichever primitive reported them. */

#import <Foundation/Foundation.h>

/* Asked between write windows: YES ends the copy. */
typedef BOOL (^GWStopCheck)(void);
/* Bytes written since the last call. */
typedef void (^GWBytesProgress)(unsigned long long bytes);

NSError *GWPOSIXError(int code, NSString *path);

/* Seconds on a clock that setting the date does not move, for measuring
 * how long something took (Q-A-0093). */
double GWMonotonicNow(void);

/* How long a file must have been left alone before its pages count as
 * written back (the kernel writes dirty pages out within about 30 seconds). */
extern const double GWSourceCleanAfterSeconds;

/* Whether the source's pages may be dropped from the cache after a copy
 * (S-OPS-305).  Dropping dirty pages starts their writeback and blocks until
 * it is submitted, which held a paste of just-written files back by 20 ms or
 * more per 64 MB, so a source modified lately (mtime, now: seconds since the
 * epoch) stays cached. */
BOOL GWSourceCacheMayBeDropped(double modified, double now);

/* Copies the data of the regular file source to a new file destination,
 * made exclusively and private to the user, then gives it the source's
 * owner (where allowed), permissions, modification date and extended
 * attributes.  A FIFO or device source is refused.  A failed or stopped
 * copy removes the partly written destination.  attributesFailed is set
 * when the data arrived but the extended attributes did not. */
BOOL GWCopyFileData(NSString *source, NSString *destination, GWStopCheck stop,
                    GWBytesProgress progress, BOOL *attributesFailed, NSError **error);

/* The same, writing through to the device in windows when writeThrough
 * is given (S-OPS-307): progress never runs more than a window ahead of
 * what is on the device, and a late write failure reported on closing
 * fails the copy. */
@class GWWriteThrough;
BOOL GWCopyFileDataThrough(NSString *source, NSString *destination, GWStopCheck stop,
                           GWBytesProgress progress, GWWriteThrough *writeThrough,
                           BOOL *attributesFailed, NSError **error);

/* What a copy learned of its two files on the way, so the caller need not
 * ask their paths again. */
typedef struct {
  BOOL identityKnown; /* device and inode are those of the copy */
  unsigned long long device;
  unsigned long long inode;
  BOOL attributesKnown; /* sourceHasAttributes was asked of the source */
  BOOL sourceHasAttributes;
} GWCopyFacts;

/* The same, and fills facts (which may be NULL) when the copy succeeds. */
BOOL GWCopyFileDataNoting(NSString *source, NSString *destination, GWStopCheck stop,
                          GWBytesProgress progress, GWWriteThrough *writeThrough,
                          BOOL *attributesFailed, GWCopyFacts *facts, NSError **error);

/* Copies every user extended attribute of one open file to another (none
 * on systems without extended attributes). */
BOOL GWCopyExtendedAttributes(int fromFD, int toFD);

/* Gives a copied folder, link, FIFO or device its source's metadata: the
 * owner where allowed, permissions and dates, set on the item itself and
 * never through a link (S-OPS-315, S-OPS-316). */
BOOL GWCopyFolderMetadata(NSString *source, NSString *destination);

/* Removes path and everything below it without following links.  Each
 * failure is passed to onError, which says whether to go on.  YES when
 * path is gone. */
BOOL GWRemoveTree(NSString *path, BOOL (^onError)(NSError *error));

/* GWRemoveTree for an item being replaced: an item inside that its flags
 * (immutable, append-only) keep from going is unlocked first, where the
 * user may (S-OPS-319). */
BOOL GWRemoveReplacedTree(NSString *path);

/* Clears the flags that keep an item from being renamed or removed, where
 * the user may.  Returns the flags it had for GWRelockItem, 0 when nothing
 * was cleared. */
unsigned long GWUnlockItem(NSString *path);
void GWRelockItem(NSString *path, unsigned long flags);

/* YES where the volume is read by systems that see "._" sidecars only
 * (FAT, exFAT, NTFS, SMB): the metadata of a copy goes there (S-OPS-302). */
BOOL GWFolderKeepsMetadataInSidecars(NSString *folder);

/* Puts every user attribute of source, and what source's own sidecar
 * holds, into destination's sidecar, laid out as the Finder lays it out
 * on such a volume, and removes the attributes from destination.  For a
 * destination that refuses attributes or keeps metadata in sidecars
 * (S-OPS-302).  YES when nothing was to carry. */
BOOL GWMoveMetadataToSidecar(NSString *source, NSString *destination);

@class GSAppleDouble;
/* What GWMoveMetadataToSidecar carries for path: its own sidecar with every
 * user attribute over it, the names of those attributes in names.  NO when
 * an attribute could not be read; companion is nil when there is nothing. */
BOOL GWItemAppleDouble(NSString *path, GSAppleDouble **companion, NSArray **names);

/* The sidecar of an item: "._name" beside it. */
NSString *GWSidecarPath(NSString *path);

/* Device of path's file system without following a link at path. */
BOOL GWDeviceOfPath(NSString *path, unsigned long long *device);
