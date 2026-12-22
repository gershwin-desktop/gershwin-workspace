/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Expanding archives (S-OPS-702). */

#import <Foundation/Foundation.h>

/* Whether the file is offered for expanding, by its name alone. */
BOOL GWIsArchivePath(NSString *path);

/* The folder name an archive expands to: its name without the archive
 * extensions ("a.tar.gz" gives "a"). */
NSString *GWArchiveFolderName(NSString *path);

/* Expands the archive into a new folder next to it and returns that folder,
 * nil on failure, which leaves nothing behind.  A lone top folder of the
 * archive becomes the new folder itself.  Waits for the archiving tool. */
NSString *GWExpandArchive(NSString *path);
