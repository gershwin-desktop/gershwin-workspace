/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* What a folder window searches for: where, the text typed in the search
 * field and the criteria rows under it.  Foundation only, so the rules can
 * be tested without a window; the search modules (Finder/Modules) do the
 * matching, this only says which of them to ask and with what. */

#import "GWSearchKinds.h"
#import <Foundation/Foundation.h>

typedef enum {
  /* Every disk, less the virtual file systems of the kernel. */
  GWSearchScopeComputer = 0,
  /* One folder and everything below it. */
  GWSearchScopeFolder
} GWSearchScope;

/* What the text of the search field is matched against. */
typedef enum { GWSearchMatchName = 0, GWSearchMatchContents } GWSearchMatch;

/* The searches the sidebar offers under "Search For". */
typedef enum {
  GWSearchBuiltInToday = 0,
  GWSearchBuiltInYesterday,
  GWSearchBuiltInPastWeek,
  GWSearchBuiltInAllImages,
  GWSearchBuiltInAllMovies,
  GWSearchBuiltInAllDocuments,
  GWSearchBuiltInCount
} GWSearchBuiltIn;

/* The date modules' "how". */
typedef enum {
  GWSearchDateToday = 0,
  GWSearchDateWithin,
  GWSearchDateBefore,
  GWSearchDateAfter,
  GWSearchDateExactly
} GWSearchDateHow;

/* Keys of a criteria row. */
extern NSString *const GWSearchRowModuleKey;   /* class name of the module */
extern NSString *const GWSearchRowCriteriaKey; /* the module's criteria */

/* Optional key of a date module's criteria: the day searched for is this
 * many days before the day the search runs, so a saved "Yesterday" stays
 * yesterday. */
extern NSString *const GWSearchDaysAgoKey;

/* Start of the calendar day date is on, in the local time zone. */
NSDate *GWSearchStartOfDay(NSDate *date);

/* A module's criteria made ready to run at now: a date module's relative
 * day resolved, and every date turned into the calendar date the modules
 * compare with.  Other criteria come back unchanged. */
NSDictionary *GWSearchResolvedCriteria(NSString *module, NSDictionary *criteria, NSDate *now);

/* Directories the search of the whole computer does not enter: the
 * kernel's views of processes and devices, which are no files of anyone's
 * and some of which never end. */
NSArray *GWSearchVirtualFileSystemPaths(void);

@interface GWSearchQuery : NSObject <NSCopying> {
  GWSearchScope scope;
  NSString *folderPath;
  NSString *text;
  GWSearchMatch match;
  NSMutableArray *rows;
}

/* An empty query searching path by name. */
+ (GWSearchQuery *)queryInFolder:(NSString *)path;

/* A query read back from -propertyList; nil when plist is no query. */
+ (GWSearchQuery *)queryWithPropertyList:(NSDictionary *)plist;

/* The query of a sidebar search.  These look through the home folder: a
 * search walks the disk, and the files a person means by "today" or "all
 * images" are theirs, not the system's. */
+ (GWSearchQuery *)builtInQuery:(GWSearchBuiltIn)which;

/* The English title of a sidebar search, the key of its translations. */
+ (NSString *)titleOfBuiltIn:(GWSearchBuiltIn)which;

- (GWSearchScope)scope;
- (void)setScope:(GWSearchScope)aScope;

/* The folder of a folder search; also kept while the scope is the
 * computer, so switching back finds it again. */
- (NSString *)folderPath;
- (void)setFolderPath:(NSString *)path;

- (NSString *)text;
- (void)setText:(NSString *)aText;

- (GWSearchMatch)match;
- (void)setMatch:(GWSearchMatch)aMatch;

/* NSDictionary rows with GWSearchRowModuleKey and GWSearchRowCriteriaKey,
 * in the order they are shown. */
- (NSArray *)rows;
- (void)setRows:(NSArray *)someRows;

/* Where the search starts. */
- (NSArray *)searchPaths;

/* Directories under the search paths the search does not enter. */
- (NSArray *)excludedPaths;

/* Criteria in the form the search tool takes: one entry per module class,
 * the text of the search field included, dates resolved at now.  Nil when
 * there is nothing to search for.  A row of the module the search field
 * uses replaces the field's own criteria, as one module can only be asked
 * once. */
- (NSDictionary *)engineCriteriaAtDate:(NSDate *)now;

- (BOOL)hasCriteria;

/* Property list values only, to be saved in a smart folder. */
- (NSDictionary *)propertyList;

@end
