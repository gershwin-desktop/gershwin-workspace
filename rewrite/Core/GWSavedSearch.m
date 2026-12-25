/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 *
 * Written from the published description of the metadata query
 * expression syntax ("attribute operator value", string modifiers c, d
 * and w, the $time functions) and of the saved search property list.
 */

#import "GWSavedSearch.h"
#import "GWLocalization.h"

static NSString *const VersionKey = @"CompatibleVersion";
static NSString *const RawQueryKey = @"RawQuery";
static NSString *const RawQueryDictKey = @"RawQueryDict";
static NSString *const ScopesKey = @"SearchScopes";
static NSString *const CriteriaKey = @"SearchCriteria";
/* The spec itself, which other programs ignore. */
static NSString *const SpecKey = @"WorkspaceQuery";

static NSString *const ScopeComputer = @"kMDQueryScopeComputer";
static NSString *const ScopeHome = @"kMDQueryScopeHome";

static id Fail(NSString **error, NSString *reason)
{
  if (error != NULL) {
    *error = reason;
  }
  return nil;
}

static NSString *TitleOf(NSString *criterion)
{
  NSString *title = [GWSearchCriterion criterionWithIdentifier:criterion].title;
  return title != nil ? GWLocalizedKey(title) : criterion;
}

/* A string value in quotes, with the quote and the backslash escaped. */
static NSString *Quoted(NSString *text)
{
  NSString *escaped = [text stringByReplacingOccurrencesOfString:@"\\" withString:@"\\\\"];
  escaped = [escaped stringByReplacingOccurrencesOfString:@"\"" withString:@"\\\""];
  return [NSString stringWithFormat:@"\"%@\"", escaped];
}

static NSDateFormatter *ISOFormatter(void)
{
  NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
  [formatter setDateFormat:@"yyyy-MM-dd'T'HH:mm:ss'Z'"];
  [formatter setTimeZone:[NSTimeZone timeZoneWithName:@"UTC"]];
  [formatter setLocale:[[NSLocale alloc] initWithLocaleIdentifier:@"en_US_POSIX"]];
  return formatter;
}

static NSString *ISOTime(NSDate *date)
{
  return [NSString stringWithFormat:@"$time.iso(%@)", [ISOFormatter() stringFromDate:date]];
}

/* The raw terms of one row; nil when it has none. */
static NSArray *TermsOfRow(GWSearchRow *row, NSString **error)
{
  NSString *c = row.criterion;
  NSString *op = row.op;
  NSString *a = [GWSearchCriterion criterionWithIdentifier:c].attribute;
  id value = row.value;
  BOOL text = [c isEqualToString:GWSearchName] || [c isEqualToString:GWSearchContents] ||
              [c isEqualToString:GWSearchTags];
  if (text) {
    NSString *t = [value isKindOfClass:[NSString class]] ? value : @"";
    /* A wildcard in the text would become one of the query's own. */
    if ([t rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"*?"]]
            .location != NSNotFound) {
      Fail(error, [NSString stringWithFormat:GWLocalized(@"The %@ text holds a wildcard character.",
                                                         @"saved search refusal: criterion"),
                                             TitleOf(c)]);
      return nil;
    }
    NSString *pattern = nil;
    NSString *how = @"==";
    if ([op isEqualToString:GWSearchContains] || [op isEqualToString:GWSearchIncludes]) {
      pattern = [NSString stringWithFormat:@"*%@*", t];
    }
    else if ([op isEqualToString:GWSearchNotContains]) {
      pattern = [NSString stringWithFormat:@"*%@*", t];
      how = @"!=";
    }
    else if ([op isEqualToString:GWSearchStartsWith]) {
      pattern = [NSString stringWithFormat:@"%@*", t];
    }
    else if ([op isEqualToString:GWSearchEndsWith]) {
      pattern = [NSString stringWithFormat:@"*%@", t];
    }
    else if ([op isEqualToString:GWSearchIs]) {
      pattern = t;
    }
    if (pattern == nil) {
      Fail(error, [NSString stringWithFormat:GWLocalized(@"The %@ condition cannot be saved.",
                                                         @"saved search refusal: criterion"),
                                             TitleOf(c)]);
      return nil;
    }
    return @[ [NSString stringWithFormat:@"%@ %@ %@cd", a, how, Quoted(pattern)] ];
  }
  if ([c isEqualToString:GWSearchSize]) {
    /* Whole kilobytes, as the comparison is made (S-SRCH-112). */
    long long bytes = [value longLongValue] / 1024 * 1024;
    NSString *how = [op isEqualToString:GWSearchGreaterThan] ? @">" : @"<";
    return @[ [NSString stringWithFormat:@"%@ %@ %lld", a, how, bytes] ];
  }
  if ([c isEqualToString:GWSearchLabel]) {
    NSString *how = [op isEqualToString:GWSearchIsNot] ? @"!=" : @"==";
    return @[ [NSString stringWithFormat:@"%@ %@ %ld", a, how, (long)[value integerValue]] ];
  }
  if ([c isEqualToString:GWSearchKind]) {
    NSString *type =
        [value isKindOfClass:[NSString class]] ? [GWSearchKindContentTypes() objectForKey:value] : nil;
    if (type == nil) {
      Fail(error,
           GWLocalized(@"This Kind cannot be saved: only folders, applications, images, movies, "
                       @"music and documents can.",
                       @"saved search refusal"));
      return nil;
    }
    NSString *how = [op isEqualToString:GWSearchIsNot] ? @"!=" : @"==";
    return @[ [NSString stringWithFormat:@"%@ %@ %@", a, how, Quoted(type)] ];
  }
  if ([c isEqualToString:GWSearchDateModified] || [c isEqualToString:GWSearchDateCreated]) {
    if ([op isEqualToString:GWSearchToday]) {
      return @[ [NSString stringWithFormat:@"%@ >= $time.today", a] ];
    }
    if ([op isEqualToString:GWSearchWithin]) {
      NSString *code = value;
      if (![code isKindOfClass:[NSString class]] || [code length] < 2) {
        return nil;
      }
      long count = (long)[[code substringToIndex:[code length] - 1] integerValue];
      unichar unit = [code characterAtIndex:[code length] - 1];
      /* Days and weeks back from now; months as calendar months. */
      if (unit == 'm') {
        return @[ [NSString stringWithFormat:@"%@ >= $time.this_month(-%ld)", a, count] ];
      }
      long days = unit == 'w' ? 7 * count : count;
      return @[ [NSString stringWithFormat:@"%@ >= $time.now(-%ld)", a, days * 86400] ];
    }
    NSDate *start = nil, *end = nil;
    if (!GWSearchDateRange(row, [NSDate date], &start, &end)) {
      return nil;
    }
    NSMutableArray *terms = [NSMutableArray array];
    if (start != nil) {
      [terms addObject:[NSString stringWithFormat:@"%@ >= %@", a, ISOTime(start)]];
    }
    if (end != nil) {
      [terms addObject:[NSString stringWithFormat:@"%@ < %@", a, ISOTime(end)]];
    }
    return terms;
  }
  Fail(error, [NSString stringWithFormat:GWLocalized(@"The %@ condition cannot be saved.",
                                                     @"saved search refusal: criterion"),
                                         TitleOf(c)]);
  return nil;
}

#pragma mark - Reading the raw query

/* One comparison of a raw query. */
@interface GWRawTerm : NSObject
@property (nonatomic, copy) NSString *attribute;
@property (nonatomic, copy) NSString *op;
@property (nonatomic, strong) id value; /* NSString, NSNumber, or the $time text */
@property (nonatomic) BOOL isString;
@property (nonatomic) BOOL isTime;
@end

@implementation GWRawTerm
@end

/* The comparisons of a query that is an "and" of them; nil otherwise. */
static NSArray *ParseTerms(NSString *query)
{
  NSMutableArray *terms = [NSMutableArray array];
  NSUInteger length = [query length];
  NSUInteger i = 0;
  NSCharacterSet *space = [NSCharacterSet whitespaceAndNewlineCharacterSet];
  NSCharacterSet *name =
      [NSCharacterSet characterSetWithCharactersInString:
                          @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_:"];
#define SKIP_SPACE()                                                                               \
  while (i < length && [space characterIsMember:[query characterAtIndex:i]]) {                     \
    i++;                                                                                           \
  }
  for (;;) {
    SKIP_SPACE();
    BOOL bracketed = i < length && [query characterAtIndex:i] == '(';
    if (bracketed) {
      i++;
      SKIP_SPACE();
    }
    NSUInteger start = i;
    while (i < length && [name characterIsMember:[query characterAtIndex:i]]) {
      i++;
    }
    if (i == start) {
      return nil;
    }
    GWRawTerm *term = [[GWRawTerm alloc] init];
    term.attribute = [query substringWithRange:NSMakeRange(start, i - start)];
    SKIP_SPACE();
    NSString *op = nil;
    for (NSString *candidate in @[ @"==", @"!=", @">=", @"<=", @"=", @">", @"<" ]) {
      if (i + [candidate length] <= length &&
          [[query substringWithRange:NSMakeRange(i, [candidate length])] isEqual:candidate]) {
        op = [candidate isEqual:@"="] ? @"==" : candidate;
        i += [candidate length];
        break;
      }
    }
    if (op == nil) {
      return nil;
    }
    term.op = op;
    SKIP_SPACE();
    if (i < length && [query characterAtIndex:i] == '"') {
      NSMutableString *value = [NSMutableString string];
      i++;
      while (i < length && [query characterAtIndex:i] != '"') {
        unichar ch = [query characterAtIndex:i];
        if (ch == '\\' && i + 1 < length) {
          i++;
          ch = [query characterAtIndex:i];
        }
        [value appendFormat:@"%C", ch];
        i++;
      }
      if (i >= length) {
        return nil;
      }
      i++;
      /* Modifiers only change case and diacritic handling here. */
      while (i < length && [[NSCharacterSet letterCharacterSet]
                               characterIsMember:[query characterAtIndex:i]]) {
        i++;
      }
      term.value = value;
      term.isString = YES;
    }
    else if (i < length && [query characterAtIndex:i] == '$') {
      start = i;
      while (i < length && [query characterAtIndex:i] != ')' &&
             ![space characterIsMember:[query characterAtIndex:i]]) {
        i++;
      }
      if (i < length && [query characterAtIndex:i] == ')' &&
          [[query substringWithRange:NSMakeRange(start, i - start)] rangeOfString:@"("].location !=
              NSNotFound) {
        i++;
      }
      term.value = [query substringWithRange:NSMakeRange(start, i - start)];
      term.isTime = YES;
    }
    else {
      start = i;
      while (i < length &&
             ([[NSCharacterSet decimalDigitCharacterSet]
                  characterIsMember:[query characterAtIndex:i]] ||
              [query characterAtIndex:i] == '-' || [query characterAtIndex:i] == '.')) {
        i++;
      }
      if (i == start) {
        return nil;
      }
      term.value = @([[query substringWithRange:NSMakeRange(start, i - start)] longLongValue]);
    }
    SKIP_SPACE();
    if (bracketed) {
      if (i >= length || [query characterAtIndex:i] != ')') {
        return nil;
      }
      i++;
      SKIP_SPACE();
    }
    [terms addObject:term];
    if (i >= length) {
      break;
    }
    if (i + 2 <= length && [[query substringWithRange:NSMakeRange(i, 2)] isEqual:@"&&"]) {
      i += 2;
      continue;
    }
    return nil;
  }
#undef SKIP_SPACE
  return terms;
}

static NSDate *ParseISO(NSString *time)
{
  if (![time hasPrefix:@"$time.iso("] || ![time hasSuffix:@")"]) {
    return nil;
  }
  NSString *inner = [time substringWithRange:NSMakeRange(10, [time length] - 11)];
  return [ISOFormatter() dateFromString:inner];
}

/* The number inside "$time.name(-N)", or 0 for "$time.name". */
static BOOL ParseOffset(NSString *time, NSString *function, long *offset)
{
  NSString *prefix = [@"$time." stringByAppendingString:function];
  if ([time isEqual:prefix]) {
    *offset = 0;
    return YES;
  }
  if (![time hasPrefix:[prefix stringByAppendingString:@"("]] || ![time hasSuffix:@")"]) {
    return NO;
  }
  NSString *inner = [time
      substringWithRange:NSMakeRange([prefix length] + 1, [time length] - [prefix length] - 2)];
  *offset = (long)[inner integerValue];
  return YES;
}

static GWSearchRow *TextRow(NSString *criterion, GWRawTerm *term, BOOL nameLike)
{
  if (!term.isString) {
    return nil;
  }
  NSString *v = term.value;
  BOOL lead = [v hasPrefix:@"*"];
  BOOL trail = [v hasSuffix:@"*"] && [v length] > 1;
  NSString *core = [v
      substringWithRange:NSMakeRange(lead ? 1 : 0, [v length] - (lead ? 1 : 0) - (trail ? 1 : 0))];
  if ([core length] == 0 || [core rangeOfString:@"*"].location != NSNotFound) {
    return nil;
  }
  BOOL negated = [term.op isEqual:@"!="];
  if (!negated && ![term.op isEqual:@"=="]) {
    return nil;
  }
  NSString *op = nil;
  if ([criterion isEqual:GWSearchContents]) {
    /* A word prefix or a part: either reads as "includes". */
    op = negated || !trail ? nil : GWSearchIncludes;
  }
  else if ([criterion isEqual:GWSearchTags]) {
    op = negated ? nil : (lead && trail ? GWSearchContains : (!lead && !trail ? GWSearchIs : nil));
  }
  else if (nameLike) {
    if (lead && trail) {
      op = negated ? GWSearchNotContains : GWSearchContains;
    }
    else if (!negated) {
      op = trail ? GWSearchStartsWith : (lead ? GWSearchEndsWith : GWSearchIs);
    }
  }
  return op != nil ? [GWSearchRow rowWithCriterion:criterion operator:op value:core]:nil;
}

static NSString *CriterionOfAttribute(NSString *attribute)
{
  NSDictionary *map = @{
    @"kMDItemFSName" : GWSearchName,
    @"kMDItemDisplayName" : GWSearchName,
    @"kMDItemTextContent" : GWSearchContents,
    @"kMDItemUserTags" : GWSearchTags,
    @"kMDItemFSSize" : GWSearchSize,
    @"kMDItemFSLabel" : GWSearchLabel,
    @"kMDItemContentTypeTree" : GWSearchKind,
    @"kMDItemFSContentChangeDate" : GWSearchDateModified,
    @"kMDItemContentModificationDate" : GWSearchDateModified,
    @"kMDItemFSCreationDate" : GWSearchDateCreated,
    @"kMDItemContentCreationDate" : GWSearchDateCreated
  };
  return [map objectForKey:attribute];
}

@implementation GWSavedSearch

+ (NSString *)rawQueryOfSpec:(GWSearchSpec *)spec error:(NSString **)error
{
  NSArray *rows = [spec effectiveRows];
  if ([rows count] == 0) {
    return Fail(error, GWLocalized(@"There is nothing to search for.", @"saved search refusal"));
  }
  NSMutableArray *terms = [NSMutableArray array];
  for (GWSearchRow *row in rows) {
    NSString *reason = nil;
    NSArray *rowTerms = TermsOfRow(row, &reason);
    if (rowTerms == nil) {
      return Fail(
          error, reason
                     ?: [NSString stringWithFormat:GWLocalized(@"The %@ condition cannot be saved.",
                                                               @"saved search refusal: criterion"),
                                                   TitleOf(row.criterion)]);
    }
    for (NSString *term in rowTerms) {
      [terms addObject:[NSString stringWithFormat:@"(%@)", term]];
    }
  }
  return [terms componentsJoinedByString:@" && "];
}

+ (NSArray *)scopesOfSpec:(GWSearchSpec *)spec
{
  NSString *scope = spec.scope;
  if (scope == nil || [scope isEqual:GWSearchScopeComputer]) {
    return @[ ScopeComputer ];
  }
  if ([[scope stringByStandardizingPath] isEqual:[NSHomeDirectory() stringByStandardizingPath]]) {
    return @[ ScopeHome ];
  }
  return @[ scope ];
}

+ (NSDictionary *)propertyListOfSpec:(GWSearchSpec *)spec error:(NSString **)error
{
  NSString *raw = [self rawQueryOfSpec:spec error:error];
  if (raw == nil) {
    return nil;
  }
  NSArray *scopes = [self scopesOfSpec:spec];
  NSString *folder = [spec.scope isEqual:GWSearchScopeComputer] ? NSHomeDirectory() : spec.scope;
  return @{
    VersionKey : @(GWSavedSearchVersion),
    RawQueryKey : raw,
    RawQueryDictKey : @{
      RawQueryKey : raw,
      ScopesKey : scopes,
      @"FinderFilesOnly" : @YES,
      @"UserFilesOnly" : @YES
    },
    /* Present always: some readers fail without it (S-SRCH-500). */
    CriteriaKey : @{
      @"CurrentFolderPath" : @[ folder ?: NSHomeDirectory() ],
      @"FXScopeArrayOfPaths" : scopes,
      @"FXCriteriaSlices" : @[]
    },
    SpecKey : [spec propertyList]
  };
}

+ (BOOL)writeSpec:(GWSearchSpec *)spec toFile:(NSString *)path error:(NSString **)error
{
  NSDictionary *plist = [self propertyListOfSpec:spec error:error];
  if (plist == nil) {
    return NO;
  }
  NSData *data = [NSPropertyListSerialization dataWithPropertyList:plist
                                                            format:NSPropertyListXMLFormat_v1_0
                                                           options:0
                                                             error:NULL];
  if (data == nil || ![data writeToFile:path atomically:YES]) {
    Fail(error, GWLocalized(@"The file could not be written.", @"saved search refusal"));
    return NO;
  }
  return YES;
}

+ (NSArray *)rowsOfRawQuery:(NSString *)query error:(NSString **)error
{
  NSArray *terms = [query isKindOfClass:[NSString class]] ? ParseTerms(query) : nil;
  if (terms == nil) {
    Fail(error, GWLocalized(@"Its query is more than a list of conditions that must all hold.",
                            @"saved search refusal"));
    return nil;
  }
  NSMutableArray *rows = [NSMutableArray array];
  /* Date bounds by criterion, joined into one row afterwards. */
  NSMutableDictionary *from = [NSMutableDictionary dictionary];
  NSMutableDictionary *until = [NSMutableDictionary dictionary];
  for (GWRawTerm *term in terms) {
    NSString *c = CriterionOfAttribute(term.attribute);
    GWSearchRow *row = nil;
    if ([c isEqual:GWSearchName] || [c isEqual:GWSearchContents] || [c isEqual:GWSearchTags]) {
      row = TextRow(c, term, [c isEqual:GWSearchName]);
    }
    else if ([c isEqual:GWSearchSize] && !term.isString && !term.isTime &&
             ([term.op isEqual:@">"] || [term.op isEqual:@"<"])) {
      row = [GWSearchRow rowWithCriterion:c
                                 operator:[term.op isEqual:@">"] ? GWSearchGreaterThan
                                                                 : GWSearchLessThan
                                    value:term.value];
    }
    else if ([c isEqual:GWSearchLabel] && !term.isString && !term.isTime &&
             ([term.op isEqual:@"=="] || [term.op isEqual:@"!="])) {
      row = [GWSearchRow rowWithCriterion:c
                                 operator:[term.op isEqual:@"=="] ? GWSearchIs : GWSearchIsNot
                                    value:term.value];
    }
    else if ([c isEqual:GWSearchKind] && term.isString &&
             ([term.op isEqual:@"=="] || [term.op isEqual:@"!="])) {
      NSString *kind = [[GWSearchKindContentTypes() allKeysForObject:term.value] firstObject];
      if (kind != nil) {
        row = [GWSearchRow rowWithCriterion:c
                                   operator:[term.op isEqual:@"=="] ? GWSearchIs : GWSearchIsNot
                                      value:kind];
      }
    }
    else if (([c isEqual:GWSearchDateModified] || [c isEqual:GWSearchDateCreated]) && term.isTime) {
      long offset = 0;
      NSDate *date = ParseISO(term.value);
      if ([term.op isEqual:@">="] && ParseOffset(term.value, @"today", &offset) && offset == 0) {
        row = [GWSearchRow rowWithCriterion:c operator:GWSearchToday value:nil];
      }
      else if ([term.op isEqual:@">="] && ParseOffset(term.value, @"now", &offset) && offset < 0) {
        long days = -offset / 86400;
        NSString *code = (days % 7 == 0 && days >= 7)
                             ? [NSString stringWithFormat:@"%ldw", days / 7]
                             : [NSString stringWithFormat:@"%ldd", days];
        if (-offset % 86400 == 0 && [GWSearchSpanCodes() containsObject:code]) {
          row = [GWSearchRow rowWithCriterion:c operator:GWSearchWithin value:code];
        }
      }
      else if ([term.op isEqual:@">="] && ParseOffset(term.value, @"this_month", &offset) &&
               offset < 0) {
        NSString *code = [NSString stringWithFormat:@"%ldm", -offset];
        if ([GWSearchSpanCodes() containsObject:code]) {
          row = [GWSearchRow rowWithCriterion:c operator:GWSearchWithin value:code];
        }
      }
      else if (date != nil && [term.op isEqual:@">="] && [from objectForKey:c] == nil) {
        [from setObject:date forKey:c];
        continue;
      }
      else if (date != nil && [term.op isEqual:@"<"] && [until objectForKey:c] == nil) {
        [until setObject:date forKey:c];
        continue;
      }
    }
    if (row == nil) {
      Fail(error, [NSString stringWithFormat:GWLocalized(@"The condition on %@ cannot be shown.",
                                                         @"saved search refusal: attribute"),
                                             term.attribute]);
      return nil;
    }
    [rows addObject:row];
  }
  for (NSString *c in @[ GWSearchDateModified, GWSearchDateCreated ]) {
    NSDate *start = [from objectForKey:c];
    NSDate *end = [until objectForKey:c];
    if (start != nil && end != nil) {
      [rows addObject:[GWSearchRow rowWithCriterion:c operator:GWSearchExactly value:start]];
    }
    else if (start != nil) {
      /* "After a day" starts when the next day starts. */
      [rows addObject:[GWSearchRow rowWithCriterion:c
                                           operator:GWSearchAfter
                                              value:[start dateByAddingTimeInterval:-43200]]];
    }
    else if (end != nil) {
      [rows addObject:[GWSearchRow rowWithCriterion:c operator:GWSearchBefore value:end]];
    }
  }
  return rows;
}

+ (GWSearchSpec *)specWithPropertyList:(NSDictionary *)plist error:(NSString **)error
{
  if (![plist isKindOfClass:[NSDictionary class]]) {
    return Fail(error, GWLocalized(@"The file is not a saved search.", @"saved search refusal"));
  }
  id version = [plist objectForKey:VersionKey];
  if ([version respondsToSelector:@selector(integerValue)] &&
      [version integerValue] > GWSavedSearchVersion) {
    return Fail(error, GWLocalized(@"The saved search was written by a newer version.",
                                   @"saved search refusal"));
  }
  NSDictionary *stored = [plist objectForKey:SpecKey];
  if ([stored isKindOfClass:[NSDictionary class]]) {
    GWSearchSpec *spec = [GWSearchSpec specWithPropertyList:stored];
    if (spec != nil) {
      return spec;
    }
  }
  NSDictionary *dict = [plist objectForKey:RawQueryDictKey];
  NSString *raw = [plist objectForKey:RawQueryKey];
  if (![raw isKindOfClass:[NSString class]] && [dict isKindOfClass:[NSDictionary class]]) {
    raw = [dict objectForKey:RawQueryKey];
  }
  NSArray *scopes = [dict isKindOfClass:[NSDictionary class]] ? [dict objectForKey:ScopesKey] : nil;
  if (![raw isKindOfClass:[NSString class]]) {
    return Fail(error, GWLocalized(@"The file is not a saved search.", @"saved search refusal"));
  }
  GWSearchSpec *spec = [[GWSearchSpec alloc] init];
  /* S-SRCH-502: the computer, the home folder or one folder. */
  if ([scopes isKindOfClass:[NSArray class]] && [scopes count] > 1) {
    return Fail(error, GWLocalized(@"It searches more than one place.", @"saved search refusal"));
  }
  NSString *scope = [scopes isKindOfClass:[NSArray class]] ? [scopes firstObject] : nil;
  if (scope == nil || [scope isEqual:ScopeComputer] ||
      [scope isEqual:@"kMDQueryScopeComputerIndexed"]) {
    spec.scope = GWSearchScopeComputer;
  }
  else if ([scope isEqual:ScopeHome] || [scope isEqual:@"kMDQueryScopeHomeIndexed"]) {
    spec.scope = NSHomeDirectory();
  }
  else if ([scope isKindOfClass:[NSString class]] && [scope isAbsolutePath]) {
    spec.scope = scope;
  }
  else {
    return Fail(
        error, GWLocalized(@"It searches a place that is not supported.", @"saved search refusal"));
  }
  NSArray *rows = [self rowsOfRawQuery:raw error:error];
  if (rows == nil) {
    return nil;
  }
  /* A lone name or contents row becomes the field's text (S-SRCH-504). */
  NSMutableArray *rest = [rows mutableCopy];
  for (GWSearchRow *row in rows) {
    BOOL name = [row.criterion isEqual:GWSearchName] && [row.op isEqual:GWSearchContains];
    BOOL contents = [row.criterion isEqual:GWSearchContents];
    if (name || contents) {
      spec.text = row.value;
      spec.match = name ? GWSearchMatchName : GWSearchMatchContents;
      [rest removeObjectIdenticalTo:row];
      break;
    }
  }
  spec.rows = rest;
  return spec;
}

+ (NSString *)openFolderForSpec:(GWSearchSpec *)spec
{
  BOOL isFolder = NO;
  if ([spec.scope isEqualToString:GWSearchScopeComputer] ||
      ![[NSFileManager defaultManager] fileExistsAtPath:spec.scope isDirectory:&isFolder] ||
      !isFolder) {
    return NSHomeDirectory();
  }
  return spec.scope;
}

+ (NSString *)titleOfFile:(NSString *)path
{
  return [[path lastPathComponent] stringByDeletingPathExtension];
}

+ (GWSearchSpec *)specWithContentsOfFile:(NSString *)path error:(NSString **)error
{
  NSData *data = [NSData dataWithContentsOfFile:path];
  id plist = data != nil ? [NSPropertyListSerialization propertyListWithData:data
                                                                     options:NSPropertyListImmutable
                                                                      format:NULL
                                                                       error:NULL]
                         : nil;
  return [self specWithPropertyList:plist error:error];
}

#pragma mark Live search folders (S-SRCH-506)

/* The Name row of the old name module; nil when it has none here. */
static GWSearchRow *LiveNameRow(NSDictionary *module)
{
  NSArray *operators =
      @[ GWSearchContains, GWSearchIs, GWSearchNotContains, GWSearchStartsWith, GWSearchEndsWith ];
  id what = [module objectForKey:@"what"];
  id how = [module objectForKey:@"how"];
  /* A search here never tells case apart. */
  if (![what isKindOfClass:[NSString class]] || ![how respondsToSelector:@selector(integerValue)] ||
      ![[module objectForKey:@"caseInsensitive"] boolValue]) {
    return nil;
  }
  NSInteger index = [how integerValue];
  if (index < 0 || index >= (NSInteger)[operators count]) {
    return nil;
  }
  return [GWSearchRow rowWithCriterion:GWSearchName
                              operator:[operators objectAtIndex:index]
                                 value:what];
}

static GWSearchRow *LiveContentsRow(NSDictionary *module)
{
  id what = [module objectForKey:@"what"];
  if (![what isKindOfClass:[NSString class]]) {
    return nil;
  }
  return [GWSearchRow rowWithCriterion:GWSearchContents operator:GWSearchContains value:what];
}

+ (GWSearchSpec *)specWithLiveSearchFolderInfo:(NSDictionary *)info error:(NSString **)error
{
  NSString *reason = nil;
  NSArray *paths =
      [info isKindOfClass:[NSDictionary class]] ? [info objectForKey:@"searchpaths"] : nil;
  NSDictionary *criteria =
      [info isKindOfClass:[NSDictionary class]] ? [info objectForKey:@"criteria"] : nil;
  id recursion = [info isKindOfClass:[NSDictionary class]] ? [info objectForKey:@"recursion"] : nil;
  NSMutableArray *rows = [NSMutableArray array];
  if (![paths isKindOfClass:[NSArray class]] || [paths count] != 1 ||
      ![[paths firstObject] isKindOfClass:[NSString class]]) {
    reason = @"it does not search exactly one folder";
  }
  else if (recursion != nil && ![recursion boolValue]) {
    reason = @"it does not search the folders inside";
  }
  else if (![criteria isKindOfClass:[NSDictionary class]] || [criteria count] == 0) {
    reason = @"it has no criteria";
  }
  /* Sorted, so the rows come out the same on every run. */
  for (NSString *name in [[criteria allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
    if (reason != nil) {
      break;
    }
    NSDictionary *module = [criteria objectForKey:name];
    GWSearchRow *row = nil;
    if ([module isKindOfClass:[NSDictionary class]] && [name isEqual:@"FModuleName"]) {
      row = LiveNameRow(module);
    }
    else if ([module isKindOfClass:[NSDictionary class]] && [name isEqual:@"FModuleContents"]) {
      row = LiveContentsRow(module);
    }
    if (row == nil) {
      reason = [NSString stringWithFormat:@"a saved search cannot hold its %@ criterion", name];
    }
    else {
      [rows addObject:row];
    }
  }
  if (reason != nil) {
    if (error != NULL) {
      *error = reason;
    }
    return nil;
  }
  GWSearchSpec *spec = [[GWSearchSpec alloc] init];
  spec.scope = [paths firstObject];
  spec.text = @"";
  spec.rows = rows;
  return spec;
}

+ (NSArray *)convertLiveSearchFolders:(NSArray *)paths intoFolder:(NSString *)folder
{
  NSFileManager *files = [NSFileManager defaultManager];
  NSMutableArray *written = [NSMutableArray array];
  for (NSString *lsf in paths) {
    if (![lsf isKindOfClass:[NSString class]]) {
      continue;
    }
    NSString *reason = nil;
    NSDictionary *info = [NSDictionary
        dictionaryWithContentsOfFile:[lsf stringByAppendingPathComponent:@"lsf.info"]];
    GWSearchSpec *spec = info != nil ? [self specWithLiveSearchFolderInfo:info error:&reason] : nil;
    NSString *name = [[lsf lastPathComponent] stringByDeletingPathExtension];
    NSString *target = [[folder stringByAppendingPathComponent:name]
        stringByAppendingPathExtension:@"savedSearch"];
    for (NSUInteger n = 2; [files fileExistsAtPath:target]; n++) {
      target = [[folder stringByAppendingPathComponent:[NSString stringWithFormat:@"%@ %lu", name,
                                                                                  (unsigned long)n]]
          stringByAppendingPathExtension:@"savedSearch"];
    }
    if (spec == nil || ![self writeSpec:spec toFile:target error:&reason]) {
      NSLog(@"The live search folder %@ is left as it is: %@", lsf,
            reason ?: @"its lsf.info cannot be read");
      continue;
    }
    [written addObject:target];
  }
  return written;
}

@end
