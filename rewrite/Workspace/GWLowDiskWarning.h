/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The warning about a nearly full startup disk (S-DESK-049). */

#import <Foundation/Foundation.h>

/* The warning's text for a disk of size bytes with free bytes left, or nil
 * when at least 3 percent is free. */
NSString *GWLowDiskText(unsigned long long size, unsigned long long free);

/* Whether free space on a startup disk of this type is worth a warning: not
 * on read-only media, nor on an overlay, whose lower layers are read-only
 * (live and install media, Q-B-0121). */
BOOL GWStartupDiskIsWatched(NSString *type, BOOL readOnly);

/* The text for the startup disk as it is now; nil also when it is not
 * watched. */
NSString *GWStartupDiskLowText(void);
