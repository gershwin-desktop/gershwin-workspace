/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* The paths tree fswatcher and the indexer keep their watched paths in:
 * components are kept sorted, found again and counted per insert. */

#import "DBKit/DBKPathsTree.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  pcomp *base = newTreeWithIdentifier(@"test");
  NSArray *paths;

  insertComponentsOfPath(@"/home/u/b", base);
  insertComponentsOfPath(@"/home/u/a", base);
  insertComponentsOfPath(@"/home/u/c", base);
  insertComponentsOfPath(@"/home/u/a", base);

  PASS(fullPathInTree(@"/home/u/a", base), "an inserted path is found");
  PASS(fullPathInTree(@"/home/u/d", base) == NO, "one never inserted is not");
  PASS(inTreeFirstPartOfPath(@"/home/u/c/deeper", base), "a path below one is under the tree");

  paths = pathsOfTreeWithBase(base);
  PASS([paths isEqual:([NSArray arrayWithObjects:@"/home/u/a", @"/home/u/b", @"/home/u/c", nil])],
       "the paths come out sorted, each once");

  insertComponentsOfPath(@"/home/u/b/x", base);
  removeComponentsOfPath(@"/home/u/b/x", base);
  PASS(fullPathInTree(@"/home/u/b/x", base) == NO, "a removed path is gone");
  PASS(fullPathInTree(@"/home/u/b", base), "but not the path above it");
  removeComponentsOfPath(@"/home/u/c", base);
  PASS(fullPathInTree(@"/home/u/c", base) == NO && fullPathInTree(@"/home/u/a", base),
       "and not its siblings");

  insertComponentsOfPath(@"/home/u/c", base);
  insertComponentsOfPath(@"/home/u/d/e", base);
  emptyTreeWithBase(base);
  PASS([pathsOfTreeWithBase(base) count] == 0 && fullPathInTree(@"/home/u/a", base) == NO,
       "an emptied tree holds no paths");
  insertComponentsOfPath(@"/home/v", base);
  PASS([pathsOfTreeWithBase(base) isEqual:[NSArray arrayWithObject:@"/home/v"]],
       "and takes new ones");

  freeTree(base);
  [arp release];
  return 0;
}
