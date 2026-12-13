/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GWSearchQuery - what a folder window's search asks the search modules
 * for: the search field's text, the criteria rows, the scope, the sidebar
 * searches and their days, and the round trip through a smart folder.
 * Headless. */

#import "GWSearchQuery.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

static NSDate *localDate(int y, int mo, int d, int h, int mi)
{
  NSDateComponents *c = [[NSDateComponents new] autorelease];

  [c setYear:y];
  [c setMonth:mo];
  [c setDay:d];
  [c setHour:h];
  [c setMinute:mi];
  return [[NSCalendar currentCalendar] dateFromComponents:c];
}

static NSDictionary *row(NSString *module, NSDictionary *criteria)
{
  return [NSDictionary dictionaryWithObjectsAndKeys:module, GWSearchRowModuleKey, criteria,
                                                    GWSearchRowCriteriaKey, nil];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSDate *now = localDate(2026, 12, 11, 15, 30);
  GWSearchQuery *q;
  NSDictionary *c;
  NSDictionary *name;

  START_SET("the search field searches names, ignoring case");
  q = [GWSearchQuery queryInFolder:@"/home/u"];
  PASS([q hasCriteria] == NO, "an empty query has nothing to search for");
  PASS([q engineCriteriaAtDate:now] == nil, "and gives the engine nothing");
  [q setText:@"Notes"];
  c = [q engineCriteriaAtDate:now];
  name = [c objectForKey:@"FModuleName"];
  PASS([c count] == 1, "one module is asked");
  PASS_EQUAL([name objectForKey:@"what"], @"Notes", "for the typed text");
  PASS([[name objectForKey:@"how"] intValue] == 0, "names containing it");
  PASS([[name objectForKey:@"caseInsensitive"] boolValue], "without case");
  PASS_EQUAL([q searchPaths], [NSArray arrayWithObject:@"/home/u"], "in the folder");
  PASS([[q excludedPaths] count] == 0, "entering every folder below it");
  END_SET("the search field searches names, ignoring case");

  START_SET("Contents searches inside the files");
  /* A set's objects go with its pool, so each set makes its own query. */
  q = [GWSearchQuery queryInFolder:@"/home/u"];
  [q setText:@"Notes"];
  [q setMatch:GWSearchMatchContents];
  c = [q engineCriteriaAtDate:now];
  PASS([c objectForKey:@"FModuleName"] == nil, "not the names");
  PASS_EQUAL([[c objectForKey:@"FModuleContents"] objectForKey:@"what"], @"Notes",
             "the contents module gets the text");
  [q setText:@"   "];
  PASS([q hasCriteria] == NO, "blank text is no search");
  END_SET("Contents searches inside the files");

  START_SET("criteria rows add to the text");
  q = [GWSearchQuery queryInFolder:@"/home/u"];
  [q setText:@"report"];
  [q setRows:[NSArray
                 arrayWithObject:row(@"FModuleSize",
                                     [NSDictionary
                                         dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:10],
                                                                      @"what",
                                                                      [NSNumber numberWithInt:0],
                                                                      @"how", nil])]];
  c = [q engineCriteriaAtDate:now];
  PASS([c count] == 2, "both the text and the row");
  PASS([[[c objectForKey:@"FModuleSize"] objectForKey:@"what"] intValue] == 10,
       "the row's criteria as they are");
  [q setRows:[NSArray
                 arrayWithObject:row(@"FModuleName",
                                     [NSDictionary
                                         dictionaryWithObjectsAndKeys:@"re", @"what",
                                                                      [NSNumber numberWithInt:3],
                                                                      @"how", nil])]];
  c = [q engineCriteriaAtDate:now];
  PASS([[[c objectForKey:@"FModuleName"] objectForKey:@"how"] intValue] == 3,
       "a name row takes the place of the field's name criteria");
  [q setText:@""];
  PASS([q hasCriteria], "a row alone is a search");
  END_SET("criteria rows add to the text");

  START_SET("This Computer leaves out the kernel's file systems");
  q = [GWSearchQuery queryInFolder:@"/home/u"];
  [q setScope:GWSearchScopeComputer];
  PASS_EQUAL([q searchPaths], [NSArray arrayWithObject:@"/"], "starts at the root");
  PASS([[q excludedPaths] isEqual:GWSearchVirtualFileSystemPaths()], "skips the virtual ones");
#if defined(__linux__)
  PASS([GWSearchVirtualFileSystemPaths() containsObject:@"/proc"], "/proc is one of them");
  PASS([GWSearchVirtualFileSystemPaths() containsObject:@"/sys"], "/sys is one of them");
#endif
  PASS([GWSearchVirtualFileSystemPaths() containsObject:@"/dev"], "/dev is one of them");
  PASS_EQUAL([q folderPath], @"/home/u", "the folder is kept to switch back to");
  END_SET("This Computer leaves out the kernel's file systems");

  START_SET("days are calendar days");
  PASS_EQUAL(GWSearchStartOfDay(now), localDate(2026, 12, 11, 0, 0), "start of the day");
  PASS_EQUAL(GWSearchStartOfDay(localDate(2026, 12, 11, 0, 0)), localDate(2026, 12, 11, 0, 0),
             "midnight is its own start");
  END_SET("days are calendar days");

  START_SET("Today, Yesterday and Past Week stay relative");
  q = [GWSearchQuery builtInQuery:GWSearchBuiltInToday];
  PASS_EQUAL([q folderPath], NSHomeDirectory(), "the sidebar searches look in home");
  PASS([q scope] == GWSearchScopeFolder, "as a folder search");
  c = [[q engineCriteriaAtDate:now] objectForKey:@"FModuleModDate"];
  PASS([[c objectForKey:@"how"] intValue] == GWSearchDateToday, "Today is today");
  PASS([[c objectForKey:@"limit"] doubleValue] == -(15.5 * 3600), "since midnight of now");
  c = [[q engineCriteriaAtDate:[now addTimeInterval:3600]] objectForKey:@"FModuleModDate"];
  PASS([[c objectForKey:@"limit"] doubleValue] == -(16.5 * 3600), "of the time it runs at");

  q = [GWSearchQuery builtInQuery:GWSearchBuiltInYesterday];
  c = [[q engineCriteriaAtDate:now] objectForKey:@"FModuleModDate"];
  PASS([[c objectForKey:@"how"] intValue] == GWSearchDateExactly, "Yesterday is one day");
  PASS([[c objectForKey:@"date"] isKindOfClass:[NSCalendarDate class]],
       "as the calendar date the module compares with");
  PASS([[c objectForKey:@"date"] isEqualToDate:localDate(2026, 12, 10, 0, 0)], "the day before");
  c = [[q engineCriteriaAtDate:localDate(2027, 1, 1, 9, 0)] objectForKey:@"FModuleModDate"];
  PASS([[c objectForKey:@"date"] isEqualToDate:localDate(2026, 12, 31, 0, 0)], "across a year");

  q = [GWSearchQuery builtInQuery:GWSearchBuiltInPastWeek];
  c = [[q engineCriteriaAtDate:now] objectForKey:@"FModuleModDate"];
  PASS([[c objectForKey:@"how"] intValue] == GWSearchDateWithin, "Past Week is within");
  PASS([[c objectForKey:@"limit"] doubleValue] == 7 * 86400.0, "seven days");
  END_SET("Today, Yesterday and Past Week stay relative");

  START_SET("a date row's own date is made a calendar date");
  c = GWSearchResolvedCriteria(
      @"FModuleCrDate",
      [NSDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithInt:GWSearchDateBefore],
                                                 @"how", localDate(2026, 3, 1, 0, 0), @"date", nil],
      now);
  PASS([[c objectForKey:@"date"] isKindOfClass:[NSCalendarDate class]], "calendar date");
  PASS([[c objectForKey:@"date"] isEqualToDate:localDate(2026, 3, 1, 0, 0)], "same day");
  c = [NSDictionary dictionaryWithObject:@"x" forKey:@"what"];
  PASS(GWSearchResolvedCriteria(@"FModuleName", c, now) == c, "others stay as they are");
  END_SET("a date row's own date is made a calendar date");

  START_SET("kind groups");
  PASS(GWSearchKindForExtension(@"JPG") == GWSearchKindImage, "jpg is an image");
  PASS(GWSearchKindForExtension(@"png") == GWSearchKindImage, "png is an image");
  PASS(GWSearchKindForExtension(@"mkv") == GWSearchKindMovie, "mkv is a movie");
  PASS(GWSearchKindForExtension(@"flac") == GWSearchKindMusic, "flac is music");
  PASS(GWSearchKindForExtension(@"pdf") == GWSearchKindDocument, "pdf is a document");
  PASS(GWSearchKindForExtension(@"odt") == GWSearchKindDocument, "odt is a document");
  PASS(GWSearchKindForExtension(@"o") == GWSearchKindPlain, "an object file is none");
  PASS(GWSearchKindForExtension(@"") == GWSearchKindPlain, "no extension is none");
  c = [[[GWSearchQuery builtInQuery:GWSearchBuiltInAllImages] engineCriteriaAtDate:now]
      objectForKey:@"FModuleKind"];
  PASS([[c objectForKey:@"what"] intValue] == GWSearchKindImage, "All Images asks for images");
  PASS([[c objectForKey:@"how"] intValue] == 0, "that are images");
  c = [[[GWSearchQuery builtInQuery:GWSearchBuiltInAllMovies] engineCriteriaAtDate:now]
      objectForKey:@"FModuleKind"];
  PASS([[c objectForKey:@"what"] intValue] == GWSearchKindMovie, "All Movies asks for movies");
  c = [[[GWSearchQuery builtInQuery:GWSearchBuiltInAllDocuments] engineCriteriaAtDate:now]
      objectForKey:@"FModuleKind"];
  PASS([[c objectForKey:@"what"] intValue] == GWSearchKindDocument,
       "All Documents asks for documents");
  PASS_EQUAL([GWSearchQuery titleOfBuiltIn:GWSearchBuiltInPastWeek], @"Past Week", "titles");
  END_SET("kind groups");

  START_SET("a query survives a smart folder");
  q = [GWSearchQuery queryInFolder:@"/home/u/Documents"];
  [q setText:@"tax"];
  [q setMatch:GWSearchMatchContents];
  [q setRows:[NSArray arrayWithObject:[[[GWSearchQuery builtInQuery:GWSearchBuiltInYesterday] rows]
                                          objectAtIndex:0]]];
  {
    NSDictionary *pl = [q propertyList];
    NSData *data = [NSPropertyListSerialization dataFromPropertyList:pl
                                                              format:NSPropertyListXMLFormat_v1_0
                                                    errorDescription:NULL];
    GWSearchQuery *back;

    PASS(data != nil, "the query is a property list");
    back = [GWSearchQuery
        queryWithPropertyList:[NSPropertyListSerialization propertyListFromData:data
                                                               mutabilityOption:0
                                                                         format:NULL
                                                               errorDescription:NULL]];
    PASS(back != nil, "and reads back");
    PASS_EQUAL([back text], @"tax", "text");
    PASS([back match] == GWSearchMatchContents, "match");
    PASS_EQUAL([back folderPath], @"/home/u/Documents", "folder");
    PASS([back scope] == GWSearchScopeFolder, "scope");
    PASS_EQUAL([back engineCriteriaAtDate:now], [q engineCriteriaAtDate:now], "the same search");
  }
  PASS([GWSearchQuery queryWithPropertyList:[NSDictionary dictionary]] == nil,
       "an empty dictionary is no query");
  PASS([GWSearchQuery queryWithPropertyList:(id) @"x"] == nil, "nor is a string");
  END_SET("a query survives a smart folder");

  [arp release];
  return 0;
}
