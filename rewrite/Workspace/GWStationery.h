/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Stationery pads (S-VIEW-365, Q-B-0241, Q-B-0057).  A file whose Finder
 * information carries the stationery flag is a template: opening it opens
 * a copy, so the template itself is never changed.  Plain functions. */

#import <Foundation/Foundation.h>

/* Whether path is a file with the stationery flag (a folder never is). */
BOOL GWStationeryIsPad(NSString *path);

/* What opening path should open: path itself when it is not a pad, else a
 * new copy of it, named as a duplicate is ("Letter copy.txt", then "Letter
 * copy 2.txt") and put beside the pad, or in a folder of temporary files
 * when the pad's folder cannot be written to.  The copy keeps the pad's
 * data, type, creator, label and comment, and is no pad.  nil when the
 * copy cannot be made. */
NSString *GWStationeryOpenTarget(NSString *path);
