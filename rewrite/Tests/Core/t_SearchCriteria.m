/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The criteria table, the query model and the walker (Search.md 1.2-1.4,
 * 1.7). */

#import "CoreTestSupport.h"
#import "GWSearchCriteria.h"
#import "GWItemInfo.h"
#import "GWSearchMatcher.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

static NSArray *Walk(GWSearchSpec *spec)
{
  NSMutableArray *found = [NSMutableArray array];
  GWSearchMatcher *matcher = [[GWSearchMatcher alloc] initWithSpec:spec date:[NSDate date]];
  [matcher walkWithHandler:^BOOL(NSString *path) {
    [found addObject:[path lastPathComponent]];
    return YES;
  }];
  return [found sortedArrayUsingSelector:@selector(compare:)];
}

static GWSearchSpec *NameSpec(NSString *folder, NSString *text)
{
  GWSearchSpec *spec = [[GWSearchSpec alloc] init];
  spec.scope = folder;
  spec.text = text;
  return spec;
}

int main(void)
{
  @autoreleasepool {
    START_SET("table")
    NSArray *ids = [[GWSearchCriterion allCriteria] valueForKey:@"identifier"];
    PASS([[ids subarrayWithRange:NSMakeRange(0, 3)]
             isEqual:(@[ GWSearchKind, GWSearchDateModified, GWSearchDateCreated ])],
         "S-SRCH-101 kind and the two dates are offered first")
    PASS([ids containsObject:GWSearchName] && [ids containsObject:GWSearchContents] &&
             [ids containsObject:GWSearchOwner] && [ids containsObject:GWSearchAnnotations],
         "S-SRCH-100 name, contents, owner and annotations are criteria")
    GWSearchCriterion *kind = [GWSearchCriterion criterionWithIdentifier:GWSearchKind];
    PASS([kind.choices containsObject:@"tool"] && [kind.choices count] == [kind.choiceTitles count],
         "S-SRCH-110 kinds are stored by id, one title each")
    PASS([GWSearchCriterion criterionWithIdentifier:GWSearchOwner].backends == GWSearchBackendWalker,
         "S-SRCH-114 owner is a criterion of the walker only")
    PASS([GWSearchKindOfExtension(@"JPG") isEqual:@"image"] &&
             [GWSearchKindOfExtension(@"xyz") isEqual:@"file"],
         "S-SRCH-110 extension groups compare without case; unknown is a plain file")
    END_SET("table")

    START_SET("match control")
    PASS([GWSearchMatchSegmentTitles() isEqual:(@[ @"Contents", @"File Name" ])],
         "S-SRCH-012 Contents is shown first, then File Name")
    PASS(GWSearchMatchForSegment(0) == GWSearchMatchContents &&
             GWSearchMatchForSegment(1) == GWSearchMatchName,
         "S-SRCH-012 segments map to stored matches through one table")
    PASS(GWSearchSegmentForMatch(GWSearchMatchName) == 1 &&
             GWSearchSegmentForMatch(GWSearchMatchContents) == 0,
         "S-SRCH-012 and back")
    END_SET("match control")

    START_SET("model")
    GWSearchSpec *spec = [[GWSearchSpec alloc] init];
    PASS(![spec hasSomethingToFind], "S-SRCH-200 an empty query has nothing to find")
    spec.rows = @[ [GWSearchRow rowWithCriterion:GWSearchName operator:GWSearchContains value:@" "] ];
    PASS(![spec hasSomethingToFind], "S-SRCH-014 a blank row is left out")
    spec.text = @"alp";
    PASS([[spec effectiveRows] count] == 1 &&
             [[[[spec effectiveRows] firstObject] criterion] isEqual:GWSearchName],
         "the field text becomes a name row")
    spec.rows = @[ [GWSearchRow rowWithCriterion:GWSearchName operator:GWSearchIs value:@"x"] ];
    PASS([[spec effectiveRows] count] == 1 && [[[[spec effectiveRows] firstObject] op]
                                                  isEqual:GWSearchIs],
         "S-SRCH-102 a name row replaces the field's name criterion")
    GWSearchSpec *back = [GWSearchSpec specWithPropertyList:[spec propertyList]];
    PASS([[back propertyList] isEqual:[spec propertyList]], "the model survives its property list")
    PASS([[spec roots] isEqual:@[ @"/" ]] && [spec.excludedPaths containsObject:@"/proc"],
         "S-SRCH-212 the computer is walked from / with the kernel views excluded")
    NSPredicate *p = [NameSpec(@"/tmp", @"alp") predicateAtDate:[NSDate date]];
    PASS([[p predicateFormat] rangeOfString:@"kMDItemFSName"].location != NSNotFound,
         "S-SRCH-601 the name row is a metadata predicate on the file name (%s)",
         [[p predicateFormat] UTF8String])
    spec.rows = @[ [GWSearchRow rowWithCriterion:GWSearchOwner operator:GWSearchIs value:@"me"] ];
    PASS([spec backends] == GWSearchBackendWalker, "S-SRCH-210 an owner row needs the walker")
    END_SET("model")

    START_SET("dates")
    NSCalendar *cal = [NSCalendar currentCalendar];
    NSDateComponents *noon = [[NSDateComponents alloc] init];
    [noon setYear:2026];
    [noon setMonth:3];
    [noon setDay:30];
    [noon setHour:12];
    NSDate *now = [cal dateFromComponents:noon];
    NSDate *start, *end;
    GWSearchRow *today = [GWSearchRow rowWithCriterion:GWSearchDateModified
                                              operator:GWSearchToday
                                                 value:nil];
    PASS(GWSearchDateRange(today, now, &start, &end) && end == nil &&
             [[cal components:NSHourCalendarUnit fromDate:start] hour] == 0,
         "S-SRCH-230 today runs from the start of the day")
    GWSearchRow *week = [GWSearchRow rowWithCriterion:GWSearchDateModified
                                             operator:GWSearchWithin
                                                value:@"1w"];
    GWSearchDateRange(week, now, &start, &end);
    PASS([[cal components:NSDayCalendarUnit fromDate:start] day] == 23,
         "S-SRCH-111 within a week counts days on the calendar")
    PASS(![today isEmpty], "a date row with no value to enter is not empty")
    END_SET("dates")

    START_SET("walker")
    NSString *root = MakeTempFolder();
    WriteFile(root, @"alpha.txt", 1);
    WriteFile(root, @"alphabet.txt", 3000);
    WriteFile(root, @"beta.txt", 1);
    WriteFile(root, @"._alpha.txt", 1);
    WriteFile(root, @".DS_Store", 1);
    [[NSFileManager defaultManager] createDirectoryAtPath:[root stringByAppendingPathComponent:@"sub"]
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:NULL];
    WriteFile([root stringByAppendingPathComponent:@"sub"], @"alpine.txt", 1);
    [@"Hello Search World" writeToFile:[root stringByAppendingPathComponent:@"beta.txt"]
                            atomically:NO
                              encoding:NSUTF8StringEncoding
                                 error:NULL];
    PASS([Walk(NameSpec(root, @"alp")) isEqual:(@[ @"alpha.txt", @"alphabet.txt", @"alpine.txt" ])],
         "S-SRCH-102 a name search walks subfolders and matches without case (%s)",
         [[Walk(NameSpec(root, @"ALP")) description] UTF8String])
    PASS([Walk(NameSpec(root, @"DS_Store")) count] == 0,
         "S-SRCH-220 the folder store is never a result")
    PASS(![Walk(NameSpec(root, @"alpha")) containsObject:@"._alpha.txt"],
         "S-SRCH-220 companion files are never results")
    GWSearchSpec *contents = NameSpec(root, @"search world");
    contents.match = GWSearchMatchContents;
    PASS([Walk(contents) isEqual:@[ @"beta.txt" ]], "S-SRCH-213 contents match without case")
    GWSearchSpec *size = NameSpec(root, @"");
    size.rows = @[ [GWSearchRow rowWithCriterion:GWSearchSize
                                        operator:GWSearchGreaterThan
                                           value:@1024] ];
    PASS([Walk(size) isEqual:@[ @"alphabet.txt" ]], "S-SRCH-112 size compares whole kilobytes")
    GWSearchSpec *folders = NameSpec(root, @"");
    folders.rows = @[ [GWSearchRow rowWithCriterion:GWSearchKind operator:GWSearchIs value:@"folder"] ];
    PASS([Walk(folders) isEqual:@[ @"sub" ]], "S-SRCH-110 kind folder finds the folder")
    symlink("alpha.txt", [[root stringByAppendingPathComponent:@"link"] fileSystemRepresentation]);
    GWSearchSpec *links = NameSpec(root, @"");
    links.rows = @[ [GWSearchRow rowWithCriterion:GWSearchKind operator:GWSearchIs value:@"link"] ];
    PASS([Walk(links) isEqual:@[ @"link" ]], "S-SRCH-211 a link counts as a link")
    GWSearchSpec *today2 = NameSpec(root, @"alpha.");
    today2.rows = @[ [GWSearchRow rowWithCriterion:GWSearchDateModified
                                          operator:GWSearchToday
                                             value:nil] ];
    PASS([Walk(today2) isEqual:@[ @"alpha.txt" ]], "S-SRCH-111 is today finds a new file")
    __block NSUInteger calls = 0;
    GWSearchMatcher *matcher = [[GWSearchMatcher alloc] initWithSpec:NameSpec(root, @"al")
                                                                date:[NSDate date]];
    [matcher walkWithHandler:^BOOL(NSString *path) {
      calls++;
      return NO;
    }];
    PASS(calls == 1, "the walk stops when the handler says so")
    RemoveFolder(root);
    END_SET("walker")

    START_SET("tags")
    NSArray *ids = [[GWSearchCriterion allCriteria] valueForKey:@"identifier"];
    PASS([ids indexOfObject:GWSearchTags] == [ids indexOfObject:GWSearchLabel] + 1,
         "S-SRCH-100 Tags follows Label")
    GWSearchCriterion *tags = [GWSearchCriterion criterionWithIdentifier:GWSearchTags];
    PASS([tags.operators isEqual:(@[ GWSearchIs, GWSearchContains ])],
         "S-SRCH-113 Tags offers is and contains, no is not")
    NSString *root = MakeTempFolder();
    WriteFile(root, @"tagged.txt", 1);
    WriteFile(root, @"plain.txt", 1);
    NSData *list = [NSPropertyListSerialization
        dataWithPropertyList:@[ @"Project X\n2", @"Urgent" ]
                      format:NSPropertyListBinaryFormat_v1_0
                     options:0
                       error:NULL];
    NSString *tagged = [root stringByAppendingPathComponent:@"tagged.txt"];
    if (GWWriteExtendedAttribute(tagged, @"com.apple.metadata:_kMDItemUserTags", list) != 0) {
      SKIP("this file system keeps no extended attributes")
    }
    PASS([GWSearchTagsOfPath(tagged) isEqual:(@[ @"Project X", @"Urgent" ])],
         "S-SRCH-113 tag names are read without their colours")
    GWSearchSpec *is = NameSpec(root, @"");
    is.rows = @[ [GWSearchRow rowWithCriterion:GWSearchTags operator:GWSearchIs value:@"urgent"] ];
    PASS([Walk(is) isEqual:@[ @"tagged.txt" ]], "S-SRCH-113 is matches one whole tag, any case")
    GWSearchSpec *has = NameSpec(root, @"");
    has.rows = @[ [GWSearchRow rowWithCriterion:GWSearchTags
                                       operator:GWSearchContains
                                          value:@"ject"] ];
    PASS([Walk(has) isEqual:@[ @"tagged.txt" ]], "S-SRCH-113 contains matches part of a tag")
    RemoveFolder(root);
    END_SET("tags")
    START_SET("Q-C-0181 labels are read afresh for each search")
    NSString *labelRoot = MakeTempFolder();
    WriteFile(labelRoot, @"one.txt", 1);
    NSString *one = [labelRoot stringByAppendingPathComponent:@"one.txt"];
    if (!WriteLabel(one, 6)) {
      SKIP("this file system keeps no extended attributes")
    }
    GWSearchSpec *red = NameSpec(labelRoot, @"");
    red.rows = @[ [GWSearchRow rowWithCriterion:GWSearchLabel operator:GWSearchIs value:@6] ];
    PASS([Walk(red) isEqual:@[ @"one.txt" ]], "a red file is found by the red label")
    /* A cache shared between searches would still answer red here. */
    PASS(WriteLabel(one, 4) && [Walk(red) count] == 0,
         "a label changed since the last search is seen by the next one")
    GWSearchSpec *blue = NameSpec(labelRoot, @"");
    blue.rows = @[ [GWSearchRow rowWithCriterion:GWSearchLabel operator:GWSearchIs value:@4] ];
    PASS([Walk(blue) isEqual:@[ @"one.txt" ]], "and finds the file under its new label")
    RemoveFolder(labelRoot);
    END_SET("Q-C-0181 labels are read afresh for each search")

    START_SET("Q-C-0182 permission choices have stable numbers")
    GWSearchCriterion *perm = [GWSearchCriterion criterionWithIdentifier:GWSearchPermissions];
    PASS([[perm.choices subarrayWithRange:NSMakeRange(0, 3)] isEqual:(@[ @1, @2, @3 ])],
         "world-writable, setuid or setgid and executable-by-everyone are always 1, 2 and 3")
    PASS([[perm.choiceTitles objectAtIndex:0] isEqual:@"is world-writable"] &&
             [[perm.choiceTitles objectAtIndex:1] isEqual:@"is setuid or setgid"] &&
             [[perm.choiceTitles objectAtIndex:2] isEqual:@"is executable by everyone"],
         "each number keeps its meaning whatever else the system offers")
    PASS([perm.choices count] == [perm.choiceTitles count], "one title per number")
    /* A saved search stores the number, not the position in a pop-up. */
    GWSearchRow *stored = [GWSearchRow rowWithCriterion:GWSearchPermissions
                                               operator:GWSearchIs
                                                  value:@2];
    GWSearchRow *loaded = [GWSearchRow rowWithPropertyList:[stored propertyList]];
    PASS([loaded.value integerValue] == 2, "the number survives the saved form")
    END_SET("Q-C-0182 permission choices have stable numbers")
  }
  return 0;
}
