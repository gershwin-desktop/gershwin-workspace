/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GWSearchResultSet - the results of a search arrive in batches and
 * each file is listed once; a file or folder that goes away takes its rows
 * with it.  Headless. */

#import "GWSearchResultSet.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

#define A(...) [NSArray arrayWithObjects:__VA_ARGS__, nil]

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("results arrive once, in order");
  GWSearchResultSet *s = [[GWSearchResultSet new] autorelease];

  PASS([s count] == 0, "empty at first");
  PASS_EQUAL([s addPaths:A(@"/a/x", @"/b/y")], A(@"/a/x", @"/b/y"), "a batch is new");
  PASS_EQUAL([s addPaths:A(@"/b/y", @"/c/z", @"/c/z")], A(@"/c/z"),
             "only what was not there before, once");
  PASS_EQUAL([s paths], A(@"/a/x", @"/b/y", @"/c/z"), "in the order found");
  PASS([s containsPath:@"/c/z"], "found paths are known");
  PASS([s addPaths:nil] != nil && [[s addPaths:nil] count] == 0, "nothing adds nothing");
  END_SET("results arrive once, in order");

  START_SET("removing a folder removes what was found in it");
  GWSearchResultSet *s = [[GWSearchResultSet new] autorelease];

  [s addPaths:A(@"/d", @"/d/one", @"/d/sub/two", @"/dx", @"/e")];
  PASS_EQUAL([s removePathsAtOrBelow:A(@"/d")], A(@"/d", @"/d/one", @"/d/sub/two"),
             "the folder and everything below it");
  PASS_EQUAL([s paths], A(@"/dx", @"/e"), "a name that only starts the same stays");
  PASS([s containsPath:@"/d/one"] == NO, "removed paths are forgotten");
  PASS_EQUAL([s addPaths:A(@"/d/one")], A(@"/d/one"), "and can be found again");
  PASS([[s removePathsAtOrBelow:A(@"/nowhere")] count] == 0, "an unknown path removes nothing");
  [s addPaths:A(@"/f/a", @"/f/b/c", @"/g", @"/h/i")];
  PASS_EQUAL([s removePathsAtOrBelow:A(@"/f/b/", @"/h", @"/g/none")], A(@"/f/b/c", @"/h/i"),
             "several folders at once, a trailing slash or not");
  PASS_EQUAL([s paths], A(@"/dx", @"/e", @"/d/one", @"/f/a", @"/g"), "the rest stays in order");
  [s removeAllPaths];
  PASS([s count] == 0, "a new search starts empty");
  END_SET("removing a folder removes what was found in it");

  START_SET("tens of thousands of results");
  /* Each gone path was compared with every result: 20000 of 40000 took
   * about a minute.  Now each result is checked once against the set gone. */
  GWSearchResultSet *s = [[GWSearchResultSet new] autorelease];
  NSMutableArray *found = [NSMutableArray array];
  NSMutableArray *gone = [NSMutableArray array];
  NSDate *start;
  NSTimeInterval took;
  NSUInteger i;

  for (i = 0; i < 40000; i++) {
    NSString *path = [NSString stringWithFormat:@"/data/d%03lu/f%05lu", (unsigned long)(i % 400),
                                                (unsigned long)i];

    [found addObject:path];
    if (i % 2 == 0) {
      [gone addObject:path];
    }
  }
  [s addPaths:found];
  start = [NSDate date];
  PASS([[s removePathsAtOrBelow:gone] count] == 20000, "every path gone is removed");
  took = [[NSDate date] timeIntervalSinceDate:start];
  PASS([s count] == 20000, "and only those");
  PASS(took < 0.5, "removing 20000 of 40000 results takes %.3f s", took);
  END_SET("tens of thousands of results");

  [arp release];
  return 0;
}
