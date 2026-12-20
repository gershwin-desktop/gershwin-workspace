/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The search for a moved original (Q-A-0133): below each surviving
 * ancestor of the old path, innermost first, a few levels deep. */

#import "CoreTestSupport.h"
#import "GWAliasSearch.h"
#import "Testing.h"
#include <sys/stat.h>
#include <unistd.h>

static NSString *P(NSString *a, NSString *b)
{
  return [a stringByAppendingPathComponent:b];
}

static void Dirs(NSString *path)
{
  [[NSFileManager defaultManager] createDirectoryAtPath:path
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
}

static uint32_t InodeOf(NSString *path)
{
  struct stat st;
  lstat([path fileSystemRepresentation], &st);
  return (uint32_t)st.st_ino;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = MakeTempFolder();

  START_SET("Q-A-0133 alias search order and bound")
  /* The old path is a/b/c/gone.txt; a, b and c still exist. */
  Dirs(P(root, @"a/b/c"));
  NSString *original = P(root, @"a/original.txt");
  [@"x" writeToFile:original atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  uint32_t inode = InodeOf(original);
  NSString *old = P(root, @"a/b/c/gone.txt");

  /* One file with names at several places (hard links share the inode),
   * so only the order of the search tells which is returned.  The first
   * name is dropped so that every name below is a link made here. */
  Dirs(P(root, @"a/far"));
  const char *src = [original fileSystemRepresentation];
  NSString *outer = P(root, @"a/far/outer.txt");
  link(src, [outer fileSystemRepresentation]);
  unlink(src);
  PASS_EQUAL(GWAliasFindMovedItem(old, nil, inode, NO), outer,
             "a name found only from an outer ancestor is still found");
  Dirs(P(root, @"a/b/c/x"));
  NSString *near = P(root, @"a/b/c/x/near.txt");
  link([outer fileSystemRepresentation], [near fileSystemRepresentation]);
  PASS_EQUAL(GWAliasFindMovedItem(old, nil, inode, NO), near,
             "the innermost surviving ancestor is searched first");
  unlink([near fileSystemRepresentation]);

  /* Depth: GWAliasSearchDepth levels below a folder, no more. */
  Dirs(P(root, @"a/b/c/d1/d2/d3"));
  NSString *deep = P(root, @"a/b/c/d1/d2/d3/deep.txt");
  link([outer fileSystemRepresentation], [deep fileSystemRepresentation]);
  unlink([outer fileSystemRepresentation]);
  PASS(GWAliasFindMovedItem(old, P(root, @"a/b/c"), inode, NO) == nil,
       "a name more than the depth limit below the folder is not reached");
  NSString *edge = P(root, @"a/b/c/d1/d2/edge.txt");
  link([deep fileSystemRepresentation], [edge fileSystemRepresentation]);
  unlink([deep fileSystemRepresentation]);
  PASS_EQUAL(GWAliasFindMovedItem(old, P(root, @"a/b/c"), inode, NO), edge,
             "a name exactly at the depth limit is reached");
  unlink([edge fileSystemRepresentation]);

  /* A tree beside the old path is not swept when the search is bounded. */
  Dirs(P(root, @"z"));
  [@"y" writeToFile:P(root, @"z/other.txt") atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  uint32_t other = InodeOf(P(root, @"z/other.txt"));
  PASS(GWAliasFindMovedItem(old, P(root, @"a"), other, NO) == nil,
       "the search stops at the mount point and does not go on to unrelated trees");
  PASS_EQUAL(GWAliasFindMovedItem(old, nil, other, NO), P(root, @"z/other.txt"),
             "while an unbounded search does reach it from the common ancestor");
  END_SET("Q-A-0133 alias search order and bound")

  RemoveFolder(root);
  [pool release];
  return 0;
}
