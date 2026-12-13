/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWSearchQuery.h"

NSString *const GWSearchRowModuleKey = @"module";
NSString *const GWSearchRowCriteriaKey = @"criteria";
NSString *const GWSearchDaysAgoKey = @"daysAgo";

/* The keys of -propertyList.  The version lets a later format refuse an
 * older reader instead of being misread. */
static NSString *const kVersionKey = @"Version";
static NSString *const kScopeKey = @"Scope";
static NSString *const kFolderKey = @"Folder";
static NSString *const kTextKey = @"Text";
static NSString *const kMatchKey = @"Match";
static NSString *const kRowsKey = @"Rows";
static NSString *const kScopeComputer = @"Computer";
static NSString *const kScopeFolder = @"Folder";
static NSString *const kMatchName = @"Name";
static NSString *const kMatchContents = @"Contents";
static const int kVersion = 1;

/* The modules the search field itself asks. */
static NSString *const kNameModule = @"FModuleName";
static NSString *const kContentsModule = @"FModuleContents";
static NSString *const kKindModule = @"FModuleKind";
static NSString *const kModDateModule = @"FModuleModDate";
static NSString *const kCrDateModule = @"FModuleCrDate";

#define DAY_SECONDS 86400.0

NSDate *GWSearchStartOfDay(NSDate *date)
{
  NSCalendar *cal = [NSCalendar currentCalendar];
  NSDateComponents *c = [cal components:NSYearCalendarUnit | NSMonthCalendarUnit | NSDayCalendarUnit
                               fromDate:date];

  return [cal dateFromComponents:c];
}

/* Days are counted on the calendar, not in hours, so a day that is
 * longer or shorter for daylight saving time is still one day. */
static NSDate *startOfDayBefore(NSDate *now, NSInteger days)
{
  NSDateComponents *c = [[NSDateComponents new] autorelease];

  [c setDay:-days];
  return GWSearchStartOfDay([[NSCalendar currentCalendar]
      dateByAddingComponents:c
                      toDate:GWSearchStartOfDay(now)
                     options:0]);
}

static NSCalendarDate *calendarDate(NSDate *date)
{
  return [[[NSCalendarDate alloc]
      initWithTimeIntervalSinceReferenceDate:[date timeIntervalSinceReferenceDate]] autorelease];
}

NSDictionary *GWSearchResolvedCriteria(NSString *module, NSDictionary *criteria, NSDate *now)
{
  NSMutableDictionary *c;
  int how;
  id daysAgo;
  id date;

  if ([module isEqual:kModDateModule] == NO && [module isEqual:kCrDateModule] == NO) {
    return criteria;
  }
  c = [[criteria mutableCopy] autorelease];
  how = [[c objectForKey:@"how"] intValue];
  daysAgo = [c objectForKey:GWSearchDaysAgoKey];
  date = [c objectForKey:@"date"];

  if (how == GWSearchDateToday) {
    /* "Today" is the day the search runs, not the one it was made on. */
    [c setObject:[NSNumber numberWithDouble:[GWSearchStartOfDay(now) timeIntervalSinceDate:now]]
          forKey:@"limit"];
  }
  if (daysAgo != nil) {
    date = startOfDayBefore(now, [daysAgo integerValue]);
  }
  else if (date == nil) {
    date = now;
  }
  /* The modules ask the date for its calendar format and day of month. */
  [c setObject:calendarDate(date) forKey:@"date"];
  return c;
}

NSArray *GWSearchVirtualFileSystemPaths(void)
{
  return [NSArray arrayWithObjects:@"/dev", @"/proc", @"/run", @"/sys", nil];
}

@implementation GWSearchQuery

- (void)dealloc
{
  [folderPath release];
  [text release];
  [rows release];
  [super dealloc];
}

- (id)initInFolder:(NSString *)path
{
  self = [super init];
  if (self) {
    scope = GWSearchScopeFolder;
    folderPath = [path copy];
    text = @"";
    match = GWSearchMatchName;
    rows = [NSMutableArray new];
  }
  return self;
}

+ (GWSearchQuery *)queryInFolder:(NSString *)path
{
  return [[[self alloc] initInFolder:path] autorelease];
}

- (id)copyWithZone:(NSZone *)zone
{
  GWSearchQuery *q = [[GWSearchQuery allocWithZone:zone] initInFolder:folderPath];

  [q setScope:scope];
  [q setText:text];
  [q setMatch:match];
  [q setRows:rows];
  return q;
}

static NSDictionary *rowWith(NSString *module, NSDictionary *criteria)
{
  return [NSDictionary dictionaryWithObjectsAndKeys:module, GWSearchRowModuleKey, criteria,
                                                    GWSearchRowCriteriaKey, nil];
}

static NSDictionary *dateRow(GWSearchDateHow how, id limitOrDaysAgo, NSString *key)
{
  NSMutableDictionary *c = [NSMutableDictionary dictionary];

  [c setObject:[NSNumber numberWithInt:how] forKey:@"how"];
  if (limitOrDaysAgo != nil) {
    [c setObject:limitOrDaysAgo forKey:key];
  }
  return rowWith(kModDateModule, c);
}

static NSDictionary *kindRow(GWSearchKind kind)
{
  return rowWith(kKindModule,
                 [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:0], @"how",
                                                            [NSNumber numberWithInt:kind], @"what",
                                                            nil]);
}

+ (GWSearchQuery *)builtInQuery:(GWSearchBuiltIn)which
{
  GWSearchQuery *q = [self queryInFolder:NSHomeDirectory()];
  NSDictionary *r = nil;

  switch (which) {
    case GWSearchBuiltInToday:
      r = dateRow(GWSearchDateToday, nil, nil);
      break;
    case GWSearchBuiltInYesterday:
      r = dateRow(GWSearchDateExactly, [NSNumber numberWithInt:1], GWSearchDaysAgoKey);
      break;
    case GWSearchBuiltInPastWeek:
      r = dateRow(GWSearchDateWithin, [NSNumber numberWithDouble:7 * DAY_SECONDS], @"limit");
      break;
    case GWSearchBuiltInAllImages:
      r = kindRow(GWSearchKindImage);
      break;
    case GWSearchBuiltInAllMovies:
      r = kindRow(GWSearchKindMovie);
      break;
    case GWSearchBuiltInAllDocuments:
      r = kindRow(GWSearchKindDocument);
      break;
    default:
      return nil;
  }
  [q setRows:[NSArray arrayWithObject:r]];
  return q;
}

+ (NSString *)titleOfBuiltIn:(GWSearchBuiltIn)which
{
  static NSString *const titles[] = { @"Today",      @"Yesterday",  @"Past Week",
                                      @"All Images", @"All Movies", @"All Documents" };

  if ((unsigned)which >= GWSearchBuiltInCount) {
    return nil;
  }
  return titles[which];
}

- (GWSearchScope)scope
{
  return scope;
}

- (void)setScope:(GWSearchScope)aScope
{
  scope = aScope;
}

- (NSString *)folderPath
{
  return folderPath;
}

- (void)setFolderPath:(NSString *)path
{
  ASSIGNCOPY(folderPath, path);
}

- (NSString *)text
{
  return text;
}

- (void)setText:(NSString *)aText
{
  ASSIGNCOPY(text, (aText ? aText : @""));
}

- (GWSearchMatch)match
{
  return match;
}

- (void)setMatch:(GWSearchMatch)aMatch
{
  match = aMatch;
}

- (NSArray *)rows
{
  return rows;
}

- (void)setRows:(NSArray *)someRows
{
  [rows setArray:(someRows ? someRows : [NSArray array])];
}

- (NSArray *)searchPaths
{
  if (scope == GWSearchScopeComputer || folderPath == nil) {
    return [NSArray arrayWithObject:@"/"];
  }
  return [NSArray arrayWithObject:folderPath];
}

- (NSArray *)excludedPaths
{
  if ([[[self searchPaths] objectAtIndex:0] isEqual:@"/"]) {
    return GWSearchVirtualFileSystemPaths();
  }
  return [NSArray array];
}

- (NSString *)trimmedText
{
  return [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

- (NSDictionary *)engineCriteriaAtDate:(NSDate *)now
{
  NSMutableDictionary *criteria = [NSMutableDictionary dictionary];
  NSString *typed = [self trimmedText];
  NSDictionary *r;

  if ([typed length] > 0) {
    if (match == GWSearchMatchContents) {
      [criteria setObject:[NSDictionary dictionaryWithObject:typed forKey:@"what"]
                   forKey:kContentsModule];
    }
    else {
      /* A search field is expected to ignore case. */
      [criteria
          setObject:[NSDictionary dictionaryWithObjectsAndKeys:typed, @"what",
                                                               [NSNumber numberWithInt:0], @"how",
                                                               [NSNumber numberWithBool:YES],
                                                               @"caseInsensitive", nil]
             forKey:kNameModule];
    }
  }
  for (r in rows) {
    NSString *module = [r objectForKey:GWSearchRowModuleKey];
    NSDictionary *c = [r objectForKey:GWSearchRowCriteriaKey];

    if ([module length] > 0 && [c isKindOfClass:[NSDictionary class]]) {
      [criteria setObject:GWSearchResolvedCriteria(module, c, now) forKey:module];
    }
  }
  return ([criteria count] > 0) ? criteria : nil;
}

- (BOOL)hasCriteria
{
  return ([self engineCriteriaAtDate:[NSDate date]] != nil);
}

- (NSDictionary *)propertyList
{
  NSMutableDictionary *pl = [NSMutableDictionary dictionary];

  [pl setObject:[NSNumber numberWithInt:kVersion] forKey:kVersionKey];
  [pl setObject:(scope == GWSearchScopeComputer) ? kScopeComputer : kScopeFolder forKey:kScopeKey];
  if (folderPath != nil) {
    [pl setObject:folderPath forKey:kFolderKey];
  }
  [pl setObject:text forKey:kTextKey];
  [pl setObject:(match == GWSearchMatchContents) ? kMatchContents : kMatchName forKey:kMatchKey];
  [pl setObject:[NSArray arrayWithArray:rows] forKey:kRowsKey];
  return pl;
}

+ (GWSearchQuery *)queryWithPropertyList:(NSDictionary *)plist
{
  GWSearchQuery *q;
  NSString *folder;
  NSString *aText;
  NSArray *someRows;
  NSDictionary *r;

  if ([plist isKindOfClass:[NSDictionary class]] == NO ||
      [[plist objectForKey:kVersionKey] intValue] != kVersion) {
    return nil;
  }
  folder = [plist objectForKey:kFolderKey];
  aText = [plist objectForKey:kTextKey];
  someRows = [plist objectForKey:kRowsKey];
  if ((folder != nil && [folder isKindOfClass:[NSString class]] == NO) ||
      (aText != nil && [aText isKindOfClass:[NSString class]] == NO) ||
      (someRows != nil && [someRows isKindOfClass:[NSArray class]] == NO)) {
    return nil;
  }
  for (r in someRows) {
    if ([r isKindOfClass:[NSDictionary class]] == NO ||
        [[r objectForKey:GWSearchRowModuleKey] isKindOfClass:[NSString class]] == NO ||
        [[r objectForKey:GWSearchRowCriteriaKey] isKindOfClass:[NSDictionary class]] == NO) {
      return nil;
    }
  }
  q = [self queryInFolder:folder];
  [q setScope:[[plist objectForKey:kScopeKey] isEqual:kScopeComputer] ? GWSearchScopeComputer
                                                                      : GWSearchScopeFolder];
  [q setText:aText];
  [q setMatch:[[plist objectForKey:kMatchKey] isEqual:kMatchContents] ? GWSearchMatchContents
                                                                      : GWSearchMatchName];
  [q setRows:someRows];
  return q;
}

@end
