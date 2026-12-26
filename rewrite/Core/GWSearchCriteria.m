/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWSearchCriteria.h"
#import "GWLocalization.h"

NSString *const GWSearchKind = @"kind";
NSString *const GWSearchDateModified = @"dateModified";
NSString *const GWSearchDateCreated = @"dateCreated";
NSString *const GWSearchName = @"name";
NSString *const GWSearchSize = @"size";
NSString *const GWSearchContents = @"contents";
NSString *const GWSearchLabel = @"label";
NSString *const GWSearchTags = @"tags";
NSString *const GWSearchOwner = @"owner";
NSString *const GWSearchPermissions = @"permissions";
NSString *const GWSearchAnnotations = @"annotations";

NSString *const GWSearchContains = @"contains";
NSString *const GWSearchNotContains = @"notContains";
NSString *const GWSearchStartsWith = @"startsWith";
NSString *const GWSearchEndsWith = @"endsWith";
NSString *const GWSearchIs = @"is";
NSString *const GWSearchIsNot = @"isNot";
NSString *const GWSearchGreaterThan = @"greaterThan";
NSString *const GWSearchLessThan = @"lessThan";
NSString *const GWSearchToday = @"today";
NSString *const GWSearchWithin = @"within";
NSString *const GWSearchBefore = @"before";
NSString *const GWSearchAfter = @"after";
NSString *const GWSearchExactly = @"exactly";
NSString *const GWSearchIncludes = @"includes";
NSString *const GWSearchContainsAny = @"containsAny";
NSString *const GWSearchContainsAll = @"containsAll";
NSString *const GWSearchWithExactly = @"withExactly";
NSString *const GWSearchWithout = @"without";

NSString *const GWSearchScopeComputer = @"computer";

#pragma mark - Match control

/* Segment order on screen: Contents, then File Name (S-SRCH-012). */
NSArray *GWSearchMatchSegmentTitles(void)
{
  return @[
    GWLocalizedNoop(@"Contents", @"search: match segment"),
    GWLocalizedNoop(@"File Name", @"search: match segment")
  ];
}

GWSearchMatch GWSearchMatchForSegment(NSInteger segment)
{
  return segment == 0 ? GWSearchMatchContents : GWSearchMatchName;
}

NSInteger GWSearchSegmentForMatch(GWSearchMatch match)
{
  return match == GWSearchMatchContents ? 0 : 1;
}

#pragma mark - Table

/* The kind groups behind image, movie, music and document (S-SRCH-110). */
static NSDictionary *KindGroups(void)
{
  static NSDictionary *groups;
  if (groups == nil) {
    groups = @{
      @"image" : @[
        @"png", @"jpg", @"jpeg", @"gif", @"tif", @"tiff", @"bmp", @"xpm", @"ico", @"svg", @"webp",
        @"heic", @"pnm", @"ppm", @"pgm", @"pbm", @"tga", @"psd"
      ],
      @"movie" : @[
        @"mov", @"mp4", @"m4v", @"avi", @"mkv", @"mpg", @"mpeg", @"webm", @"ogv", @"wmv", @"flv",
        @"3gp"
      ],
      @"music" : @[
        @"mp3", @"m4a", @"aac", @"wav", @"aif", @"aiff", @"flac", @"ogg", @"oga", @"opus", @"wma",
        @"mid", @"midi"
      ],
      @"document" : @[
        @"txt",  @"text", @"rtf", @"rtfd", @"pdf",   @"ps",      @"doc",  @"docx",
        @"odt",  @"ods",  @"odp", @"xls",  @"xlsx",  @"ppt",     @"pptx", @"md",
        @"html", @"htm",  @"csv", @"tex",  @"pages", @"numbers", @"key",  @"epub"
      ]
    };
  }
  return groups;
}

NSString *GWSearchKindOfExtension(NSString *extension)
{
  NSString *lower = [extension lowercaseString];
  if ([lower length] == 0) {
    return @"file";
  }
  for (NSString *kind in @[ @"image", @"movie", @"music", @"document" ]) {
    if ([[KindGroups() objectForKey:kind] containsObject:lower]) {
      return kind;
    }
  }
  if ([lower isEqualToString:@"app"]) {
    return @"application";
  }
  return @"file";
}

NSArray *GWSearchSpanCodes(void)
{
  return @[ @"1d", @"2d", @"3d", @"1w", @"2w", @"3w", @"1m", @"2m", @"3m", @"6m" ];
}

NSArray *GWSearchSpanTitles(void)
{
  return @[
    GWLocalizedNoop(@"the last day", @"search: within the last"),
    GWLocalizedNoop(@"the last 2 days", @"search: within the last"),
    GWLocalizedNoop(@"the last 3 days", @"search: within the last"),
    GWLocalizedNoop(@"the last week", @"search: within the last"),
    GWLocalizedNoop(@"the last 2 weeks", @"search: within the last"),
    GWLocalizedNoop(@"the last 3 weeks", @"search: within the last"),
    GWLocalizedNoop(@"the last month", @"search: within the last"),
    GWLocalizedNoop(@"the last 2 months", @"search: within the last"),
    GWLocalizedNoop(@"the last 3 months", @"search: within the last"),
    GWLocalizedNoop(@"the last 6 months", @"search: within the last")
  ];
}

@interface GWSearchCriterion ()
@property (nonatomic, readwrite, copy) NSString *identifier;
@property (nonatomic, readwrite, copy) NSString *title;
@property (nonatomic, readwrite, copy) NSString *attribute;
@property (nonatomic, readwrite, copy) NSArray *operators;
@property (nonatomic, readwrite, copy) NSArray *operatorTitles;
@property (nonatomic, readwrite) GWSearchValueType valueType;
@property (nonatomic, readwrite, copy) NSArray *choices;
@property (nonatomic, readwrite, copy) NSArray *choiceTitles;
@property (nonatomic, readwrite) GWSearchCost cost;
@property (nonatomic, readwrite) GWSearchBackends backends;
@end

@implementation GWSearchCriterion

static GWSearchCriterion *Row(NSString *identifier, NSString *title, NSString *attribute,
                              NSArray *operators, NSArray *operatorTitles, GWSearchValueType type,
                              GWSearchCost cost, GWSearchBackends backends)
{
  GWSearchCriterion *c = [[GWSearchCriterion alloc] init];
  c.identifier = identifier;
  c.title = title;
  c.attribute = attribute;
  c.operators = operators;
  c.operatorTitles = operatorTitles;
  c.valueType = type;
  c.cost = cost;
  c.backends = backends;
  return c;
}

/* The permission choices this system can test, by their stable numbers
 * (S-SRCH-115).  File flags exist where struct stat carries them. */
static void PermissionChoices(NSArray **ids, NSArray **titles)
{
  NSMutableArray *i = [NSMutableArray arrayWithArray:@[ @1, @2, @3 ]];
  NSMutableArray *t = [NSMutableArray arrayWithArray:@[
    GWLocalizedNoop(@"is world-writable", @"search: permissions choice"),
    GWLocalizedNoop(@"is setuid or setgid", @"search: permissions choice"),
    GWLocalizedNoop(@"is executable by everyone", @"search: permissions choice")
  ]];
#if defined(__FreeBSD__) || defined(__OpenBSD__) || defined(__NetBSD__) || defined(__DragonFly__)
  [i addObject:@4];
  [t addObject:GWLocalizedNoop(@"has file flags set", @"search: permissions choice")];
#endif
  *ids = i;
  *titles = t;
}

+ (NSArray *)allCriteria
{
  static NSArray *table;
  if (table != nil) {
    return table;
  }
  const GWSearchBackends both = GWSearchBackendWalker | GWSearchBackendIndex;
  const GWSearchBackends walker = GWSearchBackendWalker;
  NSArray *textOps =
      @[ GWSearchContains, GWSearchNotContains, GWSearchStartsWith, GWSearchEndsWith, GWSearchIs ];
  NSArray *textTitles = @[
    GWLocalizedNoop(@"contains", @"search: operator"),
    GWLocalizedNoop(@"does not contain", @"search: operator"),
    GWLocalizedNoop(@"starts with", @"search: operator"),
    GWLocalizedNoop(@"ends with", @"search: operator"), GWLocalizedNoop(@"is", @"search: operator")
  ];
  NSArray *dateOps =
      @[ GWSearchToday, GWSearchWithin, GWSearchBefore, GWSearchAfter, GWSearchExactly ];
  NSArray *dateTitles = @[
    GWLocalizedNoop(@"is today", @"search: operator"),
    GWLocalizedNoop(@"is within", @"search: operator"),
    GWLocalizedNoop(@"is before", @"search: operator"),
    GWLocalizedNoop(@"is after", @"search: operator"),
    GWLocalizedNoop(@"is exactly", @"search: operator")
  ];

  GWSearchCriterion *kind = Row(GWSearchKind, GWLocalizedNoop(@"Kind", @"search: criterion"),
                                @"kMDItemContentTypeTree", @[ GWSearchIs, GWSearchIsNot ],
                                @[
                                  GWLocalizedNoop(@"is", @"search: operator"),
                                  GWLocalizedNoop(@"is not", @"search: operator")
                                ],
                                GWSearchValueChoice, GWSearchCostListing, both);
  kind.choices = @[
    @"file", @"folder", @"tool", @"link", @"application", @"image", @"movie", @"music", @"document"
  ];
  kind.choiceTitles = @[
    GWLocalizedNoop(@"Plain File", @"search: kind"), GWLocalizedNoop(@"Folder", @"search: kind"),
    GWLocalizedNoop(@"Tool", @"search: kind"), GWLocalizedNoop(@"Symbolic Link", @"search: kind"),
    GWLocalizedNoop(@"Application", @"search: kind"), GWLocalizedNoop(@"Image", @"search: kind"),
    GWLocalizedNoop(@"Movie", @"search: kind"), GWLocalizedNoop(@"Music", @"search: kind"),
    GWLocalizedNoop(@"Document", @"search: kind")
  ];
  GWSearchCriterion *modified =
      Row(GWSearchDateModified, GWLocalizedNoop(@"Date Modified", @"search: criterion"),
          @"kMDItemFSContentChangeDate", dateOps, dateTitles, GWSearchValueDate,
          GWSearchCostListing, both);
  GWSearchCriterion *created = Row(
      GWSearchDateCreated, GWLocalizedNoop(@"Date Created", @"search: criterion"),
      @"kMDItemFSCreationDate", dateOps, dateTitles, GWSearchValueDate, GWSearchCostListing, both);
  GWSearchCriterion *name =
      Row(GWSearchName, GWLocalizedNoop(@"Name", @"search: criterion"), @"kMDItemFSName", textOps,
          textTitles, GWSearchValueText, GWSearchCostListing, both);
  GWSearchCriterion *size = Row(GWSearchSize, GWLocalizedNoop(@"Size", @"search: criterion"),
                                @"kMDItemFSSize", @[ GWSearchGreaterThan, GWSearchLessThan ],
                                @[
                                  GWLocalizedNoop(@"is greater than", @"search: operator"),
                                  GWLocalizedNoop(@"is less than", @"search: operator")
                                ],
                                GWSearchValueSize, GWSearchCostListing, both);
  GWSearchCriterion *contents = Row(
      GWSearchContents, GWLocalizedNoop(@"Contents", @"search: criterion"), @"kMDItemTextContent",
      @[ GWSearchIncludes ], @[ GWLocalizedNoop(@"includes", @"search: operator") ],
      GWSearchValueText, GWSearchCostContents, both);
  GWSearchCriterion *label = Row(GWSearchLabel, GWLocalizedNoop(@"Label", @"search: criterion"),
                                 @"kMDItemFSLabel", @[ GWSearchIs, GWSearchIsNot ],
                                 @[
                                   GWLocalizedNoop(@"is", @"search: operator"),
                                   GWLocalizedNoop(@"is not", @"search: operator")
                                 ],
                                 GWSearchValueChoice, GWSearchCostMetadata, both);
  /* Label numbers as the finder info stores them, in the order the labels are shown (S-SRCH-113).
   */
  label.choices = @[ @0, @6, @7, @5, @2, @4, @3, @1 ];
  label.choiceTitles = @[
    GWLocalizedNoop(@"None", @"label color"), GWLocalizedNoop(@"Red", @"label color"),
    GWLocalizedNoop(@"Orange", @"label color"), GWLocalizedNoop(@"Yellow", @"label color"),
    GWLocalizedNoop(@"Green", @"label color"), GWLocalizedNoop(@"Blue", @"label color"),
    GWLocalizedNoop(@"Purple", @"label color"), GWLocalizedNoop(@"Gray", @"label color")
  ];
  /* No "is not": a file with several tags would match through another tag
   * (S-SRCH-113). */
  GWSearchCriterion *tags = Row(GWSearchTags, GWLocalizedNoop(@"Tags", @"search: criterion"),
                                @"kMDItemUserTags", @[ GWSearchIs, GWSearchContains ],
                                @[
                                  GWLocalizedNoop(@"is", @"search: operator"),
                                  GWLocalizedNoop(@"contains", @"search: operator")
                                ],
                                GWSearchValueText, GWSearchCostMetadata, both);
  GWSearchCriterion *owner = Row(GWSearchOwner, GWLocalizedNoop(@"Owner", @"search: criterion"),
                                 @"kMDItemFSOwnerUserID", @[ GWSearchIs, GWSearchIsNot ],
                                 @[
                                   GWLocalizedNoop(@"is", @"search: operator"),
                                   GWLocalizedNoop(@"is not", @"search: operator")
                                 ],
                                 GWSearchValueText, GWSearchCostListing, walker);
  GWSearchCriterion *permissions =
      Row(GWSearchPermissions, GWLocalizedNoop(@"Permissions", @"search: criterion"), @"",
          @[ GWSearchIs ], @[ GWLocalizedNoop(@"is", @"search: operator") ], GWSearchValueChoice,
          GWSearchCostListing, walker);
  NSArray *ids, *titles;
  PermissionChoices(&ids, &titles);
  permissions.choices = ids;
  permissions.choiceTitles = titles;
  GWSearchCriterion *annotations =
      Row(GWSearchAnnotations, GWLocalizedNoop(@"Annotations", @"search: criterion"),
          @"kMDItemFinderComment",
          @[ GWSearchContainsAny, GWSearchContainsAll, GWSearchWithExactly, GWSearchWithout ],
          @[
            GWLocalizedNoop(@"contains one of", @"search: operator"),
            GWLocalizedNoop(@"contains all of", @"search: operator"),
            GWLocalizedNoop(@"with exactly", @"search: operator"),
            GWLocalizedNoop(@"without one of", @"search: operator")
          ],
          GWSearchValueText, GWSearchCostMetadata, walker);
  table =
      @[ kind, modified, created, name, size, contents, label, tags, owner, permissions, annotations ];
  return table;
}

+ (instancetype)criterionWithIdentifier:(NSString *)identifier
{
  for (GWSearchCriterion *c in [self allCriteria]) {
    if ([c.identifier isEqualToString:identifier]) {
      return c;
    }
  }
  return nil;
}

- (GWSearchValueType)valueTypeForOperator:(NSString *)op
{
  if ([op isEqualToString:GWSearchToday]) {
    return GWSearchValueNone;
  }
  return _valueType;
}

@end

#pragma mark - Rows

@implementation GWSearchRow

+ (instancetype)rowWithCriterion:(NSString *)identifier operator:(NSString *)op value:(id)value
{
  GWSearchRow *row = [[self alloc] init];
  row.criterion = identifier;
  row.op = op;
  row.value = value;
  return row;
}

- (id)copyWithZone:(NSZone *)zone
{
  return [GWSearchRow rowWithCriterion:_criterion operator:_op value:_value];
}

- (BOOL)isEqual:(id)other
{
  if (![other isKindOfClass:[GWSearchRow class]]) {
    return NO;
  }
  GWSearchRow *row = other;
  return [_criterion isEqual:row.criterion] && [_op isEqual:row.op] &&
         (_value == row.value || [_value isEqual:row.value]);
}

- (NSUInteger)hash
{
  return [_criterion hash] ^ [_op hash];
}

- (BOOL)isEmpty
{
  GWSearchCriterion *c = [GWSearchCriterion criterionWithIdentifier:_criterion];
  if (c == nil || ![c.operators containsObject:_op]) {
    return YES;
  }
  switch ([c valueTypeForOperator:_op]) {
    case GWSearchValueNone:
      return NO;
    case GWSearchValueText:
      return ![_value isKindOfClass:[NSString class]] ||
             [[_value stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]
                 length] == 0;
    default:
      return _value == nil;
  }
}

- (NSDictionary *)propertyList
{
  NSMutableDictionary *d = [NSMutableDictionary dictionary];
  [d setObject:_criterion ?: @"" forKey:@"criterion"];
  [d setObject:_op ?: @"" forKey:@"how"];
  if (_value != nil) {
    [d setObject:_value forKey:@"what"];
  }
  return d;
}

+ (instancetype)rowWithPropertyList:(NSDictionary *)plist
{
  if (![plist isKindOfClass:[NSDictionary class]]) {
    return nil;
  }
  NSString *criterion = [plist objectForKey:@"criterion"];
  NSString *op = [plist objectForKey:@"how"];
  if (![criterion isKindOfClass:[NSString class]] || ![op isKindOfClass:[NSString class]]) {
    return nil;
  }
  return [self rowWithCriterion:criterion operator:op value:[plist objectForKey:@"what"]];
}

@end

#pragma mark - Dates

BOOL GWSearchDateRange(GWSearchRow *row, NSDate *now, NSDate **start, NSDate **end)
{
  NSCalendar *calendar = [NSCalendar currentCalendar];
  NSDateComponents *dayParts =
      [calendar components:NSYearCalendarUnit | NSMonthCalendarUnit | NSDayCalendarUnit
                  fromDate:now];
  NSDate *today = [calendar dateFromComponents:dayParts];
  *start = nil;
  *end = nil;
  if ([row.op isEqualToString:GWSearchToday]) {
    *start = today;
    *end = nil;
    return YES;
  }
  if ([row.op isEqualToString:GWSearchWithin]) {
    NSString *code = row.value;
    if (![code isKindOfClass:[NSString class]] || [code length] < 2) {
      return NO;
    }
    NSInteger count = [[code substringToIndex:[code length] - 1] integerValue];
    unichar unit = [code characterAtIndex:[code length] - 1];
    NSDateComponents *back = [[NSDateComponents alloc] init];
    /* Counted on the calendar, so a day with a clock shift is still one day. */
    if (unit == 'd') {
      [back setDay:-count];
    }
    else if (unit == 'w') {
      [back setDay:-7 * count];
    }
    else if (unit == 'm') {
      [back setMonth:-count];
    }
    else {
      return NO;
    }
    *start = [calendar dateByAddingComponents:back toDate:now options:0];
    return YES;
  }
  NSDate *date = row.value;
  if (![date isKindOfClass:[NSDate class]]) {
    return NO;
  }
  NSDateComponents *parts =
      [calendar components:NSYearCalendarUnit | NSMonthCalendarUnit | NSDayCalendarUnit
                  fromDate:date];
  NSDate *dayStart = [calendar dateFromComponents:parts];
  NSDateComponents *one = [[NSDateComponents alloc] init];
  [one setDay:1];
  NSDate *dayEnd = [calendar dateByAddingComponents:one toDate:dayStart options:0];
  if ([row.op isEqualToString:GWSearchBefore]) {
    *end = dayStart;
  }
  else if ([row.op isEqualToString:GWSearchAfter]) {
    *start = dayEnd;
  }
  else if ([row.op isEqualToString:GWSearchExactly]) {
    *start = dayStart;
    *end = dayEnd;
  }
  else {
    return NO;
  }
  return YES;
}

#pragma mark - Spec

@implementation GWSearchSpec

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _scope = GWSearchScopeComputer;
    _text = @"";
    _match = GWSearchMatchName;
    _rows = @[];
    /* The kernel's views: some never end and none holds user files. */
    _excludedPaths = @[ @"/proc", @"/dev", @"/run", @"/sys" ];
  }
  return self;
}

- (id)copyWithZone:(NSZone *)zone
{
  return [GWSearchSpec specWithPropertyList:[self propertyList]];
}

- (NSArray *)roots
{
  if ([_scope isEqualToString:GWSearchScopeComputer]) {
    return @[ @"/" ];
  }
  return @[ _scope ];
}

- (NSArray *)effectiveRows
{
  NSMutableArray *rows = [NSMutableArray array];
  NSMutableSet *used = [NSMutableSet set];
  for (GWSearchRow *row in _rows) {
    if (![row isEmpty]) {
      [rows addObject:row];
      [used addObject:row.criterion];
    }
  }
  NSString *text =
      [_text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  if ([text length] > 0) {
    NSString *criterion = _match == GWSearchMatchContents ? GWSearchContents : GWSearchName;
    NSString *op = _match == GWSearchMatchContents ? GWSearchIncludes : GWSearchContains;
    /* One criterion can be asked only once; a row of it wins (S-SRCH-102). */
    if (![used containsObject:criterion]) {
      [rows addObject:[GWSearchRow rowWithCriterion:criterion operator:op value:text]];
    }
  }
  return rows;
}

- (BOOL)hasSomethingToFind
{
  return [[self effectiveRows] count] > 0;
}

- (GWSearchBackends)backends
{
  GWSearchBackends result = GWSearchBackendWalker | GWSearchBackendIndex;
  for (GWSearchRow *row in [self effectiveRows]) {
    result &= [GWSearchCriterion criterionWithIdentifier:row.criterion].backends;
  }
  return result;
}

static NSPredicate *Compare(NSString *attribute, NSPredicateOperatorType type, id value,
                            NSComparisonPredicateOptions options)
{
  return [NSComparisonPredicate
      predicateWithLeftExpression:[NSExpression expressionForKeyPath:attribute]
                  rightExpression:[NSExpression expressionForConstantValue:value]
                         modifier:NSDirectPredicateModifier
                             type:type
                          options:options];
}

NSDictionary *GWSearchKindContentTypes(void)
{
  return @{
    @"folder" : @"public.folder",
    @"application" : @"com.apple.application",
    @"image" : @"public.image",
    @"movie" : @"public.movie",
    @"music" : @"public.audio",
    @"document" : @"public.content"
  };
}

static NSPredicate *PredicateForRow(GWSearchRow *row, NSDate *now)
{
  GWSearchCriterion *c = [GWSearchCriterion criterionWithIdentifier:row.criterion];
  NSString *a = c.attribute;
  const NSComparisonPredicateOptions ci = NSCaseInsensitivePredicateOption;
  if (c.valueType == GWSearchValueText && [a length] > 0) {
    NSString *text = row.value;
    if ([row.op isEqualToString:GWSearchContains] || [row.op isEqualToString:GWSearchIncludes]) {
      return Compare(a, NSContainsPredicateOperatorType, text, ci);
    }
    if ([row.op isEqualToString:GWSearchNotContains]) {
      return [NSCompoundPredicate
          notPredicateWithSubpredicate:Compare(a, NSContainsPredicateOperatorType, text, ci)];
    }
    if ([row.op isEqualToString:GWSearchStartsWith]) {
      return Compare(a, NSBeginsWithPredicateOperatorType, text, ci);
    }
    if ([row.op isEqualToString:GWSearchEndsWith]) {
      return Compare(a, NSEndsWithPredicateOperatorType, text, ci);
    }
    if ([row.op isEqualToString:GWSearchIs]) {
      return Compare(a, NSEqualToPredicateOperatorType, text, ci);
    }
    if ([row.op isEqualToString:GWSearchIsNot]) {
      return Compare(a, NSNotEqualToPredicateOperatorType, text, ci);
    }
    return nil;
  }
  if (c.valueType == GWSearchValueSize) {
    BOOL greater = [row.op isEqualToString:GWSearchGreaterThan];
    return Compare(a,
                   greater ? NSGreaterThanPredicateOperatorType : NSLessThanPredicateOperatorType,
                   row.value, 0);
  }
  if (c.valueType == GWSearchValueDate) {
    NSDate *start, *end;
    if (!GWSearchDateRange(row, now, &start, &end)) {
      return nil;
    }
    NSMutableArray *parts = [NSMutableArray array];
    if (start != nil) {
      [parts addObject:Compare(a, NSGreaterThanOrEqualToPredicateOperatorType, start, 0)];
    }
    if (end != nil) {
      [parts addObject:Compare(a, NSLessThanPredicateOperatorType, end, 0)];
    }
    return [NSCompoundPredicate andPredicateWithSubpredicates:parts];
  }
  if (c.valueType == GWSearchValueChoice && [a length] > 0) {
    /* A kind compares its content type, as the saved form does. */
    id value = [GWSearchKindContentTypes() objectForKey:row.value] ?: row.value;
    NSPredicate *p = Compare(a, NSEqualToPredicateOperatorType, value, 0);
    return [row.op isEqualToString:GWSearchIsNot]
               ? [NSCompoundPredicate notPredicateWithSubpredicate:p]
               : p;
  }
  return nil;
}

- (NSPredicate *)predicateAtDate:(NSDate *)now
{
  NSMutableArray *parts = [NSMutableArray array];
  for (GWSearchRow *row in [self effectiveRows]) {
    NSPredicate *p = PredicateForRow(row, now);
    if (p != nil) {
      [parts addObject:p];
    }
  }
  if ([parts count] == 0) {
    return [NSPredicate predicateWithValue:NO];
  }
  return [parts count] == 1 ? [parts firstObject]
                            : [NSCompoundPredicate andPredicateWithSubpredicates:parts];
}

- (NSDictionary *)propertyList
{
  NSMutableArray *rows = [NSMutableArray array];
  for (GWSearchRow *row in _rows) {
    [rows addObject:[row propertyList]];
  }
  return @{
    @"scope" : _scope ?: GWSearchScopeComputer,
    @"text" : _text ?: @"",
    @"match" : @(_match),
    @"rows" : rows,
    @"excluded" : _excludedPaths,
    @"hidesDotFiles" : @(_hidesDotFiles)
  };
}

+ (instancetype)specWithPropertyList:(NSDictionary *)plist
{
  if (![plist isKindOfClass:[NSDictionary class]]) {
    return nil;
  }
  GWSearchSpec *spec = [[GWSearchSpec alloc] init];
  NSString *scope = [plist objectForKey:@"scope"];
  if ([scope isKindOfClass:[NSString class]] && [scope length] > 0) {
    spec.scope = scope;
  }
  NSString *text = [plist objectForKey:@"text"];
  spec.text = [text isKindOfClass:[NSString class]] ? text : @"";
  spec.match = [[plist objectForKey:@"match"] integerValue] == GWSearchMatchContents
                   ? GWSearchMatchContents
                   : GWSearchMatchName;
  NSMutableArray *rows = [NSMutableArray array];
  id stored = [plist objectForKey:@"rows"];
  if ([stored isKindOfClass:[NSArray class]]) {
    for (NSDictionary *d in stored) {
      GWSearchRow *row = [GWSearchRow rowWithPropertyList:d];
      if (row != nil) {
        [rows addObject:row];
      }
    }
  }
  spec.rows = rows;
  NSArray *excluded = [plist objectForKey:@"excluded"];
  if ([excluded isKindOfClass:[NSArray class]]) {
    spec->_excludedPaths = [excluded copy];
  }
  spec.hidesDotFiles = [[plist objectForKey:@"hidesDotFiles"] boolValue];
  return spec;
}

@end
