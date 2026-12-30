/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The search client with the documented shape of NSMetadataQuery
 * (10.4-10.6; reference page "NSMetadataQuery Class Reference", S-SRCH-600).
 * GNUstep base declares the class but leaves every method to a subclass
 * (spikes.md, T-025), so this is that subclass: callers use the base
 * class's methods, scopes and notification names and need no change when
 * base gains a working class.
 *
 * The back end is the `searchtool` helper process (S-SRCH-202): it gets
 * the query, asks the metadata index or walks a folder the index does not
 * cover (S-SRCH-210) and sends found paths, which arrive here in batches on
 * the main thread (S-SRCH-602).  The helper ends when the query stops, when
 * its search ends, and when this process is gone. */

#import "GWSearchCriteria.h"
#import <Foundation/Foundation.h>

/* One result; answers the documented attribute keys of a file. */
@interface GWMetadataItem : NSMetadataItem
- (instancetype)initWithPath:(NSString *)path;
@property (nonatomic, readonly, copy) NSString *path;
@end

@interface GWMetadataQuery : NSMetadataQuery

/* Where the helper is; the application sets it once at start. */
+ (void)setHelperPath:(NSString *)path;
+ (NSString *)helperPath;

/* The query model the walker runs.  Setting it also sets the predicate and
 * the search scopes to what it means; a bare predicate that no model
 * describes finds nothing, since the walker cannot run arbitrary
 * predicates. */
@property (nonatomic, copy) GWSearchSpec *spec;

/* Seconds the helper has to announce itself (S-SRCH-203). */
@property (nonatomic) NSTimeInterval announceTimeout;

@end
