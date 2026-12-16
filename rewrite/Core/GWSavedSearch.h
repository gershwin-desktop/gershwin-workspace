/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Saved searches (smart folders, Search.md 1.6): a GWSearchSpec written as
 * a ".savedSearch" XML property list other file managers read, and read
 * back.  The query is kept twice: as the raw metadata query text with its
 * scopes, which other programs run, and as the spec itself, so a search
 * saved here opens exactly as it was.  Only a spec whose every row the raw
 * query can say is written (S-SRCH-503). */

#import "GWSearchCriteria.h"

/* The format version this code writes (S-SRCH-501). */
enum { GWSavedSearchVersion = 1 };

@interface GWSavedSearch : NSObject

/* The raw query of spec at now, with relative dates kept relative; nil
 * with the reason, naming the criterion, when a row has no equivalent. */
+ (NSString *)rawQueryOfSpec:(GWSearchSpec *)spec error:(NSString **)error;
/* The search scopes as stored: the computer, the home folder or a path. */
+ (NSArray *)scopesOfSpec:(GWSearchSpec *)spec;

/* The whole property list (S-SRCH-500); nil with the reason. */
+ (NSDictionary *)propertyListOfSpec:(GWSearchSpec *)spec error:(NSString **)error;
+ (BOOL)writeSpec:(GWSearchSpec *)spec toFile:(NSString *)path error:(NSString **)error;

/* The spec a file holds: the stored spec when there is one, else the raw
 * query read back.  nil with the reason for a newer format (S-SRCH-501), a
 * scope that is not supported (S-SRCH-502) or a term the bar cannot show
 * (S-SRCH-503). */
+ (GWSearchSpec *)specWithPropertyList:(NSDictionary *)plist error:(NSString **)error;
+ (GWSearchSpec *)specWithContentsOfFile:(NSString *)path error:(NSString **)error;
/* The rows of a raw query; nil with the reason. */
+ (NSArray *)rowsOfRawQuery:(NSString *)query error:(NSString **)error;

@end
