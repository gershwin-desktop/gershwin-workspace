/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The index side of a search (Search.md 1.4, S-SRCH-210): asks the user's
 * metadata index for the paths a query may mean.  The index is reached
 * through its command line tool, `mdfind`, which talks to the query daemon
 * `gmds`; the command line and the defaults keys named here are the
 * documented ones (GWMetadata/INDEXING.md). */

#import "GWSearchCriteria.h"

/* An index that cannot answer: missing, not running, or asked for
 * something it does not hold. */
extern NSString *const GWSearchIndexErrorDomain;

@interface GWSearchIndex : NSObject

/* The index of this user, as the indexing preferences set it up.  With
 * indexing turned off it covers no folder. */
+ (instancetype)userIndex;

- (instancetype)initWithFolders:(NSArray *)folders
                excludedFolders:(NSArray *)excluded
                           tool:(NSString *)tool;

/* Whether the index is meant to hold what is inside folder.  Hidden
 * folders and excluded ones are never indexed. */
- (BOOL)coversFolder:(NSString *)folder;

/* Whether the index, and not the walker, answers spec: a search of the
 * computer, or of a folder the index covers. */
- (BOOL)answersSpec:(GWSearchSpec *)spec;

/* What the tool is asked for spec, or nil when a contents row holds no
 * word the index could know.  The answer may hold more than spec means;
 * searchWithSpec: tests each path again. */
+ (NSString *)queryForSpec:(GWSearchSpec *)spec;

/* Calls found for each match until it answers NO.  When the index cannot
 * answer, NO and the reason: the caller must report it, since an empty
 * result would claim that nothing matches. */
- (BOOL)searchWithSpec:(GWSearchSpec *)spec
                  date:(NSDate *)now
               handler:(BOOL (^)(NSString *path))found
                 error:(NSError **)error;

@end

/* Ends a running index query of this process.  Safe in a signal handler. */
void GWSearchIndexStop(void);
