/* SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 *
 * fswatcher, the indexer, its preferences and the search window read the
 * same indexing settings; these check what they fall back to.
 */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "DBKit/DBKIndexingDefaults.h"
#import "DBKit/DBKPathsTree.h"

int
main(int argc, char **argv)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("excluded suffixes")
    {
      NSArray *mine = [NSArray arrayWithObject: @"bak"];
      NSArray *standard = DBKExcludedSuffixes(nil);

      PASS_EQUAL(DBKExcludedSuffixes(mine), mine, "the suffixes the user chose are used");
      PASS([standard containsObject: @"o"] && [standard containsObject: @"tmp"]
	   && [standard containsObject: @"dylib"],
	   "without a choice, build products and temporary files are left out");
      PASS([standard count] == 17, "the standard list has its seventeen suffixes");
    }
  END_SET("excluded suffixes")

  START_SET("indexed folders")
    {
      NSArray *mine = [NSArray arrayWithObject: @"/srv/papers"];
      NSArray *standard = DBKIndexedPaths(nil);

      PASS_EQUAL(DBKIndexedPaths(mine), mine, "the folders the user chose are indexed");
      PASS([standard count] > 0 && [[standard objectAtIndex: 0] isEqual: NSHomeDirectory()],
	   "without a choice, the home folder comes first");
      PASS([standard containsObject:
		       [NSSearchPathForDirectoriesInDomains(NSAllApplicationsDirectory,
							    NSAllDomainsMask, YES) lastObject]],
	   "and every Applications folder is indexed");
    }
  END_SET("indexed folders")

  START_SET("inserting several paths")
    {
      pcomp *tree = newTreeWithIdentifier(@"t");

      insertComponentsOfPaths([NSArray arrayWithObjects: @"/a/b", @"/c", nil], tree);
      insertComponentsOfPaths(nil, tree);
      PASS(inTreeFirstPartOfPath(@"/a/b/x", tree) && inTreeFirstPartOfPath(@"/c/y", tree),
	   "every path of the list is in the tree");
      PASS(inTreeFirstPartOfPath(@"/d", tree) == NO, "and nothing else");
      freeTree(tree);
    }
  END_SET("inserting several paths")

  [arp release];
  return 0;
}
