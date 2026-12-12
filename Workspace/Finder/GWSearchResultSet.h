/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* The paths a search found so far, each once, in the order they came.
 * The search tool reports them one by one while it walks the disk; the
 * window takes them in batches, and drops the ones that are gone. */

#import <Foundation/Foundation.h>

@interface GWSearchResultSet : NSObject {
  NSMutableArray *paths;
  NSMutableSet *known;
}

/* Adds the paths not found before; returns those, in order. */
- (NSArray *)addPaths:(NSArray *)somePaths;

/* Removes the paths given and everything below them; returns what was
 * removed, in order. */
- (NSArray *)removePathsAtOrBelow:(NSArray *)gonePaths;

- (BOOL)containsPath:(NSString *)path;
- (NSArray *)paths;
- (NSUInteger)count;
- (void)removeAllPaths;

@end
