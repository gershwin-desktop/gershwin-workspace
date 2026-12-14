/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import "GWFindCriteria.h"
#import <MDKit/GWSavedSearch.h>
#import <MDKit/MDKQuery.h>
#import "../Modules/FModuleAttribute/FModuleAttribute.h"

/* The pop-up positions the Find modules store in "how" and "what". */
enum { NameContains, NameIs, NameNotContains, NameStarts, NameEnds };
enum { SizeGreater, SizeLess };
enum { KindIs, KindIsNot };
enum {
  KindPlain,
  KindFolder,
  KindExecutable,
  KindLink,
  KindApplication,
  KindImage,
  KindMovie,
  KindMusic,
  KindDocument
};
enum { LabelIs, LabelIsNot };
enum { TagIs, TagContains };
enum { DateToday, DateWithin, DateBefore, DateAfter, DateExactly };

#define DAY 86400.0

@implementation GWFindCriteria

/* Saved search wildcards in a text would change what it means. */
static BOOL hasWildcard(NSString *s)
{
  return [s rangeOfString:@"*"].location != NSNotFound ||
         [s rangeOfString:@"\""].location != NSNotFound ||
         [s rangeOfString:@"\\"].location != NSNotFound;
}

static NSString *
nameTerm(NSDictionary *c, NSString **why)
{
  NSString *s = [c objectForKey: @"what"];
  int how = [[c objectForKey: @"how"] intValue];
  NSString *mods;

  if (hasWildcard(s)) {
    *why = NSLocalizedString(@"names with *, \" or \\", @"");
    return nil;
  }
  /* "cd": without case and diacritics, as a search field matches. */
  mods = [[c objectForKey:@"caseInsensitive"] boolValue] ? @"cd" : @"";
  switch (how) {
    case NameContains:
      return [NSString stringWithFormat:@"kMDItemFSName == \"*%@*\"%@", s, mods];
    case NameIs:
      return [NSString stringWithFormat:@"kMDItemFSName == \"%@\"%@", s, mods];
    case NameNotContains:
      return [NSString stringWithFormat:@"kMDItemFSName != \"*%@*\"%@", s, mods];
    case NameStarts:
      return [NSString stringWithFormat:@"kMDItemFSName == \"%@*\"%@", s, mods];
    case NameEnds:
      return [NSString stringWithFormat:@"kMDItemFSName == \"*%@\"%@", s, mods];
  }
  *why = NSLocalizedString(@"name", @"");
  return nil;
}

/* what is Finder's colour number (0 none, 6 red), the same number the index
 * and kMDItemFSLabel use. */
static NSString *
labelTerm(NSDictionary *c, NSString **why)
{
  int color = [[c objectForKey: @"what"] intValue];

  if (color < 0 || color > 7) {
    *why = NSLocalizedString(@"label", @"");
    return nil;
  }
  return [NSString stringWithFormat: @"kMDItemFSLabel %@ %d",
          [[c objectForKey: @"how"] intValue] == LabelIsNot ? @"!=" : @"==",
          color];
}

static NSString *
tagTerm(NSDictionary *c, NSString **why)
{
  NSString *s = [c objectForKey: @"what"];

  if ([s length] == 0 || hasWildcard(s)) {
    *why = NSLocalizedString(@"tags that are empty or contain *, \" or \\", @"");
    return nil;
  }
  return [NSString stringWithFormat: @"kMDItemUserTags == \"%@%@%@\"",
          [[c objectForKey: @"how"] intValue] == TagContains ? @"*" : @"", s,
          [[c objectForKey: @"how"] intValue] == TagContains ? @"*" : @""];
}

static NSString *contentsTerm(NSDictionary *c, NSString **why)
{
  NSString *s = [c objectForKey:@"what"];

  if ([s length] == 0 || hasWildcard(s)) {
    *why = NSLocalizedString(@"contents that are empty or contain *, \" or \\", @"");
    return nil;
  }
  return [NSString stringWithFormat:@"kMDItemTextContent == \"*%@*\"cd", s];
}

/* The saved search name of an MDKit attribute the metadata row offers
 * (kMDItemX for GSMDItemX), with its MDKit type; nil for any other. */
static NSString *offeredRawName(NSString *mdk, int *type)
{
  NSDictionary *info = [MDKQuery attributeWithName:mdk];

  if ([mdk hasPrefix:@"GSMDItem"] == NO || FModuleAttributeIsOffered(mdk, info) == NO) {
    return nil;
  }
  *type = [[info objectForKey:@"type"] intValue];
  return [@"kMDItem" stringByAppendingString:[mdk substringFromIndex:8]];
}

/* Text is compared without case, as the other rows that search text do. */
static NSString *attributeTerm(NSDictionary *c, NSString **why)
{
  NSString *mdk = [c objectForKey:FModuleAttributeKey];
  NSString *s = [[c objectForKey:@"what"]
      stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
  int how = [[c objectForKey:@"how"] intValue];
  int type = 0;
  NSString *raw = offeredRawName(mdk, &type);

  if (raw == nil) {
    *why = mdk ? mdk : NSLocalizedString(@"metadata", @"");
    return nil;
  }
  if (type == FModuleAttributeNumber) {
    NSScanner *scanner = [NSScanner scannerWithString:s];
    double number;
    NSString *op = (how == FModuleAttributeLess)      ? @"<"
                   : (how == FModuleAttributeGreater) ? @">"
                                                      : @"==";

    if ([scanner scanDouble:&number] == NO || [scanner isAtEnd] == NO) {
      *why = [NSString stringWithFormat:NSLocalizedString(@"%@ that is not a number", @""), raw];
      return nil;
    }
    return [NSString stringWithFormat:@"%@ %@ %@", raw, op, s];
  }
  if ([s length] == 0 || hasWildcard(s)) {
    *why = [NSString stringWithFormat:NSLocalizedString(@"%@ that is empty or contains *, \" or \\",
                                                        @""),
                                      raw];
    return nil;
  }
  {
    BOOL lead = (how == FModuleAttributeContains || how == FModuleAttributeEnds);
    BOOL trail = (how == FModuleAttributeContains || how == FModuleAttributeStarts);

    return [NSString stringWithFormat:@"%@ == \"%@%@%@\"c", raw, lead ? @"*" : @"", s,
                                      trail ? @"*" : @""];
  }
}

/* The module compares whole kilobytes (size >> 10). */
static NSString *
sizeTerm(NSDictionary *c)
{
  long long kb = [[c objectForKey: @"what"] longLongValue];

  if ([[c objectForKey: @"how"] intValue] == SizeGreater) {
    return [NSString stringWithFormat: @"kMDItemFSSize >= %lld",
            (kb + 1) * 1024];
  }
  return [NSString stringWithFormat: @"kMDItemFSSize < %lld", kb * 1024];
}

static NSString *
kindTerm(NSDictionary *c, NSString **why)
{
  int what = [[c objectForKey: @"what"] intValue];
  NSString *op = ([[c objectForKey: @"how"] intValue] == KindIs) ? @"==" : @"!=";

  if (what == KindFolder) {
    return [NSString stringWithFormat:
            @"kMDItemContentTypeTree %@ 'public.folder'", op];
  }
  if (what == KindApplication) {
    return [NSString stringWithFormat:
            @"kMDItemContentTypeTree %@ 'com.apple.application'", op];
  }
  if (what == KindImage) {
    return [NSString stringWithFormat:@"kMDItemContentTypeTree %@ 'public.image'", op];
  }
  if (what == KindMovie) {
    return [NSString stringWithFormat:@"kMDItemContentTypeTree %@ 'public.movie'", op];
  }
  if (what == KindMusic) {
    return [NSString stringWithFormat:@"kMDItemContentTypeTree %@ 'public.audio'", op];
  }
  if (what == KindDocument && [op isEqual:@"=="]) {
    return @"(kMDItemContentTypeTree == 'public.text' || kMDItemContentTypeTree == "
           @"'com.adobe.pdf' || kMDItemContentTypeTree == 'public.composite-content')";
  }
  *why = NSLocalizedString(@"kinds other than folder, application, image, movie, music "
                           @"and document",
                           @"");
  return nil;
}

static NSString *
dateTerm(NSDictionary *c, NSString *attr, NSString **why)
{
  int how = [[c objectForKey: @"how"] intValue];
  NSDate *date = [c objectForKey: @"date"];
  double limit = [[c objectForKey: @"limit"] doubleValue];
  NSCalendar *cal = [NSCalendar currentCalendar];
  double day = 0;

  if (how == DateToday) {
    return [NSString stringWithFormat: @"%@ >= $time.today", attr];
  }
  /* A day some days before the search runs, such as yesterday. */
  if (how == DateExactly && [c objectForKey:@"daysAgo"] != nil) {
    int ago = [[c objectForKey:@"daysAgo"] intValue];

    return [NSString stringWithFormat:@"(%@ >= $time.today(%d) && %@ < $time.today(%d))", attr,
                                      -ago, attr, 1 - ago];
  }
  if (how == DateWithin) {
    return [NSString stringWithFormat: @"%@ >= $time.now(-%.0f)", attr, limit];
  }
  if (how != DateBefore && how != DateAfter && how != DateExactly) {
    *why = NSLocalizedString(@"date", @"");
    return nil;
  }
  /* The module compares calendar days, so the day's start is the bound. */
  day = [[cal dateFromComponents: [cal components:
          NSYearCalendarUnit | NSMonthCalendarUnit | NSDayCalendarUnit
                                        fromDate: date]]
         timeIntervalSinceReferenceDate];
  if (how == DateBefore) {
    return [NSString stringWithFormat: @"%@ < %.6f", attr, day];
  }
  if (how == DateAfter) {
    return [NSString stringWithFormat: @"%@ >= %.6f", attr, day + DAY];
  }
  return [NSString stringWithFormat: @"(%@ >= %.6f && %@ < %.6f)", attr, day,
          attr, day + DAY];
}

+ (GWSavedSearch *)savedSearchForCriteria:(NSDictionary *)criteria
                              searchPaths:(NSArray *)paths
                                recursive:(BOOL)recursive
                                    error:(NSString **)error
{
  NSMutableArray *terms = [NSMutableArray array];
  NSMutableArray *refused = [NSMutableArray array];
  NSString *module;
  NSArray *scopes;

  for (module in [[criteria allKeys] sortedArrayUsingSelector:
                  @selector(compare:)]) {
    NSDictionary *c = [criteria objectForKey: module];
    NSString *why = nil;
    NSString *term = nil;

    if ([module isEqualToString: @"FModuleName"]) {
      term = nameTerm(c, &why);
    } else if ([module isEqualToString: @"FModuleSize"]) {
      term = sizeTerm(c);
    } else if ([module isEqualToString: @"FModuleKind"]) {
      term = kindTerm(c, &why);
    } else if ([module isEqualToString: @"FModuleLabel"]) {
      term = labelTerm(c, &why);
    } else if ([module isEqualToString: @"FModuleTags"]) {
      term = tagTerm(c, &why);
    } else if ([module isEqualToString: @"FModuleModDate"]) {
      term = dateTerm(c, @"kMDItemContentModificationDate", &why);
    }
    else if ([module isEqualToString:@"FModuleContents"]) {
      term = contentsTerm(c, &why);
    }
    else if ([module isEqualToString:@"FModuleCrDate"]) {
      term = dateTerm(c, @"kMDItemFSCreationDate", &why);
    }
    else if ([module isEqualToString:@"FModuleAttribute"]) {
      term = attributeTerm(c, &why);
    }
    else {
      why = module;
    }
    if (term) {
      [terms addObject: term];
    } else {
      [refused addObject: why ? why : module];
    }
  }
  if (recursive == NO) {
    [refused addObject: NSLocalizedString(@"searching one folder level only",
                                          @"")];
  }
  if ([paths count] != 1) {
    [refused addObject: NSLocalizedString(@"searching several folders", @"")];
  }
  if ([refused count]) {
    if (error) {
      *error = [NSString stringWithFormat:
                NSLocalizedString(@"A smart folder cannot express: %@", @""),
                [refused componentsJoinedByString: @"; "]];
    }
    return nil;
  }
  if ([terms count] == 0) {
    if (error) {
      *error = NSLocalizedString(@"No search criteria!", @"");
    }
    return nil;
  }
  scopes = [NSArray arrayWithObject:
            [[paths objectAtIndex: 0] isEqualToString: @"/"]
            ? @"kMDQueryScopeComputer" : [paths objectAtIndex: 0]];
  return [GWSavedSearch savedSearchWithRawQuery:
          [terms componentsJoinedByString: @" && "] scopes: scopes];
}

/* ---- reading a smart folder back --------------------------------------- */

static NSDictionary *rowOf(NSString *module, NSDictionary *criteria)
{
  return [NSDictionary dictionaryWithObjectsAndKeys:module, @"module", criteria, @"criteria", nil];
}

static NSDictionary *howWhat(int how, id what)
{
  return [NSDictionary
      dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:how], @"how", what, @"what", nil];
}

/* Text between saved search wildcards, with where the wildcards were; nil
 * for text with a wildcard inside, which no row can show. */
static NSString *patternText(NSString *pattern, BOOL *lead, BOOL *trail)
{
  NSString *s = pattern;

  *lead = [s hasPrefix:@"*"];
  if (*lead) {
    s = [s substringFromIndex:1];
  }
  *trail = [s hasSuffix:@"*"];
  if (*trail) {
    s = [s substringToIndex:[s length] - 1];
  }
  if ([s length] == 0 || [s rangeOfString:@"*"].location != NSNotFound) {
    return nil;
  }
  return s;
}

static NSDictionary *nameRow(NSString *op, NSString *pattern, NSString *mods)
{
  BOOL lead, trail;
  NSString *s = patternText(pattern, &lead, &trail);
  NSMutableDictionary *c;
  int how;

  if (s == nil) {
    return nil;
  }
  if ([op isEqual:@"!="]) {
    if (!(lead && trail)) {
      return nil;
    }
    how = NameNotContains;
  }
  else if (lead && trail) {
    how = NameContains;
  }
  else if (lead) {
    how = NameEnds;
  }
  else if (trail) {
    how = NameStarts;
  }
  else {
    how = NameIs;
  }
  c = [NSMutableDictionary dictionaryWithDictionary:howWhat(how, s)];
  [c setObject:[NSNumber numberWithBool:([mods rangeOfString:@"c"].location != NSNotFound)]
        forKey:@"caseInsensitive"];
  return rowOf(@"FModuleName", c);
}

static NSDictionary *kindRow(NSString *op, NSString *type)
{
  static const struct {
    const char *uti;
    int kind;
  } kinds[] = {
    { "public.folder", KindFolder },
    { "com.apple.application", KindApplication },
    { "com.apple.application-bundle", KindApplication },
    { "public.image", KindImage },
    { "public.movie", KindMovie },
    { "public.audio", KindMusic },
  };
  unsigned i;

  for (i = 0; i < sizeof(kinds) / sizeof(kinds[0]); i++) {
    if ([type isEqual:[NSString stringWithUTF8String:kinds[i].uti]]) {
      return rowOf(@"FModuleKind", howWhat([op isEqual:@"=="] ? KindIs : KindIsNot,
                                           [NSNumber numberWithInt:kinds[i].kind]));
    }
  }
  return nil;
}

/* Whole days back from a $time.today argument such as "-3". */
static BOOL daysBack(NSDictionary *c, NSString *function, int *days)
{
  NSString *arg = [c objectForKey:GWSavedSearchArgumentKey];

  if ([[c objectForKey:GWSavedSearchTimeKey] isEqual:function] == NO) {
    return NO;
  }
  *days = (arg == nil) ? 0 : -[arg intValue];
  return YES;
}

static NSDictionary *dateRow(NSString *module, NSDictionary *c, NSDictionary *next, BOOL *usedNext)
{
  NSString *op = [c objectForKey:GWSavedSearchOperatorKey];
  NSNumber *seconds = [c objectForKey:GWSavedSearchValueKey];
  int days, nextDays;

  *usedNext = NO;
  if ([op isEqual:@">="] && daysBack(c, @"today", &days)) {
    /* A day some days back is the range from its start to the next. */
    if (next != nil &&
        [[next objectForKey:GWSavedSearchAttributeKey]
            isEqual:[c objectForKey:GWSavedSearchAttributeKey]] &&
        [[next objectForKey:GWSavedSearchOperatorKey] isEqual:@"<"] &&
        daysBack(next, @"today", &nextDays) && nextDays == days - 1 && days > 0) {
      *usedNext = YES;
      return rowOf(module,
                   [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:DateExactly],
                                                              @"how", [NSNumber numberWithInt:days],
                                                              @"daysAgo", nil]);
    }
    if (days == 0) {
      return rowOf(module, [NSDictionary dictionaryWithObject:[NSNumber numberWithInt:DateToday]
                                                       forKey:@"how"]);
    }
    return rowOf(module,
                 [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:DateWithin],
                                                            @"how",
                                                            [NSNumber numberWithDouble:days * DAY],
                                                            @"limit", nil]);
  }
  if ([op isEqual:@">="] && [[c objectForKey:GWSavedSearchTimeKey] isEqual:@"now"]) {
    return rowOf(
        module,
        [NSDictionary dictionaryWithObjectsAndKeys:
                          [NSNumber numberWithInt:DateWithin], @"how",
                          [NSNumber numberWithDouble:-[[c objectForKey:GWSavedSearchArgumentKey]
                                                         doubleValue]],
                          @"limit", nil]);
  }
  if ([seconds isKindOfClass:[NSNumber class]]) {
    double t = [seconds doubleValue];

    /* The bounds are the starts of days: after a day starts at the next. */
    if ([op isEqual:@"<"]) {
      return rowOf(
          module,
          [NSDictionary
              dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:DateBefore], @"how",
                                           [NSDate dateWithTimeIntervalSinceReferenceDate:t],
                                           @"date", nil]);
    }
    if ([op isEqual:@">="]) {
      return rowOf(
          module,
          [NSDictionary
              dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:DateAfter], @"how",
                                           [NSDate dateWithTimeIntervalSinceReferenceDate:t - DAY],
                                           @"date", nil]);
    }
  }
  return nil;
}

/* Any other attribute the metadata row offers, compared the ways it can. */
static NSDictionary *attributeRow(NSString *attr, NSString *op, id value)
{
  NSString *mdk;
  int type = 0;
  int how;
  NSString *what;

  if ([attr hasPrefix:@"kMDItem"] == NO) {
    return nil;
  }
  mdk = [@"GSMDItem" stringByAppendingString:[attr substringFromIndex:7]];
  if (offeredRawName(mdk, &type) == nil) {
    return nil;
  }
  if (type == FModuleAttributeNumber) {
    if ([value isKindOfClass:[NSNumber class]] == NO) {
      return nil;
    }
    if ([op isEqual:@"=="]) {
      how = FModuleAttributeEqual;
    }
    else if ([op isEqual:@"<"]) {
      how = FModuleAttributeLess;
    }
    else if ([op isEqual:@">"]) {
      how = FModuleAttributeGreater;
    }
    else {
      return nil;
    }
    what = [value stringValue];
  }
  else {
    BOOL lead, trail;

    if ([value isKindOfClass:[NSString class]] == NO || [op isEqual:@"=="] == NO) {
      return nil;
    }
    what = patternText(value, &lead, &trail);
    if (what == nil) {
      return nil;
    }
    how = (lead && trail) ? FModuleAttributeContains
          : lead          ? FModuleAttributeEnds
          : trail         ? FModuleAttributeStarts
                          : FModuleAttributeIs;
  }
  return rowOf(@"FModuleAttribute",
               [NSDictionary dictionaryWithObjectsAndKeys:mdk, FModuleAttributeKey,
                                                          [NSNumber numberWithInt:how], @"how",
                                                          what, @"what", nil]);
}

static NSDictionary *rowForComparison(NSDictionary *c, NSDictionary *next, BOOL *usedNext)
{
  NSString *attr = [c objectForKey:GWSavedSearchAttributeKey];
  NSString *op = [c objectForKey:GWSavedSearchOperatorKey];
  id value = [c objectForKey:GWSavedSearchValueKey];
  BOOL isText = [value isKindOfClass:[NSString class]];
  BOOL lead, trail;

  *usedNext = NO;
  if (isText && ([attr isEqual:@"kMDItemFSName"] || [attr isEqual:@"kMDItemDisplayName"])) {
    return nameRow(op, value, [c objectForKey:GWSavedSearchModifiersKey]);
  }
  if (isText && [attr isEqual:@"kMDItemTextContent"] && [op isEqual:@"=="]) {
    NSString *s = patternText(value, &lead, &trail);

    return s ? rowOf(@"FModuleContents", [NSDictionary dictionaryWithObject:s forKey:@"what"])
             : nil;
  }
  if (isText &&
      ([attr isEqual:@"kMDItemContentTypeTree"] || [attr isEqual:@"kMDItemContentType"]) &&
      ([op isEqual:@"=="] || [op isEqual:@"!="])) {
    return kindRow(op, value);
  }
  if ([value isKindOfClass:[NSNumber class]] && [attr isEqual:@"kMDItemFSSize"]) {
    long long bytes = [value longLongValue];

    /* The module compares whole kilobytes: more than k is from k + 1. */
    if ([op isEqual:@">="] || [op isEqual:@">"]) {
      long long kb = bytes / 1024 - ([op isEqual:@">="] ? 1 : 0);

      return rowOf(@"FModuleSize", howWhat(SizeGreater, [NSNumber numberWithLongLong:kb]));
    }
    if ([op isEqual:@"<"] || [op isEqual:@"<="]) {
      return rowOf(@"FModuleSize", howWhat(SizeLess, [NSNumber numberWithLongLong:bytes / 1024]));
    }
    return nil;
  }
  if ([value isKindOfClass:[NSNumber class]] && [attr isEqual:@"kMDItemFSLabel"] &&
      ([op isEqual:@"=="] || [op isEqual:@"!="])) {
    return rowOf(@"FModuleLabel", howWhat([op isEqual:@"=="] ? LabelIs : LabelIsNot,
                                          [NSNumber numberWithInt:[value intValue]]));
  }
  if (isText && [attr isEqual:@"kMDItemUserTags"] && [op isEqual:@"=="]) {
    NSString *s = patternText(value, &lead, &trail);

    if (s == nil || lead != trail) {
      return nil;
    }
    return rowOf(@"FModuleTags", howWhat(lead ? TagContains : TagIs, s));
  }
  if ([attr isEqual:@"kMDItemContentModificationDate"] ||
      [attr isEqual:@"kMDItemFSContentChangeDate"]) {
    return dateRow(@"FModuleModDate", c, next, usedNext);
  }
  if ([attr isEqual:@"kMDItemFSCreationDate"] || [attr isEqual:@"kMDItemContentCreationDate"]) {
    return dateRow(@"FModuleCrDate", c, next, usedNext);
  }
  return attributeRow(attr, op, value);
}

+ (NSArray *)rowsForSavedSearch:(GWSavedSearch *)search error:(NSString **)error
{
  NSArray *comparisons = [search comparisons];
  NSMutableArray *rows = [NSMutableArray array];
  NSMutableSet *modules = [NSMutableSet set];
  NSUInteger i;

  if (comparisons == nil) {
    if (error) {
      *error = NSLocalizedString(@"more than an \"and\" of criteria", @"");
    }
    return nil;
  }
  for (i = 0; i < [comparisons count]; i++) {
    NSDictionary *c = [comparisons objectAtIndex:i];
    NSDictionary *next = (i + 1 < [comparisons count]) ? [comparisons objectAtIndex:i + 1] : nil;
    BOOL usedNext = NO;
    NSDictionary *row = rowForComparison(c, next, &usedNext);
    NSString *module = [row objectForKey:@"module"];

    /* A search bar has one row of each kind. */
    if (row == nil || [modules containsObject:module]) {
      if (error) {
        *error = [c objectForKey:GWSavedSearchAttributeKey];
      }
      return nil;
    }
    [modules addObject:module];
    [rows addObject:row];
    if (usedNext) {
      i++;
    }
  }
  return rows;
}

@end
