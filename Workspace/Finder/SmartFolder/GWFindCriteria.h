/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import <Foundation/Foundation.h>

@class GWSavedSearch;

/*
 * Turns what a search bar searches for into a smart folder, and back.
 * Only criteria with the same meaning in both are converted; for the rest
 * (annotations, owner, kinds other than folder, application, image, movie,
 * music and document, searching one folder level only) the conversion
 * fails with a message naming them, instead of saving a search that finds
 * other files.
 */
@interface GWFindCriteria : NSObject

/* criteria is the Find window's dictionary: one entry per module, keyed by
 * the module's class name. */
+ (GWSavedSearch *)savedSearchForCriteria:(NSDictionary *)criteria
                              searchPaths:(NSArray *)paths
                                recursive:(BOOL)recursive
                                    error:(NSString **)error;

/* The rows of a search bar that show the search a smart folder does, as
 * dictionaries of "module" (the Find module's class name) and "criteria"
 * (what the module's searchCriteria gives).  Nil, with the reason in
 * error, for a search no rows can show. */
+ (NSArray *)rowsForSavedSearch:(GWSavedSearch *)search error:(NSString **)error;

@end
