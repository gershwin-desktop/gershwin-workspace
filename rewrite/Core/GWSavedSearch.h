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

/* The folder a saved search opens its window over (S-SRCH-007): the folder it
 * searches, or the home folder when that is the computer or is gone. */
+ (NSString *)openFolderForSpec:(GWSearchSpec *)spec;
/* The window title: the file name without its extension. */
+ (NSString *)titleOfFile:(NSString *)path;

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

/* Live search folders of earlier versions (S-SRCH-506).  The spec the
 * dictionary of a folder's lsf.info stands for; nil with the reason when a
 * saved search cannot hold it. */
+ (GWSearchSpec *)specWithLiveSearchFolderInfo:(NSDictionary *)info error:(NSString **)error;
/* Writes a saved search into folder for each live search folder that
 * converts, named after it; the paths written, in the order given.  The
 * others are left as they are and logged. */
+ (NSArray *)convertLiveSearchFolders:(NSArray *)paths intoFolder:(NSString *)folder;

@end
