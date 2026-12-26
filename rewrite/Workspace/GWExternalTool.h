/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Optional helper programs (poppler, ffmpeg, lp): never required,
 * never run through a shell. */

#import <Foundation/Foundation.h>

/* The executable called name on the search path, or nil. */
NSString *GWFindTool(NSString *name);

/* Runs tool with arguments for at most limit seconds; YES when it ended
 * with status 0.  Blocks, so call it off the main thread. */
BOOL GWRunTool(NSString *tool, NSArray *arguments, NSTimeInterval limit);

/* The same, answering what the tool printed on its standard output (empty
 * when it printed nothing or did not end in time), whatever its status:
 * a search that finds nothing ends with a status other than 0. */
NSString *GWToolOutput(NSString *tool, NSArray *arguments, NSTimeInterval limit);
