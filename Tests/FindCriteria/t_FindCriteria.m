/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#import "GWFindCriteria.h"
#import "GWSavedSearch.h"
#include <stdlib.h>

static NSString *
raw(NSDictionary *criteria)
{
  NSString *err = nil;
  NSArray *one = [NSArray arrayWithObject: @"/Users/x"];

  return [[GWFindCriteria savedSearchForCriteria: criteria searchPaths: one
                                       recursive: YES error: &err] rawQuery];
}

static NSDictionary *
d(NSString *module, NSDictionary *c)
{
  return [NSDictionary dictionaryWithObject: c forKey: module];
}

int main(void)
{
  CREATE_AUTORELEASE_POOL(arp);
  NSString *err = nil;
  NSArray *one = [NSArray arrayWithObject: @"/Users/x"];
  GWSavedSearch *s;
  NSDictionary *na;
  NSArray *two;

  setenv("TZ", "UTC", 1);
  [NSTimeZone setDefaultTimeZone: [NSTimeZone timeZoneWithName: @"UTC"]];

  #define N(how, text) d(@"FModuleName", [NSDictionary dictionaryWithObjectsAndKeys: \
    [NSNumber numberWithInt: how], @"how", text, @"what", nil])
  PASS_EQUAL(raw(N(0, @"foo")), @"kMDItemFSName == \"*foo*\"", "contains");
  PASS_EQUAL(raw(N(1, @"foo")), @"kMDItemFSName == \"foo\"", "is");
  PASS_EQUAL(raw(N(2, @"foo")), @"kMDItemFSName != \"*foo*\"", "not contains");
  PASS_EQUAL(raw(N(3, @"foo")), @"kMDItemFSName == \"foo*\"", "starts");
  PASS_EQUAL(raw(N(4, @"foo")), @"kMDItemFSName == \"*foo\"", "ends");
  PASS(raw(N(0, @"a*b")) == nil, "wildcard in the text refused");

  /* the module compares size >> 10 */
  PASS_EQUAL(raw(d(@"FModuleSize", [NSDictionary dictionaryWithObjectsAndKeys:
    [NSNumber numberWithInt: 0], @"how", [NSNumber numberWithLong: 5], @"what", nil])),
    @"kMDItemFSSize >= 6144", "greater than 5 KB means at least 6 KB");
  PASS_EQUAL(raw(d(@"FModuleSize", [NSDictionary dictionaryWithObjectsAndKeys:
    [NSNumber numberWithInt: 1], @"how", [NSNumber numberWithLong: 5], @"what", nil])),
    @"kMDItemFSSize < 5120", "less than 5 KB");

  PASS_EQUAL(raw(d(@"FModuleKind", [NSDictionary dictionaryWithObjectsAndKeys:
    [NSNumber numberWithInt: 0], @"how", [NSNumber numberWithInt: 1], @"what", nil])),
    @"kMDItemContentTypeTree == 'public.folder'", "folders");
  PASS_EQUAL(raw(d(@"FModuleKind", [NSDictionary dictionaryWithObjectsAndKeys:
    [NSNumber numberWithInt: 1], @"how", [NSNumber numberWithInt: 4], @"what", nil])),
    @"kMDItemContentTypeTree != 'com.apple.application'", "not applications");
  PASS(raw(d(@"FModuleKind", [NSDictionary dictionaryWithObjectsAndKeys:
    [NSNumber numberWithInt: 0], @"how", [NSNumber numberWithInt: 3], @"what", nil]))
    == nil, "links have no equivalent");

  /* dates */
  PASS_EQUAL(raw(d(@"FModuleModDate", [NSDictionary dictionaryWithObjectsAndKeys:
    [NSNumber numberWithInt: 1], @"how", [NSNumber numberWithDouble: 604800], @"limit",
    [NSDate date], @"date", nil])),
    @"kMDItemContentModificationDate >= $time.now(-604800)", "within a week");
  PASS_EQUAL(raw(d(@"FModuleCrDate", [NSDictionary dictionaryWithObjectsAndKeys:
    [NSNumber numberWithInt: 0], @"how", [NSDate date], @"date", nil])),
    @"kMDItemFSCreationDate >= $time.today", "today");
  {
    NSDate *day = [NSDate dateWithString: @"2009-10-05 15:00:00 +0000"];
    double mid = [[NSDate dateWithString: @"2009-10-05 00:00:00 +0000"]
                  timeIntervalSinceReferenceDate];

    PASS_EQUAL(raw(d(@"FModuleModDate", [NSDictionary dictionaryWithObjectsAndKeys:
      [NSNumber numberWithInt: 2], @"how", day, @"date", nil])),
      ([NSString stringWithFormat: @"kMDItemContentModificationDate < %.6f", mid]),
      "before a day");
    PASS_EQUAL(raw(d(@"FModuleModDate", [NSDictionary dictionaryWithObjectsAndKeys:
      [NSNumber numberWithInt: 3], @"how", day, @"date", nil])),
      ([NSString stringWithFormat: @"kMDItemContentModificationDate >= %.6f",
        mid + 86400]), "after a day");
    PASS_EQUAL(raw(d(@"FModuleModDate", [NSDictionary dictionaryWithObjectsAndKeys:
      [NSNumber numberWithInt: 4], @"how", day, @"date", nil])),
      ([NSString stringWithFormat:
        @"(kMDItemContentModificationDate >= %.6f && "
        @"kMDItemContentModificationDate < %.6f)", mid, mid + 86400]),
      "exactly a day");
  }

  /* label (Finder colour number) and tags */
  #define LB(how, num) d(@"FModuleLabel", [NSDictionary dictionaryWithObjectsAndKeys: \
    [NSNumber numberWithInt: how], @"how", [NSNumber numberWithInt: num], @"what", nil])
  #define TG(how, text) d(@"FModuleTags", [NSDictionary dictionaryWithObjectsAndKeys: \
    [NSNumber numberWithInt: how], @"how", text, @"what", nil])
  PASS_EQUAL(raw(LB(0, 6)), @"kMDItemFSLabel == 6", "label is red");
  PASS_EQUAL(raw(LB(1, 6)), @"kMDItemFSLabel != 6", "label is not red");
  PASS_EQUAL(raw(LB(0, 0)), @"kMDItemFSLabel == 0", "no label");
  PASS(raw(LB(0, 8)) == nil, "no colour 8");
  PASS_EQUAL(raw(TG(0, @"Taxes")), @"kMDItemUserTags == \"Taxes\"", "tag is");
  PASS_EQUAL(raw(TG(1, @"ax")), @"kMDItemUserTags == \"*ax*\"", "tag contains");
  PASS(raw(TG(0, @"a*b")) == nil, "wildcard in a tag refused");
  PASS(raw(TG(0, @"")) == nil, "empty tag refused");
  s = [GWFindCriteria savedSearchForCriteria: LB(0, 6)
                                 searchPaths: one recursive: YES error: &err];
  PASS_EQUAL([s mdkQueryStringAtDate: [NSDate date]],
             @"GSMDItemFSLabel == \"6\"", "the label search reads back");

  /* what cannot be expressed is named */
  s = [GWFindCriteria
      savedSearchForCriteria:d(@"FModuleOwner", [NSDictionary dictionaryWithObject:@"x"
                                                                            forKey:@"what"])
                 searchPaths:one
                   recursive:YES
                       error:&err];
  PASS(s == nil && [err rangeOfString:@"FModuleOwner"].location != NSNotFound,
       "the owner is refused by name");

  /* what a folder window's search adds */
  PASS_EQUAL(raw(d(@"FModuleContents", [NSDictionary dictionaryWithObject:@"tax" forKey:@"what"])),
             @"kMDItemTextContent == \"*tax*\"cd", "contents, as a search field means them");
  PASS_EQUAL(
      raw(d(@"FModuleName",
            [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:0], @"how", @"foo",
                                                       @"what", [NSNumber numberWithBool:YES],
                                                       @"caseInsensitive", nil])),
      @"kMDItemFSName == \"*foo*\"cd", "a name without case");
#define K(what)                                                                                    \
  d(@"FModuleKind",                                                                                \
    [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:0], @"how",                 \
                                               [NSNumber numberWithInt:what], @"what", nil])
  PASS_EQUAL(raw(K(5)), @"kMDItemContentTypeTree == 'public.image'", "images");
  PASS_EQUAL(raw(K(6)), @"kMDItemContentTypeTree == 'public.movie'", "movies");
  PASS_EQUAL(raw(K(7)), @"kMDItemContentTypeTree == 'public.audio'", "music");
  PASS_EQUAL(raw(K(8)),
             @"(kMDItemContentTypeTree == 'public.text' || kMDItemContentTypeTree == "
             @"'com.adobe.pdf' || kMDItemContentTypeTree == 'public.composite-content')",
             "documents");
  PASS_EQUAL(raw(d(@"FModuleModDate",
                   [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:4], @"how",
                                                              [NSNumber numberWithInt:1],
                                                              @"daysAgo", nil])),
             @"(kMDItemContentModificationDate >= $time.today(-1) && "
             @"kMDItemContentModificationDate < $time.today(0))",
             "a day some days ago stays relative");
  s = [GWFindCriteria savedSearchForCriteria:K(8) searchPaths:one recursive:YES error:&err];
  PASS([s mdkQueryStringAtDate:[NSDate date]] != nil, "the documents query reads back");
  na = N(0, @"a");
  PASS([GWFindCriteria savedSearchForCriteria: na searchPaths: one
                                    recursive: NO error: &err] == nil
       && [err rangeOfString: @"one folder level"].location != NSNotFound,
       "non recursive refused");
  two = [NSArray arrayWithObjects: @"/a", @"/b", nil];
  PASS([GWFindCriteria savedSearchForCriteria: na searchPaths: two
                                    recursive: YES error: &err] == nil,
       "several folders refused");
  PASS([GWFindCriteria savedSearchForCriteria: [NSDictionary dictionary]
                                  searchPaths: one recursive: YES error: &err] == nil,
       "nothing to search for");

  /* scope and the file written */
  s = [GWFindCriteria savedSearchForCriteria: N(0, @"a")
                                 searchPaths: [NSArray arrayWithObject: @"/"]
                                   recursive: YES error: &err];
  PASS_EQUAL([s scopes], [NSArray arrayWithObject: @"kMDQueryScopeComputer"],
             "the root folder is the whole computer");
  s = [GWFindCriteria savedSearchForCriteria:
       [NSDictionary dictionaryWithObjectsAndKeys:
        [NSDictionary dictionaryWithObjectsAndKeys:
         [NSNumber numberWithInt: 0], @"how", @"foo", @"what", nil], @"FModuleName",
        [NSDictionary dictionaryWithObjectsAndKeys:
         [NSNumber numberWithInt: 1], @"how", [NSNumber numberWithInt: 1], @"what", nil],
        @"FModuleKind", nil]
                                 searchPaths: one recursive: YES error: &err];
  PASS_EQUAL([s rawQuery],
             @"kMDItemContentTypeTree != 'public.folder' && kMDItemFSName == \"*foo*\"",
             "modules are joined with and in module name order");
  PASS([s mdkQueryStringAtDate: [NSDate date]] != nil
       && [[s unsupportedTerms] count] == 0,
       "what the Find window writes, the reader understands");
  PASS([[[s propertyList] objectForKey: @"SearchCriteria"]
        objectForKey: @"CurrentFolderPath"] != nil, "Finder's mandatory criteria");
  /* a smart folder read back into the rows of a search bar */
  {
    NSArray *cases = [NSArray
        arrayWithObjects:
            d(@"FModuleName",
              [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:0], @"how", @"foo",
                                                         @"what", [NSNumber numberWithBool:YES],
                                                         @"caseInsensitive", nil]),
            d(@"FModuleName",
              [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:3], @"how", @"ab",
                                                         @"what", nil]),
            d(@"FModuleContents", [NSDictionary dictionaryWithObject:@"tax" forKey:@"what"]), K(5),
            K(1),
            d(@"FModuleKind",
              [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:1], @"how",
                                                         [NSNumber numberWithInt:4], @"what", nil]),
            d(@"FModuleSize",
              [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:0], @"how",
                                                         [NSNumber numberWithLongLong:10], @"what",
                                                         nil]),
            d(@"FModuleSize",
              [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:1], @"how",
                                                         [NSNumber numberWithLongLong:7], @"what",
                                                         nil]),
            d(@"FModuleModDate", [NSDictionary dictionaryWithObject:[NSNumber numberWithInt:0]
                                                             forKey:@"how"]),
            d(@"FModuleModDate",
              [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:4], @"how",
                                                         [NSNumber numberWithInt:1], @"daysAgo",
                                                         nil]),
            d(@"FModuleCrDate",
              [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:1], @"how",
                                                         [NSNumber numberWithDouble:604800],
                                                         @"limit", nil]),
            d(@"FModuleLabel",
              [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:0], @"how",
                                                         [NSNumber numberWithInt:6], @"what", nil]),
            d(@"FModuleTags",
              [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:1], @"how",
                                                         @"work", @"what", nil]),
            nil];
    NSDictionary *criteria;

    for (criteria in cases) {
      NSString *module = [[criteria allKeys] lastObject];
      GWSavedSearch *back = [GWFindCriteria savedSearchForCriteria:criteria
                                                       searchPaths:one
                                                         recursive:YES
                                                             error:&err];
      NSArray *rows = [GWFindCriteria rowsForSavedSearch:back error:&err];
      NSDictionary *row = [rows lastObject];
      NSMutableDictionary *want = [[[criteria objectForKey:module] mutableCopy] autorelease];

      if ([module isEqual:@"FModuleName"] && [want objectForKey:@"caseInsensitive"] == nil) {
        [want setObject:[NSNumber numberWithBool:NO] forKey:@"caseInsensitive"];
      }
      PASS([rows count] == 1 && [[row objectForKey:@"module"] isEqual:module] &&
               [[row objectForKey:@"criteria"] isEqual:want],
           "%s reads back as %s", [[back rawQuery] UTF8String], [[want description] UTF8String]);
    }
  }
  {
    NSCalendarDate *day = [NSCalendarDate dateWithYear:2026
                                                 month:3
                                                   day:4
                                                  hour:0
                                                minute:0
                                                second:0
                                              timeZone:nil];
    NSDictionary *c =
        d(@"FModuleModDate", [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:2],
                                                                        @"how", day, @"date", nil]);
    GWSavedSearch *back = [GWFindCriteria savedSearchForCriteria:c
                                                     searchPaths:one
                                                       recursive:YES
                                                           error:&err];
    NSDictionary *row = [[GWFindCriteria rowsForSavedSearch:back error:&err] lastObject];
    NSDictionary *got = [row objectForKey:@"criteria"];

    PASS([[got objectForKey:@"how"] intValue] == 2 &&
             [[got objectForKey:@"date"] timeIntervalSinceDate:day] == 0,
         "a day before reads back as that day");
  }
  s = [GWSavedSearch savedSearchWithRawQuery:@"(true) && (kMDItemDisplayName = \"*tax*\"cdw) && "
                                             @"(kMDItemContentTypeTree = \"public.image\")"
                                      scopes:nil];
  PASS([[GWFindCriteria rowsForSavedSearch:s error:&err] count] == 2,
       "a smart folder another file manager wrote reads back");
  err = nil;
  s = [GWSavedSearch savedSearchWithRawQuery:@"kMDItemFSOwnerUser == \"x\"" scopes:nil];
  PASS([GWFindCriteria rowsForSavedSearch:s error:&err] == nil &&
           [err rangeOfString:@"kMDItemFSOwnerUser"].location != NSNotFound,
       "an attribute no row can show is named");
  s = [GWSavedSearch savedSearchWithRawQuery:@"kMDItemFSName == \"a*\" && kMDItemFSName == \"*b\""
                                      scopes:nil];
  PASS([GWFindCriteria rowsForSavedSearch:s error:&err] == nil,
       "two names need two rows of one kind, which a search bar has not");

  /* any other attribute the index holds, through the metadata row */
#define A(attr, how, text)                                                                         \
  d(@"FModuleAttribute", [NSDictionary dictionaryWithObjectsAndKeys:attr, @"attribute",            \
                                                                    [NSNumber numberWithInt:how],  \
                                                                    @"how", text, @"what", nil])
  PASS_EQUAL(raw(A(@"GSMDItemAcquisitionModel", 0, @"Canon")),
             @"kMDItemAcquisitionModel == \"*Canon*\"c", "an attribute contains the text");
  PASS_EQUAL(raw(A(@"GSMDItemAcquisitionModel", 1, @"Canon")),
             @"kMDItemAcquisitionModel == \"Canon\"c", "an attribute is the text");
  PASS_EQUAL(raw(A(@"GSMDItemAuthors", 2, @"Ada")), @"kMDItemAuthors == \"Ada*\"c",
             "an attribute begins with the text");
  PASS_EQUAL(raw(A(@"GSMDItemAuthors", 3, @"Ada")), @"kMDItemAuthors == \"*Ada\"c",
             "an attribute ends with the text");
  PASS_EQUAL(raw(A(@"GSMDItemISOSpeed", 0, @"400")), @"kMDItemISOSpeed == 400",
             "a number attribute is the number");
  PASS_EQUAL(raw(A(@"GSMDItemISOSpeed", 1, @"400")), @"kMDItemISOSpeed < 400",
             "a number attribute is less than the number");
  PASS_EQUAL(raw(A(@"GSMDItemFNumber", 2, @"2.8")), @"kMDItemFNumber > 2.8",
             "a number attribute is greater than the number");
  PASS(raw(A(@"GSMDItemISOSpeed", 0, @"fast")) == nil, "a number attribute needs a number");
  PASS(raw(A(@"GSMDItemAcquisitionModel", 0, @"a*b")) == nil, "wildcard in the value refused");
  PASS(raw(A(@"GSMDItemFSOwnerUser", 0, @"tester")) == nil,
       "an attribute the index does not hold is refused");
  {
    NSDictionary *row;

    s = [GWSavedSearch savedSearchWithRawQuery:@"kMDItemAcquisitionModel == \"*Canon*\"c"
                                        scopes:nil];
    row = [[GWFindCriteria rowsForSavedSearch:s error:&err] lastObject];
    PASS_EQUAL([row objectForKey:@"module"], @"FModuleAttribute",
               "a smart folder's other attribute reads back as the metadata row");
    PASS_EQUAL([row objectForKey:@"criteria"],
               ([[A(@"GSMDItemAcquisitionModel", 0, @"Canon") allValues] lastObject]),
               "with the attribute, the comparison and the text");
    s = [GWSavedSearch savedSearchWithRawQuery:@"kMDItemISOSpeed > 400" scopes:nil];
    row = [[GWFindCriteria rowsForSavedSearch:s error:&err] lastObject];
    PASS_EQUAL([row objectForKey:@"criteria"],
               ([[A(@"GSMDItemISOSpeed", 2, @"400") allValues] lastObject]),
               "a number comparison reads back");
    s = [GWSavedSearch savedSearchWithRawQuery:@"kMDItemISOSpeed >= 400" scopes:nil];
    PASS([GWFindCriteria rowsForSavedSearch:s error:&err] == nil,
         "a comparison the row does not offer is refused");
  }

  RELEASE(arp);
  return 0;
}
