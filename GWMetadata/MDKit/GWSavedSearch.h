/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import <Foundation/Foundation.h>

/*
 * A smart folder (".savedSearch" property list), read into the
 * query language of MDKit and written back from it.
 *
 * Only terms whose meaning is the same in both query languages are
 * translated. Everything else is collected in -unsupportedTerms; a saved
 * search with any unsupported term has no MDKit query at all, because
 * dropping a term would silently return different files than the original.
 * Approximations that still return the right kind of files (for example
 * matching a content type by file name extension) are listed in -notes.
 */
extern NSString *const GWSavedSearchWorkspaceQueryKey;

/* The parts of one comparison of -comparisons. */
extern NSString *const GWSavedSearchAttributeKey; /* the attribute name */
extern NSString *const GWSavedSearchOperatorKey;  /* ==, !=, <, <=, >, >= */
extern NSString *const GWSavedSearchValueKey;     /* NSString or NSNumber; absent for a time */
extern NSString *const GWSavedSearchModifiersKey; /* letters after a string, such as cd */
extern NSString *const GWSavedSearchTimeKey;      /* a $time function, such as today */
extern NSString *const GWSavedSearchArgumentKey;  /* the time function's argument, if any */

@interface GWSavedSearch : NSObject
{
  NSString *rawQuery;
  NSArray *scopes;
  BOOL finderFilesOnly;
  BOOL userFilesOnly;
  NSMutableArray *unsupported;
  NSMutableArray *notes;
  NSArray *paths;
  NSMutableArray *fileTerms;
  BOOL parsed;
  NSDictionary *workspaceQuery;
}

/* Reads the file; nil with a message in *error when it is no saved search
 * or from a newer format. */
+ (GWSavedSearch *)savedSearchWithContentsOfFile:(NSString *)path
                                           error:(NSString **)error;

+ (GWSavedSearch *)savedSearchWithRawQuery:(NSString *)raw
                                    scopes:(NSArray *)scopes;

/* Builds the saved search form of an MDKit query description. Nil with a
 * message in *error when a term has no saved search equivalent. */
+ (GWSavedSearch *)savedSearchWithMDKitQuery:(NSString *)mdkQuery
                                 searchPaths:(NSArray *)searchPaths
                                       error:(NSString **)error;

- (NSString *)rawQuery;

/* Scope strings as stored: kMDQueryScope* names or absolute paths. */
- (NSArray *)scopes;

- (BOOL)finderFilesOnly;
- (BOOL)userFilesOnly;

/* Directories to search; nil means everywhere that is indexed. */
- (NSArray *)searchPaths;

/* MDKit query text, or nil when anything is unsupported. Relative dates
 * ($time.today(-7)) are resolved against date. */
- (NSString *)mdkQueryStringAtDate:(NSDate *)date;

/* Size and date terms the index cannot answer: dictionaries with
 * attribute, operator and value, valid after -mdkQueryStringAtDate:. */
- (NSArray *)fileTerms;

/* YES when the file at path satisfies every one of them. */
- (BOOL)fileMatchesFileTerms:(NSString *)path;

- (NSArray *)unsupportedTerms;
- (NSArray *)notes;

/* Text for the viewer window: why there is no result, or what was
 * approximated. Nil when the search runs exactly as written. */
- (NSString *)statusText;

/* The search as a Workspace folder window made it, a property list kept
 * in the file under GWSavedSearchWorkspaceQueryKey next to the query
 * other file managers read; nil in a file saved elsewhere. */
/* The query as the comparisons that must all hold, a range being two of
 * them and a negation the inverse comparison; nil when the query is not
 * understood or is more than an "and" of comparisons. */
- (NSArray *)comparisons;

- (NSDictionary *)workspaceQuery;
- (void)setWorkspaceQuery:(NSDictionary *)query;

- (NSDictionary *)propertyList;
- (BOOL)writeToFile:(NSString *)path atomically:(BOOL)flag;

@end
