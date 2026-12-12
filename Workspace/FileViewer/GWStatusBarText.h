/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* The line under a folder's contents, in the browsing and the spatial
 * windows alike. */

#import <Foundation/Foundation.h>

/* "19 items, 12.3 GB available", or "3 of 19 selected, ..." while items are
 * selected.  @p available is the room left on the folder's disk as the
 * windows write sizes; nil leaves it out, for a disk that does not say. */
NSString *GWStatusBarText(NSUInteger items, NSUInteger selected, NSString *available);
