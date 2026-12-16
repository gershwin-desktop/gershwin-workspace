/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The walker side of a search (Search.md 1.4): decides whether one path
 * matches a query, cheapest test first (S-SRCH-211), and walks the roots
 * of the query.  It runs inside the `searchtool` helper and in the unit
 * tests; it has no window and no run loop. */

#import "GWSearchCriteria.h"
#import <sys/stat.h>

/* The tag names of an item's metadata (S-SRCH-113): the attribute
 * com.apple.metadata:_kMDItemUserTags, a property list array of strings,
 * each a name optionally followed by a line break and a colour number. */
NSArray *GWSearchTagsOfPath(NSString *path);

@interface GWSearchMatcher : NSObject

/* Relative dates resolve against now (S-SRCH-230). */
- (instancetype)initWithSpec:(GWSearchSpec *)spec date:(NSDate *)now;

/* Whether the item at path matches; st is its lstat, never the target's
 * (S-SRCH-115).  Internal metadata names never match (S-SRCH-220). */
- (BOOL)matchesPath:(NSString *)path stat:(const struct stat *)st;
- (BOOL)matchesPath:(NSString *)path;

/* Walks every root depth first; found is called for each match, and the
 * walk ends early when it answers NO.  A walk of the computer skips the
 * excluded paths of the spec; a root inside one is walked (S-SRCH-212). */
- (void)walkWithHandler:(BOOL (^)(NSString *path))found;

@end
