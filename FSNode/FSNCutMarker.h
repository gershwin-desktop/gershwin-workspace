/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import <Foundation/Foundation.h>

/* Posted whenever the set of cut items changes, so views redraw their icons. */
extern NSString *FSNCutMarkerDidChangeNotification;

/* The items a Cut left waiting for a paste.  Icons draw dimmed while their
 * path is in here; a paste, a Copy or the next Cut ends it. */
@interface FSNCutMarker : NSObject

+ (void)markPathsCut:(NSArray *)paths;
+ (void)clear;
+ (BOOL)isPathCut:(NSString *)path;
/* Whether a Cut is waiting for its paste. */
+ (BOOL)hasCutPaths;

@end
