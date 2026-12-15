/* t_MDIndexingRules.m - the indexing preferences accept a folder to index
 * or exclude, and a suffix to skip, only where the lists stay consistent.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */
#import <Foundation/Foundation.h>
#import "MDIndexingRules.h"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSArray *indexed = [NSArray arrayWithObject: @"/home/u"];
  NSArray *excluded = [NSArray arrayWithObject: @"/home/u/tmp"];
  NSArray *suffixes = [NSArray arrayWithObject: @"o"];

  PASS(MDIndexingRefusalToIndex(@"/srv", indexed, excluded) == nil, "a new folder is indexed");
  PASS(MDIndexingRefusalToIndex(@"/home/user2", indexed, excluded) == nil,
       "even one whose name starts like an indexed folder's");
  PASS(MDIndexingRefusalToIndex(@"/home/u", indexed, excluded) != nil, "not one already there");
  PASS(MDIndexingRefusalToIndex(@"/home/u/docs", indexed, excluded) != nil,
       "nor one inside an indexed folder");
  PASS(MDIndexingRefusalToIndex(@"/home/u/tmp/x", (@[ @"/srv" ]), excluded) != nil,
       "nor one inside an excluded folder");
  PASS(MDIndexingRefusalToIndex(@"/srv/.hidden", indexed, excluded) != nil,
       "nor a hidden one");

  PASS(MDIndexingRefusalToExclude(@"/home/u/cache", indexed, excluded) == nil,
       "a folder inside an indexed one is excluded");
  PASS(MDIndexingRefusalToExclude(@"/srv/cache", indexed, excluded) != nil,
       "not one outside every indexed folder");
  PASS(MDIndexingRefusalToExclude(@"/home/u/tmp", indexed, excluded) != nil,
       "nor one already excluded");
  PASS(MDIndexingRefusalToExclude(@"/home/u/tmp/x", indexed, excluded) != nil,
       "nor one inside an excluded folder");
  PASS(MDIndexingRefusalToExclude(@"/home/u/a", (@[ @"/home/u", @"/home/u/a/b" ]), excluded) != nil,
       "nor one that would cover an indexed folder");

  PASS(MDIndexingRefusalOfSuffix(@"tmp", suffixes) == nil, "a new suffix is skipped");
  PASS(MDIndexingRefusalOfSuffix(@"o", suffixes) != nil, "not one already there");
  PASS(MDIndexingRefusalOfSuffix(@".o", suffixes) != nil && MDIndexingRefusalOfSuffix(@"a b", suffixes) != nil,
       "nor one with a dot or a space");

  {
    MDIndexingEdits e = {NO, NO, NO, NO};

    PASS(!MDIndexingEditsUnapplied(e) && MDIndexingEditsMayLeave(e), "nothing edited");
    e.enabled = YES;
    PASS(MDIndexingEditsUnapplied(e), "a flipped switch is there to apply");
    PASS(MDIndexingEditsMayLeave(e), "and does not keep the pane from being left");
    e.choosingPath = YES;
    PASS(!MDIndexingEditsMayLeave(e), "the pane is not left while a folder is being chosen");
    e.choosingPath = NO;
    PASS(MDIndexingEditsUnapplied(e),
         "choosing no folder leaves the flipped switch to apply");
    e.enabled = NO;
    PASS(!MDIndexingEditsUnapplied(e), "flipping the switch back leaves nothing to apply");
    e.listsEdited = YES;
    PASS(MDIndexingEditsUnapplied(e) && !MDIndexingEditsMayLeave(e),
         "an edited list is there to apply and keeps the pane");
  }

  [arp release];
  return 0;
}
