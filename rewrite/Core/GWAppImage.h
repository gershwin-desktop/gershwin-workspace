/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The icon an AppImage carries (S-LOOK-411), read from the file without
 * running it and without mounting anything.  A type 2 AppImage is an ELF
 * program followed by a squashfs image; this reads that image in process:
 * the superblock, the inodes and directories on the way to `.DirIcon`
 * (following symbolic links inside the image only), and the icon's data.
 * The .desktop file's Icon= name is tried when `.DirIcon` is no usable
 * picture.  Every read is bounded, so a damaged or hostile file costs at
 * most a few megabytes of work and is then recorded as damaged.
 *
 * Squashfs blocks compressed with gzip are always read; xz and zstd are
 * read when the build found their libraries (GWAppImageReadsCompression).
 * An image compressed any other way gives the generic icon.  A type 1
 * AppImage (an ISO 9660 image) is recognised, its icon is not read.
 *
 * Does file I/O: never on the main thread. */

#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, GWAppImageIconResult) {
  GWAppImageIconRead = 0, /* the PNG is returned */
  GWAppImageIconMissing,  /* an AppImage whose icon is absent or no usable PNG */
  GWAppImageIconNotAppImage,
  GWAppImageIconDamaged,    /* the image breaks the format or a limit */
  GWAppImageIconUnsupported /* compressed in a way this build cannot read */
};

/* Squashfs compression ids (1 gzip, 2 lzma, 3 lzo, 4 xz, 5 lz4, 6 zstd)
 * this build reads. */
BOOL GWAppImageReadsCompression(NSUInteger compression);

/* The PNG icon of the AppImage at path, or nil with the reason in result. */
NSData *GWAppImageIconOfFile(NSString *path, GWAppImageIconResult *result);

/* The largest icon file read, and the largest side in pixels accepted: the
 * picture is drawn on the main thread. */
extern const NSUInteger GWAppImageMaxIconBytes;
extern const NSUInteger GWAppImageMaxIconSide;
