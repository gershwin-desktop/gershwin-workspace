/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Rules of the search model that need no window (Search.md 1.2 to 1.7):
 * the criteria table, the walker's tests one criterion at a time, dates on
 * the calendar, the saved forms and the query object's shape. */

#import "CoreTestSupport.h"
#import "GWDSStore.h"
#import "GWMetadataQuery.h"
#import "GWSavedSearch.h"
#import "GWSearchCriteria.h"
#import "GWSearchMatcher.h"
#import "Testing.h"
#import <Foundation/Foundation.h>
#include <pwd.h>
#include <sys/stat.h>
#include <unistd.h>

static NSArray *WalkAt(GWSearchSpec *spec, NSDate *now)
{
  NSMutableArray *found = [NSMutableArray array];
  GWSearchMatcher *matcher = [[GWSearchMatcher alloc] initWithSpec:spec date:now];
  [matcher walkWithHandler:^BOOL(NSString *path) {
    [found addObject:[path lastPathComponent]];
    return YES;
  }];
  return [found sortedArrayUsingSelector:@selector(compare:)];
}

static NSArray *Walk(GWSearchSpec *spec)
{
  return WalkAt(spec, [NSDate date]);
}

/* A search of folder with the given rows and no field text. */
static GWSearchSpec *RowsSpec(NSString *folder, NSArray *rows)
{
  GWSearchSpec *spec = [[GWSearchSpec alloc] init];
  spec.scope = folder;
  spec.text = @"";
  spec.rows = rows;
  return spec;
}

static GWSearchRow *R(NSString *criterion, NSString *op, id value)
{
  return [GWSearchRow rowWithCriterion:criterion operator:op value:value];
}

static NSDate *LocalDay(NSInteger year, NSInteger month, NSInteger day, NSInteger hour)
{
  NSDateComponents *parts = [[NSDateComponents alloc] init];
  [parts setYear:year];
  [parts setMonth:month];
  [parts setDay:day];
  [parts setHour:hour];
  return [[NSCalendar currentCalendar] dateFromComponents:parts];
}

/* Collects the notices of a query, to see what a client is told. */
@interface QueryObserver : NSObject
@property (nonatomic, strong) NSMutableArray *names;
@end

@implementation QueryObserver
- (instancetype)init
{
  self = [super init];
  _names = [NSMutableArray array];
  return self;
}
- (void)note:(NSNotification *)note
{
  [_names addObject:[note name]];
}
@end

/* A helper that says what the protocol says and then lists fixed paths,
 * so the query object is tested without the disk. */
static NSString *WriteHelper(NSString *folder, NSString *body)
{
  NSString *path = [folder stringByAppendingPathComponent:@"helper.sh"];
  [[@"#!/bin/sh\n" stringByAppendingString:body] writeToFile:path
                                                  atomically:NO
                                                    encoding:NSUTF8StringEncoding
                                                       error:NULL];
  chmod([path fileSystemRepresentation], 0755);
  return path;
}

/* Runs the main loop until the query has finished gathering or limit
 * seconds passed. */
static BOOL WaitForFinish(GWMetadataQuery *query, NSTimeInterval limit)
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow:limit];
  while ([query isGathering] && [end timeIntervalSinceNow] > 0) {
    SpinRunLoop(0.05);
  }
  return ![query isGathering];
}

int main(void)
{
  @autoreleasepool {
    NSString *root = nil;
    START_SET("S-SRCH-100 S-SRCH-101 S-SRCH-118 Q-C-0180 the criteria are one table")
    NSArray *ids = [[GWSearchCriterion allCriteria] valueForKey:@"identifier"];
    PASS([ids isEqual:(@[
                GWSearchKind, GWSearchDateModified, GWSearchDateCreated, GWSearchName, GWSearchSize,
                GWSearchContents, GWSearchLabel, GWSearchTags, GWSearchOwner, GWSearchPermissions,
                GWSearchAnnotations
              ])],
         "S-SRCH-100 S-SRCH-101 the criteria in the order the rows offer them")
    PASS([GWSearchCriterion criterionWithIdentifier:@"attribute"] == nil,
         "S-SRCH-117 without an index the Attribute criterion is not offered")
    GWSearchCriterion *modified = [GWSearchCriterion criterionWithIdentifier:GWSearchDateModified];
    GWSearchCriterion *created = [GWSearchCriterion criterionWithIdentifier:GWSearchDateCreated];
    PASS([modified.operators isEqual:created.operators] &&
             [modified.operatorTitles isEqual:created.operatorTitles] &&
             modified.valueType == created.valueType && modified.cost == created.cost &&
             modified.backends == created.backends &&
             ![modified.attribute isEqual:created.attribute],
         "S-SRCH-118 Q-C-0180 the two dates are one row definition with two attributes")
    GWSearchRow *row = R(GWSearchName, GWSearchStartsWith, @"abc");
    NSDictionary *plist = [row propertyList];
    PASS([[plist objectForKey:@"how"] isEqual:GWSearchStartsWith] &&
             [[plist objectForKey:@"what"] isEqual:@"abc"] &&
             [[GWSearchRow rowWithPropertyList:plist] isEqual:row],
         "S-SRCH-118 a row is a plain record of how and what")
    END_SET("S-SRCH-100 S-SRCH-101 S-SRCH-118 Q-C-0180 the criteria are one table")

    START_SET("S-SRCH-103 S-SRCH-213 contents are read in chunks, without case")
    root = MakeTempFolder();
    /* The word straddles the end of the first 64 KiB piece. */
    NSMutableData *big = [NSMutableData dataWithLength:65536 - 3];
    memset([big mutableBytes], 'x', [big length]);
    [big appendData:[@"NeedLe and more" dataUsingEncoding:NSUTF8StringEncoding]];
    [big writeToFile:[root stringByAppendingPathComponent:@"straddle.txt"] atomically:NO];
    [@"no luck here" writeToFile:[root stringByAppendingPathComponent:@"other.txt"]
                      atomically:NO
                        encoding:NSUTF8StringEncoding
                           error:NULL];
    GWSearchCriterion *contents = [GWSearchCriterion criterionWithIdentifier:GWSearchContents];
    PASS([contents.operators isEqual:@[ GWSearchIncludes ]] &&
             contents.cost == GWSearchCostContents,
         "S-SRCH-103 contents offers includes and is the most expensive test")
    PASS([Walk(RowsSpec(root, @[ R(GWSearchContents, GWSearchIncludes, @"needle") ]))
             isEqual:@[ @"straddle.txt" ]],
         "S-SRCH-213 a word across two pieces is found, whatever its case")
    PASS([Walk(RowsSpec(root, @[ R(GWSearchContents, GWSearchIncludes, @"   ") ])) count] == 0,
         "S-SRCH-103 a blank text looks for nothing")
    RemoveFolder(root);
    END_SET("S-SRCH-103 S-SRCH-213 contents are read in chunks, without case")

    START_SET("S-SRCH-110 kinds are stored by id and grouped by extension")
    root = MakeTempFolder();
    for (NSString *name in
         @[ @"a.PNG", @"b.mov", @"c.Mp3", @"d.pdf", @"e.xyz", @"noext", @"run.sh" ]) {
      WriteFile(root, name, 1);
    }
    chmod([[root stringByAppendingPathComponent:@"run.sh"] fileSystemRepresentation], 0755);
    MakeFolder(root, @"Tool.app");
    MakeFolder(root, @"plain");
    symlink("e.xyz", [[root stringByAppendingPathComponent:@"lnk"] fileSystemRepresentation]);
    GWSearchCriterion *kind = [GWSearchCriterion criterionWithIdentifier:GWSearchKind];
    PASS([kind.choices isEqual:(@[
                         @"file", @"folder", @"tool", @"link", @"application", @"image", @"movie",
                         @"music", @"document"
                       ])],
         "S-SRCH-110 the nine kinds, by stable ids")
    PASS([kind.operators isEqual:(@[ GWSearchIs, GWSearchIsNot ])], "S-SRCH-110 is and is not")
    NSDictionary *expect = @{
      @"image" : @[ @"a.PNG" ],
      @"movie" : @[ @"b.mov" ],
      @"music" : @[ @"c.Mp3" ],
      @"document" : @[ @"d.pdf" ],
      @"tool" : @[ @"run.sh" ],
      @"application" : @[ @"Tool.app" ],
      @"folder" : @[ @"plain" ],
      @"link" : @[ @"lnk" ],
      @"file" : @[ @"e.xyz", @"noext" ]
    };
    BOOL all = YES;
    for (NSString *key in expect) {
      NSArray *got = Walk(RowsSpec(root, @[ R(GWSearchKind, GWSearchIs, key) ]));
      if (![got isEqual:[expect objectForKey:key]]) {
        all = NO;
        NSLog(@"kind %@ found %@", key, got);
      }
    }
    PASS(all,
         "S-SRCH-110 each kind finds its own items: extension groups without case, an extension "
         "in no group is a plain file, an executable regular file is a tool")
    NSArray *notFolder = Walk(RowsSpec(root, @[ R(GWSearchKind, GWSearchIsNot, @"folder") ]));
    PASS(![notFolder containsObject:@"plain"] && [notFolder containsObject:@"a.PNG"],
         "S-SRCH-110 is not leaves the kind out")
    RemoveFolder(root);
    END_SET("S-SRCH-110 kinds are stored by id and grouped by extension")

    START_SET("S-SRCH-111 S-SRCH-230 dates are calendar days resolved when the search runs")
    GWSearchCriterion *date = [GWSearchCriterion criterionWithIdentifier:GWSearchDateModified];
    PASS([date.operators
             isEqual:(@[
               GWSearchToday, GWSearchWithin, GWSearchBefore, GWSearchAfter, GWSearchExactly
             ])],
         "S-SRCH-111 is today, within, before, after and exactly")
    PASS([GWSearchSpanCodes()
             isEqual:(@[ @"1d", @"2d", @"3d", @"1w", @"2w", @"3w", @"1m", @"2m", @"3m", @"6m" ])] &&
             [GWSearchSpanTitles() count] == 10,
         "S-SRCH-111 ten spans from the last day to 6 months")
    PASS([date valueTypeForOperator:GWSearchToday] == GWSearchValueNone &&
             [date valueTypeForOperator:GWSearchBefore] == GWSearchValueDate,
         "S-SRCH-111 is today needs no date; before, after and exactly take one")
    NSDate *noon = LocalDay(2026, 5, 14, 12);
    NSDate *day = LocalDay(2026, 5, 10, 15);
    NSDate *start = nil, *end = nil;
    NSCalendar *cal = [NSCalendar currentCalendar];
    GWSearchDateRange(R(GWSearchDateModified, GWSearchBefore, day), noon, &start, &end);
    PASS(start == nil && [end isEqual:LocalDay(2026, 5, 10, 0)],
         "S-SRCH-111 before ends at the start of the chosen day")
    GWSearchDateRange(R(GWSearchDateModified, GWSearchAfter, day), noon, &start, &end);
    PASS([start isEqual:LocalDay(2026, 5, 11, 0)] && end == nil,
         "S-SRCH-111 after starts with the next day")
    GWSearchDateRange(R(GWSearchDateModified, GWSearchExactly, day), noon, &start, &end);
    PASS([start isEqual:LocalDay(2026, 5, 10, 0)] && [end isEqual:LocalDay(2026, 5, 11, 0)],
         "S-SRCH-111 exactly is that one calendar day")
    GWSearchDateRange(R(GWSearchDateModified, GWSearchWithin, @"3m"), noon, &start, &end);
    PASS([[cal components:NSMonthCalendarUnit fromDate:start] month] == 2,
         "S-SRCH-111 months are counted as calendar months")
    PASS([[R(GWSearchDateModified, GWSearchWithin, @"2w") propertyList] objectForKey:@"what"] !=
                 nil &&
             [[[R(GWSearchDateModified, GWSearchWithin, @"2w") propertyList] objectForKey:@"what"]
                 isEqual:@"2w"],
         "S-SRCH-111 a relative date is kept relative in the stored form")
    /* A saved "today" means the day it is run on. */
    root = MakeTempFolder();
    WriteFile(root, @"fresh.txt", 1);
    GWSearchSpec *today = RowsSpec(root, @[ R(GWSearchDateModified, GWSearchToday, nil) ]);
    PASS([WalkAt(today, [NSDate date]) isEqual:@[ @"fresh.txt" ]],
         "S-SRCH-230 is today finds a file changed today")
    PASS([WalkAt(today, [NSDate dateWithTimeIntervalSinceNow:3 * 86400]) count] == 0,
         "S-SRCH-230 the same search run three days later means that later day")
    /* One calendar day back over a clock shift is still one day. */
    NSTimeZone *saved = [NSTimeZone defaultTimeZone];
    [NSTimeZone setDefaultTimeZone:[NSTimeZone timeZoneWithName:@"America/New_York"]];
    NSCalendar *ny = [NSCalendar currentCalendar];
    [ny setTimeZone:[NSTimeZone defaultTimeZone]];
    NSDateComponents *after = [[NSDateComponents alloc] init];
    [after setYear:2026];
    [after setMonth:3];
    [after setDay:9];
    [after setHour:12];
    NSDate *dstNow = [ny dateFromComponents:after];
    GWSearchDateRange(R(GWSearchDateModified, GWSearchWithin, @"1d"), dstNow, &start, &end);
    NSDateComponents *back = [ny components:NSDayCalendarUnit | NSHourCalendarUnit fromDate:start];
    PASS([back day] == 8 && [back hour] == 12,
         "S-SRCH-230 a day back over the clock shift lands on noon of the day before (%ld %ld)",
         (long)[back day], (long)[back hour])
    [NSTimeZone setDefaultTimeZone:saved];
    /* Files with a known date, found by the day rows. */
    NSString *old = [root stringByAppendingPathComponent:@"old.txt"];
    [@"x" writeToFile:old atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    [[NSFileManager defaultManager]
        setAttributes:@{ NSFileModificationDate : LocalDay(2020, 1, 10, 12) }
         ofItemAtPath:old
                error:NULL];
    NSDate *jan10 = LocalDay(2020, 1, 10, 9);
    PASS([Walk(RowsSpec(root, @[ R(GWSearchDateModified, GWSearchExactly, jan10) ]))
             isEqual:@[ @"old.txt" ]],
         "S-SRCH-111 exactly finds files changed on that day")
    PASS([Walk(RowsSpec(root, @[ R(GWSearchDateModified, GWSearchBefore, jan10) ])) count] == 0 &&
             [Walk(RowsSpec(root, @[ R(GWSearchDateModified, GWSearchBefore,
                                       LocalDay(2020, 1, 11, 9)) ])) isEqual:@[ @"old.txt" ]],
         "S-SRCH-111 before leaves out the chosen day itself")
    PASS([Walk(RowsSpec(root, @[ R(GWSearchDateModified, GWSearchAfter, jan10) ]))
             isEqual:@[ @"fresh.txt" ]],
         "S-SRCH-111 after starts with the next day")
    RemoveFolder(root);
    END_SET("S-SRCH-111 S-SRCH-230 dates are calendar days resolved when the search runs")

    START_SET("S-SRCH-112 size compares whole kilobytes")
    root = MakeTempFolder();
    WriteFile(root, @"s1500", 1500);
    WriteFile(root, @"s2048", 2048);
    WriteFile(root, @"s5000", 5000);
    MakeFolder(root, @"dir");
    GWSearchCriterion *size = [GWSearchCriterion criterionWithIdentifier:GWSearchSize];
    PASS([size.operators isEqual:(@[ GWSearchGreaterThan, GWSearchLessThan ])] &&
             size.valueType == GWSearchValueSize,
         "S-SRCH-112 greater than and less than, a number of bytes")
    PASS([Walk(RowsSpec(root, @[ R(GWSearchSize, GWSearchGreaterThan, @1024) ]))
             isEqual:(@[ @"s2048", @"s5000" ])],
         "S-SRCH-112 1500 bytes is 1 whole kilobyte, not more than 1 KB")
    PASS(
        [Walk(RowsSpec(root, @[ R(GWSearchSize, GWSearchLessThan, @2048) ])) isEqual:@[ @"s1500" ]],
        "S-SRCH-112 less than 2 KB finds only the 1 KB file, never a folder")
    RemoveFolder(root);
    END_SET("S-SRCH-112 size compares whole kilobytes")

    START_SET("S-SRCH-114 owner is a name")
    root = MakeTempFolder();
    WriteFile(root, @"mine", 1);
    struct passwd *pw = getpwuid(getuid());
    NSString *me = pw != NULL ? [NSString stringWithUTF8String:pw->pw_name] : nil;
    GWSearchCriterion *owner = [GWSearchCriterion criterionWithIdentifier:GWSearchOwner];
    PASS([owner.operators isEqual:(@[ GWSearchIs, GWSearchIsNot ])],
         "S-SRCH-114 owner offers is and is not")
    PASS(me != nil &&
             [Walk(RowsSpec(root, @[ R(GWSearchOwner, GWSearchIs, me) ])) isEqual:@[ @"mine" ]],
         "S-SRCH-114 is finds the files of the account name")
    PASS([Walk(RowsSpec(root, @[ R(GWSearchOwner, GWSearchIsNot, me) ])) count] == 0,
         "S-SRCH-114 is not leaves them out")
    RemoveFolder(root);
    END_SET("S-SRCH-114 owner is a name")

    START_SET("S-SRCH-115 permissions are read from the item itself")
    root = MakeTempFolder();
    WriteFile(root, @"open", 1);
    WriteFile(root, @"suid", 1);
    WriteFile(root, @"exec", 1);
    WriteFile(root, @"quiet", 1);
    chmod([[root stringByAppendingPathComponent:@"open"] fileSystemRepresentation], 0666);
    chmod([[root stringByAppendingPathComponent:@"suid"] fileSystemRepresentation], 04755);
    chmod([[root stringByAppendingPathComponent:@"exec"] fileSystemRepresentation], 0755);
    chmod([[root stringByAppendingPathComponent:@"quiet"] fileSystemRepresentation], 0600);
    symlink("open", [[root stringByAppendingPathComponent:@"pointer"] fileSystemRepresentation]);
    PASS([Walk(RowsSpec(root, @[ R(GWSearchPermissions, GWSearchIs, @1) ])) isEqual:@[ @"open" ]],
         "S-SRCH-115 world-writable finds the file, not the link that points at it")
    PASS([Walk(RowsSpec(root, @[ R(GWSearchPermissions, GWSearchIs, @2) ])) isEqual:@[ @"suid" ]],
         "S-SRCH-115 setuid or setgid")
    PASS([Walk(RowsSpec(root, @[ R(GWSearchPermissions, GWSearchIs, @3) ]))
             isEqual:(@[ @"exec", @"suid" ])],
         "S-SRCH-115 executable by everyone, never a link")
    PASS([Walk(RowsSpec(root, @[ R(GWSearchPermissions, GWSearchIs, @99) ])) count] == 0,
         "S-SRCH-115 a choice this system lacks never matches")
    RemoveFolder(root);
    END_SET("S-SRCH-115 permissions are read from the item itself")

    START_SET("S-SRCH-116 annotations are words of the comment")
    root = MakeTempFolder();
    WriteFile(root, @"a.txt", 1);
    WriteFile(root, @"b.txt", 1);
    WriteFile(root, @"c.txt", 1);
    GWDSStore *store = [[GWDSStore alloc] init];
    [store setString:@"Budget report draft" forName:@"a.txt" code:@"cmmt"];
    [store setString:@"budget" forName:@"b.txt" code:@"cmmt"];
    PASS([store writeToPath:[root stringByAppendingPathComponent:@".DS_Store"]],
         "the comments are written to the folder store")
    GWSearchCriterion *notes = [GWSearchCriterion criterionWithIdentifier:GWSearchAnnotations];
    PASS([notes.operators
             isEqual:(@[
               GWSearchContainsAny, GWSearchContainsAll, GWSearchWithExactly, GWSearchWithout
             ])] &&
             notes.backends == GWSearchBackendWalker,
         "S-SRCH-116 four operators, and a criterion of the walker only")
    PASS([Walk(RowsSpec(root, @[ R(GWSearchAnnotations, GWSearchContainsAny, @"zebra BUDGET") ]))
             isEqual:(@[ @"a.txt", @"b.txt" ])],
         "S-SRCH-116 contains one of")
    PASS([Walk(RowsSpec(root, @[ R(GWSearchAnnotations, GWSearchContainsAll, @"budget report") ]))
             isEqual:@[ @"a.txt" ]],
         "S-SRCH-116 contains all of")
    PASS([Walk(RowsSpec(root, @[ R(GWSearchAnnotations, GWSearchWithExactly, @"Budget") ]))
             isEqual:@[ @"b.txt" ]],
         "S-SRCH-116 with exactly")
    NSArray *without =
        Walk(RowsSpec(root, @[ R(GWSearchAnnotations, GWSearchWithout, @"report") ]));
    PASS(![without containsObject:@"a.txt"] && [without containsObject:@"b.txt"],
         "S-SRCH-116 without one of leaves out the files whose comment has a word")
    RemoveFolder(root);
    END_SET("S-SRCH-116 annotations are words of the comment")

    START_SET("S-SRCH-200 S-SRCH-211 S-SRCH-232 running a walk")
    root = MakeTempFolder();
    WriteFile(root, @"alpha.txt", 1);
    PASS([Walk(RowsSpec(root, @[])) count] == 0 &&
             [Walk(RowsSpec(root, @[ R(GWSearchName, GWSearchContains, @"  ") ])) count] == 0,
         "S-SRCH-200 a query with nothing to look for lists nothing, never every file")
    GWSearchSpec *blank = RowsSpec(root, @[]);
    blank.text = @"   ";
    PASS(![blank hasSomethingToFind] && [Walk(blank) count] == 0,
         "S-SRCH-200 a field of blanks is nothing to look for")
    NSMutableArray *costs = [NSMutableArray array];
    for (NSString *c in @[
           GWSearchName, GWSearchSize, GWSearchKind, GWSearchDateModified, GWSearchOwner,
           GWSearchPermissions
         ]) {
      [costs addObject:@([GWSearchCriterion criterionWithIdentifier:c].cost)];
    }
    PASS([costs isEqual:(@[ @0, @0, @0, @0, @0, @0 ])] &&
             [GWSearchCriterion criterionWithIdentifier:GWSearchLabel].cost ==
                 GWSearchCostMetadata &&
             [GWSearchCriterion criterionWithIdentifier:GWSearchTags].cost ==
                 GWSearchCostMetadata &&
             [GWSearchCriterion criterionWithIdentifier:GWSearchAnnotations].cost ==
                 GWSearchCostMetadata &&
             [GWSearchCriterion criterionWithIdentifier:GWSearchContents].cost ==
                 GWSearchCostContents,
         "S-SRCH-211 listing tests, then metadata tests, then the tests that read the file")
    /* A file made after the walk entered its folder is found when the walk
     * reaches the folder it was made in. */
    MakeFolder(root, @"zlater");
    GWSearchSpec *named = RowsSpec(root, @[ R(GWSearchName, GWSearchContains, @"txt") ]);
    NSMutableArray *seen = [NSMutableArray array];
    GWSearchMatcher *matcher = [[GWSearchMatcher alloc] initWithSpec:named date:[NSDate date]];
    NSString *later = [root stringByAppendingPathComponent:@"zlater"];
    [matcher walkWithHandler:^BOOL(NSString *path) {
      [seen addObject:[path lastPathComponent]];
      WriteFile(later, @"late.txt", 1);
      return YES;
    }];
    PASS([seen containsObject:@"late.txt"],
         "S-SRCH-232 a file made while the walk runs is reported when the walk reaches it")
    RemoveFolder(root);
    END_SET("S-SRCH-200 S-SRCH-211 S-SRCH-232 running a walk")

    START_SET("S-SRCH-221 dot files follow the hidden-files setting")
    root = MakeTempFolder();
    WriteFile(root, @"a.txt", 1);
    WriteFile(root, @".b.txt", 1);
    MakeFolder(root, @".inside");
    WriteFile([root stringByAppendingPathComponent:@".inside"], @"c.txt", 1);
    GWSearchSpec *dots = RowsSpec(root, @[ R(GWSearchName, GWSearchContains, @"txt") ]);
    PASS_EQUAL(Walk(dots), (@[ @".b.txt", @"a.txt", @"c.txt" ]),
               "with dot files shown, they and what dot folders hold are found")
    dots.hidesDotFiles = YES;
    PASS_EQUAL(Walk([GWSearchSpec specWithPropertyList:[dots propertyList]]), (@[ @"a.txt" ]),
               "hidden, they are not, nor anything inside a dot folder, also after the query "
               "went to the walker")
    RemoveFolder(root);
    END_SET("S-SRCH-221 dot files follow the hidden-files setting")

    START_SET("S-SRCH-210 which back end answers")
    GWSearchSpec *both = RowsSpec(@"/tmp", @[ R(GWSearchName, GWSearchContains, @"x") ]);
    PASS([both backends] == (GWSearchBackendWalker | GWSearchBackendIndex),
         "S-SRCH-210 a name row is something either back end can answer")
    GWSearchSpec *mixed = RowsSpec(
        @"/tmp",
        @[ R(GWSearchName, GWSearchContains, @"x"), R(GWSearchOwner, GWSearchIs, @"root") ]);
    PASS([mixed backends] == GWSearchBackendWalker,
         "S-SRCH-210 one criterion that means something else to the index sends it to the walker")
    END_SET("S-SRCH-210 which back end answers")

    START_SET("S-SRCH-601 the criteria become a metadata predicate")
    GWSearchSpec *forms = RowsSpec(
        @"/tmp",
        @[ R(GWSearchSize, GWSearchGreaterThan, @1024), R(GWSearchKind, GWSearchIs, @"folder") ]);
    NSString *format = [[forms predicateAtDate:[NSDate date]] predicateFormat];
    PASS([format rangeOfString:@"kMDItemFSSize"].location != NSNotFound &&
             [format rangeOfString:@"kMDItemContentTypeTree"].location != NSNotFound,
         "S-SRCH-601 size and kind compare the documented attributes (%s)", [format UTF8String])
    PASS([format rangeOfString:@"public.folder"].location != NSNotFound,
         "S-SRCH-601 a kind compares a content type, as the saved form does (%s)",
         [format UTF8String])
    END_SET("S-SRCH-601 the criteria become a metadata predicate")

    START_SET("S-SRCH-504 S-SRCH-507 the saved forms")
    NSString *error = nil;
    NSString *raw =
        [GWSavedSearch rawQueryOfSpec:RowsSpec(GWSearchScopeComputer,
                                               @[
                                                 R(GWSearchName, GWSearchNotContains, @"a"),
                                                 R(GWSearchDateModified, GWSearchWithin, @"3m"),
                                                 R(GWSearchKind, GWSearchIs, @"music"),
                                                 R(GWSearchKind, GWSearchIsNot, @"movie")
                                               ])
                                error:&error];
    PASS(raw != nil && [raw rangeOfString:@"(kMDItemFSName != \"*a*\"cd)"].location != NSNotFound,
         "S-SRCH-504 does not contain is != with the pattern (%s)", [raw UTF8String])
    PASS([raw rangeOfString:@"kMDItemFSContentChangeDate >= $time.this_month(-3)"].location !=
             NSNotFound,
         "S-SRCH-504 within months is this_month")
    PASS([raw rangeOfString:@"public.audio"].location != NSNotFound,
         "S-SRCH-504 music is the audio content type")
    NSString *forms2 =
        [GWSavedSearch rawQueryOfSpec:RowsSpec(GWSearchScopeComputer,
                                               @[ R(GWSearchName, GWSearchEndsWith, @"ab") ])
                                error:&error];
    PASS_EQUAL(forms2, @"(kMDItemFSName == \"*ab\"cd)", "S-SRCH-504 ends with is *t");
    NSString *exactly = [GWSavedSearch
        rawQueryOfSpec:RowsSpec(GWSearchScopeComputer, @[ R(GWSearchName, GWSearchIs, @"ab") ])
                 error:&error];
    PASS_EQUAL(exactly, @"(kMDItemFSName == \"ab\"cd)", "S-SRCH-504 is is the whole name");
    NSString *folder = MakeTempFolder();
    NSString *file = [folder stringByAppendingPathComponent:@"T.savedSearch"];
    GWSearchSpec *spec = RowsSpec(folder, @[ R(GWSearchSize, GWSearchLessThan, @4096) ]);
    PASS([GWSavedSearch writeSpec:spec toFile:file error:&error], "a search is written");
    NSDictionary *saved = [NSDictionary dictionaryWithContentsOfFile:file];
    NSDictionary *criteria = [saved objectForKey:@"SearchCriteria"];
    PASS([[criteria objectForKey:@"FXScopeArrayOfPaths"] isEqual:@[ folder ]] &&
             [[criteria objectForKey:@"CurrentFolderPath"] isEqual:@[ folder ]] &&
             [[criteria objectForKey:@"FXCriteriaSlices"] isEqual:@[]] &&
             [saved objectForKey:@"WorkspaceQuery"] != nil,
         "S-SRCH-504 the criteria dictionary and the application's own query are written")
    PASS([[[saved objectForKey:@"RawQueryDict"] objectForKey:@"SearchScopes"] isEqual:@[ folder ]],
         "S-SRCH-500 the raw query dictionary carries the scopes")
    RemoveFolder(folder);
    /* A saved relative date means the day the file is opened. */
    folder = MakeTempFolder();
    WriteFile(folder, @"fresh.txt", 1);
    /* The saved file lives elsewhere, or it would be a match itself. */
    NSString *elsewhere = MakeTempFolder();
    file = [elsewhere stringByAppendingPathComponent:@"Today.savedSearch"];
    PASS([GWSavedSearch writeSpec:RowsSpec(folder, @[ R(GWSearchDateModified, GWSearchToday, nil) ])
                           toFile:file
                            error:&error],
         "a search of today is written");
    GWSearchSpec *opened = [GWSavedSearch specWithContentsOfFile:file error:&error];
    PASS([WalkAt(opened, [NSDate date]) isEqual:@[ @"fresh.txt" ]] &&
             [WalkAt(opened, [NSDate dateWithTimeIntervalSinceNow:3 * 86400]) count] == 0,
         "S-SRCH-507 opening runs the stored query again, today being the day it is run")
    NSDictionary *odd = @{
      @"RawQuery" : @"(kMDItemFSName == \"x\"cd)",
      @"RawQueryDict" : @{ @"SearchScopes" : @[ @"relative/dir" ] }
    };
    PASS([GWSavedSearch specWithPropertyList:odd error:&error] == nil && [error length] > 0,
         "S-SRCH-502 any other scope value is reported as not supported")
    PASS([GWSavedSearch
             rawQueryOfSpec:RowsSpec(GWSearchScopeComputer,
                                     @[ R(GWSearchAnnotations, GWSearchContainsAny, @"x") ])
                      error:&error] == nil &&
             [error rangeOfString:@"Annotations"].location != NSNotFound,
         "S-SRCH-503 annotations cannot be saved, and the reason names the criterion")
    RemoveFolder(folder);
    RemoveFolder(elsewhere);
    END_SET("S-SRCH-504 S-SRCH-507 the saved forms")

    START_SET("S-SRCH-600 S-SRCH-203 S-SRCH-401 S-SRCH-602 the query object")
    root = MakeTempFolder();
    NSString *helper = WriteHelper(
        root,
        @"printf 'searchtool-ready\\000/tmp/gw-a\\000/tmp/gw-b\\000/tmp/gw-a\\000'\nsleep 1\n");
    [GWMetadataQuery setHelperPath:helper];
    GWMetadataQuery *query = [[GWMetadataQuery alloc] init];
    QueryObserver *observer = [[QueryObserver alloc] init];
    for (NSString *name in @[
           NSMetadataQueryDidStartGatheringNotification,
           NSMetadataQueryGatheringProgressNotification,
           NSMetadataQueryDidFinishGatheringNotification
         ]) {
      [[NSNotificationCenter defaultCenter] addObserver:observer
                                               selector:@selector(note:)
                                                   name:name
                                                 object:query];
    }
    PASS([query isKindOfClass:[NSMetadataQuery class]] && [query isStopped] && ![query isStarted],
         "S-SRCH-600 the client is an NSMetadataQuery that starts stopped")
    query.spec = RowsSpec(@"/tmp", @[ R(GWSearchName, GWSearchContains, @"gw") ]);
    PASS([[query searchScopes] isEqual:@[ @"/tmp" ]] && [query predicate] != nil,
         "S-SRCH-600 a model sets the predicate and the search scopes")
    PASS([query startQuery] && [query isStarted] && [query isGathering] && ![query isStopped],
         "S-SRCH-600 startQuery starts gathering")
    PASS(WaitForFinish(query, 6.0), "the helper's end finishes the gathering")
    PASS([query resultCount] == 2 &&
             [[[query resultAtIndex:0] valueForAttribute:NSMetadataItemPathKey]
                 isEqual:@"/tmp/gw-a"] &&
             [[[query resultAtIndex:1] valueForAttribute:NSMetadataItemFSNameKey] isEqual:@"gw-b"],
         "S-SRCH-401 a path found twice is listed once, in the order found")
    PASS([observer.names containsObject:NSMetadataQueryDidStartGatheringNotification] &&
             [observer.names containsObject:NSMetadataQueryGatheringProgressNotification] &&
             [observer.names containsObject:NSMetadataQueryDidFinishGatheringNotification] &&
             [[observer.names firstObject] isEqual:NSMetadataQueryDidStartGatheringNotification],
         "S-SRCH-600 the gathering notifications are posted, the start first")
    /* Held while updates are off, delivered when they are on again. */
    [query stopQuery];
    [query disableUpdates];
    PASS([query startQuery] && [query resultCount] == 0, "starting a query drops the old results");
    SpinRunLoop(0.6);
    PASS([query resultCount] == 0, "S-SRCH-600 results wait while updates are disabled");
    [query enableUpdates];
    PASS([query resultCount] == 2, "and arrive when they are enabled");
    WaitForFinish(query, 6.0);
    /* A query that is stopped posts nothing more. */
    [query stopQuery];
    [observer.names removeAllObjects];
    [query startQuery];
    [query stopQuery];
    SpinRunLoop(1.5);
    PASS([query isStopped] && ![query isGathering] &&
             ![observer.names containsObject:NSMetadataQueryGatheringProgressNotification] &&
             [query resultCount] == 0,
         "S-SRCH-602 a stopped query delivers no further results")
    /* A helper that never announces itself ends the search. */
    NSString *silent = WriteHelper(root, @"exec sleep 30\n");
    [GWMetadataQuery setHelperPath:silent];
    GWMetadataQuery *waiting = [[GWMetadataQuery alloc] init];
    waiting.announceTimeout = 0.4;
    waiting.spec = RowsSpec(@"/tmp", @[ R(GWSearchName, GWSearchContains, @"gw") ]);
    NSDate *began = [NSDate date];
    [waiting startQuery];
    PASS(WaitForFinish(waiting, 5.0) && -[began timeIntervalSinceNow] < 4.0 &&
             [waiting resultCount] == 0,
         "S-SRCH-203 a helper that does not announce itself ends the search and the spinner stops")
    [waiting stopQuery];
    PASS([waiting startQuery], "S-SRCH-203 the user can search again")
    [waiting stopQuery];
    [[NSNotificationCenter defaultCenter] removeObserver:observer];
    GWMetadataQuery *nothing = [[GWMetadataQuery alloc] init];
    nothing.spec = RowsSpec(@"/tmp", @[]);
    [nothing startQuery];
    PASS(WaitForFinish(nothing, 2.0) && [nothing resultCount] == 0,
         "S-SRCH-200 a query with nothing to look for finishes at once with no results")
    [GWMetadataQuery setHelperPath:nil];
    RemoveFolder(root);
    END_SET("S-SRCH-600 S-SRCH-203 S-SRCH-401 S-SRCH-602 the query object")
  }
  return 0;
}
