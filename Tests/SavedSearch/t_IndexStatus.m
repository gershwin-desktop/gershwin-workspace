/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#include "MDKIndexStatus.m"
#import "Testing.h"
#import <Foundation/Foundation.h>

static NSDictionary *entry(NSString *path, BOOL indexed, NSArray *subpaths)
{
  return [NSDictionary
      dictionaryWithObjectsAndKeys:path, @"path", [NSNumber numberWithBool:indexed], @"indexed",
                                   subpaths ? subpaths : [NSArray array], @"subpaths", nil];
}

static BOOL covers(NSString *path, NSArray *status, NSArray *excluded)
{
  return MDKIndexCoversPaths([NSArray arrayWithObject:path], status, excluded);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSArray *none = [NSArray array];
  NSArray *docs = [NSArray arrayWithObject:entry(@"/home/u/Documents", YES, nil)];
  NSArray *pending = [NSArray arrayWithObject:entry(@"/home/u/Documents", NO, nil)];
  NSArray *nested =
      [NSArray arrayWithObject:entry(@"/home/u", YES,
                                     [NSArray arrayWithObject:entry(@"/home/u/Music", NO, nil)])];
  NSArray *nestedDone =
      [NSArray arrayWithObject:entry(@"/home/u", NO,
                                     [NSArray arrayWithObject:entry(@"/home/u/Music", YES, nil)])];
  NSArray *two = [NSArray arrayWithObjects:entry(@"/home/u/Documents", YES, nil),
                                           entry(@"/home/u/Pictures", YES, nil), nil];

  PASS(covers(@"/home/u/Documents", docs, none), "an indexed folder is covered");
  PASS(covers(@"/home/u/Documents/a/b", docs, none), "a folder inside it is covered");
  PASS(covers(@"/home/u/Documents2", docs, none) == NO,
       "a sibling sharing the name prefix is not covered");
  PASS(covers(@"/home/u", docs, none) == NO, "the parent of an indexed folder is not");
  PASS(covers(@"/home/u/Documents", pending, none) == NO,
       "a folder the indexer has not finished is not covered");
  PASS(covers(@"/home/u", nested, none) == NO,
       "an unfinished folder inside the search scope makes it uncovered");
  PASS(covers(@"/home/u/Desktop", nested, none),
       "a finished folder outside the unfinished one stays covered");
  PASS(covers(@"/home/u/Music/x", nestedDone, none), "the innermost recorded folder decides");
  PASS(covers(@"/home/u/Desktop", nestedDone, none) == NO,
       "an unfinished outer folder is not covered beside a finished inner one");
  PASS(covers(@"/home/u/Documents/tmp/x", docs,
              [NSArray arrayWithObject:@"/home/u/Documents/tmp"]) == NO,
       "a folder below an excluded folder is not covered");
  PASS(covers(@"/home/u/Documents", docs, [NSArray arrayWithObject:@"/home/u/Documents/tmp"]) == NO,
       "a folder holding an excluded folder is not covered");
  PASS(covers(@"/home/u/Documents/a", docs, [NSArray arrayWithObject:@"/home/u/Documents/tmp"]),
       "an excluded sibling does not matter");
  PASS(covers(@"/etc", [NSArray arrayWithObject:entry(@"/", YES, nil)], none),
       "an indexed root covers everything");
  PASS(MDKIndexCoversPaths(
           [NSArray arrayWithObjects:@"/home/u/Documents", @"/home/u/Pictures/p", nil], two, none),
       "several folders are covered when each one is");
  PASS(MDKIndexCoversPaths([NSArray arrayWithObjects:@"/home/u/Documents", @"/home/u/Music", nil],
                           two, none) == NO,
       "several folders are not covered when one is not");
  PASS(MDKIndexCoversPaths(none, two, none) == NO, "no folders are not covered");
  PASS(covers(@"/home/u/Documents", none, none) == NO, "an empty index covers nothing");

  [pool release];
  return 0;
}
