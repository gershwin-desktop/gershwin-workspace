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
  PASS_EQUAL([s removePathsAtOrBelow:@"/d"], A(@"/d", @"/d/one", @"/d/sub/two"),
             "the folder and everything below it");
  PASS_EQUAL([s paths], A(@"/dx", @"/e"), "a name that only starts the same stays");
  PASS([s containsPath:@"/d/one"] == NO, "removed paths are forgotten");
  PASS_EQUAL([s addPaths:A(@"/d/one")], A(@"/d/one"), "and can be found again");
  PASS([[s removePathsAtOrBelow:@"/nowhere"] count] == 0, "an unknown path removes nothing");
  [s removeAllPaths];
  PASS([s count] == 0, "a new search starts empty");
  END_SET("removing a folder removes what was found in it");

  [arp release];
  return 0;
}
