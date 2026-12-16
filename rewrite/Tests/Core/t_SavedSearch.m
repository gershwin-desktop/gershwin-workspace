/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Saved searches (Search.md 1.6): the property list, the raw query both
 * ways, the refusals of S-SRCH-501 to S-SRCH-503. */

#import "CoreTestSupport.h"
#import "GWSavedSearch.h"
#import "Testing.h"

static GWSearchSpec *Spec(NSString *scope, NSString *text, NSArray *rows)
{
  GWSearchSpec *spec = [[[GWSearchSpec alloc] init] autorelease];
  spec.scope = scope;
  spec.text = text;
  spec.rows = rows;
  return spec;
}

static GWSearchRow *R(NSString *criterion, NSString *op, id value)
{
  return [GWSearchRow rowWithCriterion:criterion operator:op value:value];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *folder = MakeTempFolder();
  NSString *error = nil;

  START_SET("raw query")
  NSArray *three = @[
    R(GWSearchSize, GWSearchGreaterThan, @3000), R(GWSearchKind, GWSearchIs, @"image"),
    R(GWSearchLabel, GWSearchIsNot, @6)
  ];
  GWSearchSpec *spec = Spec(GWSearchScopeComputer, @"rep\"ort", three);
  NSString *raw = [GWSavedSearch rawQueryOfSpec:spec error:&error];
  PASS_EQUAL(raw,
             @"(kMDItemFSSize > 2048) && (kMDItemContentTypeTree == \"public.image\") && "
             @"(kMDItemFSLabel != 6) && (kMDItemFSName == \"*rep\\\"ort*\"cd)",
             "S-SRCH-504 rows become comparisons; size in whole kilobytes, text escaped")
  NSArray *rows = [GWSavedSearch rowsOfRawQuery:raw error:&error];
  PASS([rows count] == 4 && [[[rows lastObject] value] isEqual:@"rep\"ort"] &&
           [[[rows lastObject] op] isEqual:GWSearchContains],
       "and read back into rows")
  PASS([[GWSavedSearch scopesOfSpec:spec] isEqual:@[ @"kMDQueryScopeComputer" ]] &&
           [[GWSavedSearch scopesOfSpec:Spec(NSHomeDirectory(), @"x", nil)]
               isEqual:[NSArray arrayWithObject:@"kMDQueryScopeHome"]] &&
           [[GWSavedSearch scopesOfSpec:Spec(@"/tmp", @"x", nil)]
               isEqual:[NSArray arrayWithObject:@"/tmp"]],
       "S-SRCH-502 scopes are the computer, the home folder or a path")
  NSArray *spans = @[
    R(GWSearchDateModified, GWSearchWithin, @"2w"), R(GWSearchDateCreated, GWSearchToday, nil)
  ];
  NSString *dates = [GWSavedSearch rawQueryOfSpec:Spec(GWSearchScopeComputer, @"", spans)
                                            error:&error];
  PASS_EQUAL(dates,
             @"(kMDItemFSContentChangeDate >= $time.now(-1209600)) && "
             @"(kMDItemFSCreationDate >= $time.today)",
             "S-SRCH-504 relative dates stay relative")
  rows = [GWSavedSearch rowsOfRawQuery:dates error:&error];
  PASS([[[rows firstObject] value] isEqual:@"2w"] && [[[rows lastObject] op] isEqual:GWSearchToday],
       "and come back as the same spans")
  NSDate *day = [NSDate dateWithTimeIntervalSince1970:1700000000];
  NSString *exact =
      [GWSavedSearch rawQueryOfSpec:Spec(GWSearchScopeComputer, @"",
                                         @[ R(GWSearchDateModified, GWSearchExactly, day) ])
                              error:&error];
  rows = [GWSavedSearch rowsOfRawQuery:exact error:&error];
  NSDate *start = nil, *end = nil, *start2 = nil, *end2 = nil;
  GWSearchDateRange(R(GWSearchDateModified, GWSearchExactly, day), [NSDate date], &start, &end);
  GWSearchDateRange([rows firstObject], [NSDate date], &start2, &end2);
  PASS([rows count] == 1 && [start isEqual:start2] && [end isEqual:end2],
       "an exact day is two bounds that read back as that day")
  END_SET("raw query")

  START_SET("refusals")
  error = nil;
  PASS([GWSavedSearch rawQueryOfSpec:Spec(GWSearchScopeComputer, @"",
                                          @[ R(GWSearchOwner, GWSearchIs, @"root") ])
                               error:&error] == nil &&
           [error rangeOfString:@"Owner"].location != NSNotFound,
       "S-SRCH-503 an owner row cannot be saved, and the reason names it")
  error = nil;
  PASS([GWSavedSearch rawQueryOfSpec:Spec(GWSearchScopeComputer, @"a*b", @[])
                               error:&error] == nil &&
           error != nil,
       "S-SRCH-503 text with a wildcard cannot be saved")
  PASS([GWSavedSearch rawQueryOfSpec:Spec(GWSearchScopeComputer, @"",
                                          @[ R(GWSearchKind, GWSearchIs, @"tool") ])
                               error:&error] == nil,
       "S-SRCH-503 a kind without a content type cannot be saved")
  PASS([GWSavedSearch rowsOfRawQuery:@"(kMDItemFSName == \"a*\"cd) || (kMDItemFSSize > 1)"
                               error:&error] == nil,
       "S-SRCH-503 an or of terms is not shown")
  PASS([GWSavedSearch rowsOfRawQuery:@"(kMDItemAuthors == \"x\")" error:&error] == nil &&
           [error rangeOfString:@"kMDItemAuthors"].location != NSNotFound,
       "S-SRCH-503 an unknown attribute is reported by name")
  NSDictionary *newer = @{@"CompatibleVersion" : @2, @"RawQuery" : @""};
  PASS([GWSavedSearch specWithPropertyList:newer error:&error] == nil,
       "S-SRCH-501 a newer format is refused")
  NSDictionary *network = @{
    @"RawQuery" : @"(kMDItemFSName == \"x\"cd)",
    @"RawQueryDict" : @{ @"SearchScopes" : @[ @"kMDQueryScopeNetwork" ] }
  };
  PASS([GWSavedSearch specWithPropertyList:network error:&error] == nil,
       "S-SRCH-502 a network scope is not supported")
  END_SET("refusals")

  START_SET("file")
  NSString *path = [folder stringByAppendingPathComponent:@"Big.savedSearch"];
  GWSearchSpec *spec = Spec(folder, @"notes", @[ R(GWSearchSize, GWSearchGreaterThan, @4096) ]);
  PASS([GWSavedSearch writeSpec:spec toFile:path error:&error], "a search is written")
  NSString *text = [NSString stringWithContentsOfFile:path
                                             encoding:NSUTF8StringEncoding
                                                error:NULL];
  PASS([text hasPrefix:@"<?xml"], "S-SRCH-500 as an XML property list")
  NSDictionary *plist = [NSDictionary dictionaryWithContentsOfFile:path];
  PASS([[plist objectForKey:@"CompatibleVersion"] integerValue] == 1 &&
           [[plist objectForKey:@"RawQuery"] length] > 0 &&
           [[[plist objectForKey:@"RawQueryDict"] objectForKey:@"SearchScopes"]
               isEqual:@[ folder ]] &&
           [plist objectForKey:@"SearchCriteria"] != nil,
       "S-SRCH-500 with version, raw query, scopes and criteria")
  GWSearchSpec *back = [GWSavedSearch specWithContentsOfFile:path error:&error];
  PASS([back.text isEqual:@"notes"] && [back.scope isEqual:folder] && [back.rows count] == 1,
       "it opens as it was saved")
  NSMutableDictionary *foreign = [plist mutableCopy];
  [foreign removeObjectForKey:@"WorkspaceQuery"];
  back = [GWSavedSearch specWithPropertyList:foreign error:&error];
  PASS([back.text isEqual:@"notes"] && back.match == GWSearchMatchName && [back.rows count] == 1 &&
           [[[back.rows firstObject] criterion] isEqual:GWSearchSize],
       "S-SRCH-504 a file of another program opens from its raw query, the name as field text")
  [foreign release];
  END_SET("file")

  START_SET("S-SRCH-506 live search folders")
  NSDictionary *nameRow = @{@"what" : @"draft", @"how" : @3, @"caseInsensitive" : @YES};
  NSDictionary *info = @{
    @"searchpaths" : @[ folder ],
    @"criteria" : @{ @"FModuleName" : nameRow, @"FModuleContents" : @{ @"what" : @"budget" } }
  };
  NSString *why = nil;
  GWSearchSpec *spec = [GWSavedSearch specWithLiveSearchFolderInfo:info error:&why];
  /* The modules are read in name order, so contents comes first. */
  GWSearchRow *first = [spec.rows lastObject];
  GWSearchRow *second = [spec.rows firstObject];
  PASS([spec.scope isEqual:folder] && [spec.rows count] == 2 &&
           [first.criterion isEqual:GWSearchName] && [first.op isEqual:GWSearchStartsWith] &&
           [first.value isEqual:@"draft"] && [second.criterion isEqual:GWSearchContents] &&
           [second.op isEqual:GWSearchContains] && [second.value isEqual:@"budget"],
       "a name and a contents module become a Name and a Contents row in the one folder")
  NSArray *hows = @[ GWSearchContains, GWSearchIs, GWSearchNotContains ];
  BOOL every = YES;
  for (NSUInteger how = 0; how < [hows count]; how++) {
    NSDictionary *row = @{@"what" : @"x", @"how" : @(how), @"caseInsensitive" : @YES};
    GWSearchSpec *one = [GWSavedSearch specWithLiveSearchFolderInfo:@{
      @"searchpaths" : @[ folder ],
      @"criteria" : @{ @"FModuleName" : row }
    }
                                                              error:NULL];
    every = every && [[[one.rows firstObject] op] isEqual:[hows objectAtIndex:how]];
  }
  PASS(every, "the name operators 0 to 2 are contains, is and does not contain")
  NSDictionary *caseRow = @{@"what" : @"x", @"how" : @0, @"caseInsensitive" : @NO};
  NSDictionary *caseInfo =
      @{@"searchpaths" : @[ folder ],
        @"criteria" : @{ @"FModuleName" : caseRow }};
  BOOL refused = [GWSavedSearch specWithLiveSearchFolderInfo:caseInfo error:NULL] == nil;
  PASS(refused, "a case-sensitive name search does not convert")
  NSDictionary *twoFolders =
      @{@"searchpaths" : @[ folder, @"/tmp" ],
        @"criteria" : info[@"criteria"]};
  NSDictionary *flat =
      @{@"searchpaths" : @[ folder ],
        @"recursion" : @NO,
        @"criteria" : info[@"criteria"]};
  NSDictionary *sizes = @{@"searchpaths" : @[ folder ], @"criteria" : @{ @"FModuleSize" : @{} }};
  why = nil;
  refused = [GWSavedSearch specWithLiveSearchFolderInfo:twoFolders error:NULL] == nil &&
            [GWSavedSearch specWithLiveSearchFolderInfo:flat error:NULL] == nil &&
            [GWSavedSearch specWithLiveSearchFolderInfo:sizes error:&why] == nil &&
            [why length] > 0;
  PASS(refused, "two folders, no recursion or another module do not convert, with a reason")

  NSString *lsf = [folder stringByAppendingPathComponent:@"Drafts.lsf"];
  NSString *bad = [folder stringByAppendingPathComponent:@"Sizes.lsf"];
  NSString *into = [folder stringByAppendingPathComponent:@"Saved Searches"];
  [[NSFileManager defaultManager] createDirectoryAtPath:lsf
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  [[NSFileManager defaultManager] createDirectoryAtPath:bad
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  [[NSFileManager defaultManager] createDirectoryAtPath:into
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  [info writeToFile:[lsf stringByAppendingPathComponent:@"lsf.info"] atomically:YES];
  [sizes writeToFile:[bad stringByAppendingPathComponent:@"lsf.info"] atomically:YES];
  [@"taken" writeToFile:[into stringByAppendingPathComponent:@"Drafts.savedSearch"]
             atomically:YES
               encoding:NSUTF8StringEncoding
                  error:NULL];
  NSArray *made = [GWSavedSearch convertLiveSearchFolders:@[ lsf, bad ] intoFolder:into];
  NSString *expected = [into stringByAppendingPathComponent:@"Drafts 2.savedSearch"];
  BOOL converted = [made count] == 1 && [[made firstObject] isEqual:expected] &&
                   [[GWSavedSearch specWithContentsOfFile:expected error:NULL].rows count] == 2;
  PASS(converted,
       "a folder that converts is written under a free name; one that does not is skipped")
  PASS([[NSFileManager defaultManager] fileExistsAtPath:bad],
       "a live search folder that does not convert is left as it is")
  END_SET("S-SRCH-506 live search folders")

  RemoveFolder(folder);
  [pool release];
  return 0;
}
