/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-or-later
 */

/* t_FSNSelectionIdentity.m - after a folder is read again, a selected item
 * is found by its path, else by the device and inode it had under its old
 * name. */

#import "FSNSelectionIdentity.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

@interface FakeNode : NSObject
{
  NSString *path;
}
- (id)initWithPath:(NSString *)p;
- (NSString *)path;
@end
@implementation FakeNode
- (id)initWithPath:(NSString *)p
{
  self = [super init];
  path = [p copy];
  return self;
}
- (NSString *)path
{
  return path;
}
@end

static NSArray *nodesAt(NSArray *paths)
{
  NSMutableArray *nodes = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [paths count]; i++) {
    [nodes addObject:[[[FakeNode alloc] initWithPath:[paths objectAtIndex:i]] autorelease]];
  }
  return nodes;
}

static void touch(NSString *path, NSString *text)
{
  [[text dataUsingEncoding: NSUTF8StringEncoding] writeToFile: path atomically: NO];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory ()
      stringByAppendingPathComponent: [NSString stringWithFormat: @"selid-%d", (int)getpid ()]];
  NSString *a = [dir stringByAppendingPathComponent: @"a.txt"];
  NSString *b = [dir stringByAppendingPathComponent: @"b.txt"];
  NSString *c = [dir stringByAppendingPathComponent: @"c.txt"];
  NSString *b2 = [dir stringByAppendingPathComponent: @"b-renamed.txt"];
  NSDictionary *ids;
  NSArray *selected, *current, *got, *want;

  [fm removeFileAtPath: dir handler: nil];
  [fm createDirectoryAtPath: dir attributes: nil];
  touch (a, @"a");
  touch (b, @"b");
  touch (c, @"c");

  selected = [NSArray arrayWithObjects: a, b, nil];
  ids = [FSNSelectionIdentity identitiesForNodes: nodesAt (selected)];
  PASS ([ids count] == 2, "identities of two existing items");
  PASS ([[ids objectForKey: a] isEqual: [ids objectForKey: b]] == NO,
        "two files have two identities");

  /* the same paths are all still there */
  current = [NSArray arrayWithObjects: a, b, c, nil];
  got = [FSNSelectionIdentity pathsToSelectAmong: current forSelectedPaths: selected identities: ids];
  PASS_EQUAL (got, selected, "paths that are still there stay selected");

  /* renamed in place: the old path is gone, the inode is under a new name */
  [fm movePath: b toPath: b2 handler: nil];
  current = [NSArray arrayWithObjects: a, b2, c, nil];
  got = [FSNSelectionIdentity pathsToSelectAmong: current forSelectedPaths: selected identities: ids];
  want = [NSArray arrayWithObjects: a, b2, nil];
  PASS_EQUAL (got, want, "a renamed item is selected under its new name");

  /* replaced atomically: a new inode under the same path stays selected */
  [fm removeFileAtPath: a handler: nil];
  touch (a, @"new a");
  current = [NSArray arrayWithObjects: a, b2, c, nil];
  got = [FSNSelectionIdentity pathsToSelectAmong: current forSelectedPaths: selected identities: ids];
  PASS_EQUAL (got, want, "a replaced item keeps its path and stays selected");

  /* deleted: nothing takes its place */
  [fm removeFileAtPath: b2 handler: nil];
  current = [NSArray arrayWithObjects: a, c, nil];
  got = [FSNSelectionIdentity pathsToSelectAmong: current forSelectedPaths: selected identities: ids];
  want = [NSArray arrayWithObject: a];
  PASS_EQUAL (got, want, "a deleted item drops out of the selection");

  /* (the identity is made up: a file system may hand a deleted file's inode to the next one) */
  /* an unrelated new file is not mistaken for a renamed one */
  touch (b, @"other");
  current = [NSArray arrayWithObjects: a, b, c, nil];
  got = [FSNSelectionIdentity pathsToSelectAmong: current
                                forSelectedPaths: [NSArray arrayWithObject: b2]
                                      identities: [NSDictionary dictionaryWithObject: @"0:1" forKey: b2]];
  PASS ([got count] == 0, "a new file with another inode is not a rename");

  /* an identity is examined anew each time it is recorded: after an atomic
   * save the path names the new inode */
  touch (b, @"b again");
  ids = [FSNSelectionIdentity identitiesForNodes: nodesAt ([NSArray arrayWithObject: b])];
  [fm removeFileAtPath: b handler: nil];
  touch (b2, @"x");
  {
    NSDictionary *stale = [NSDictionary dictionaryWithObject: [FSNSelectionIdentity identityOfPath: b2]
                                                      forKey: b];
    NSString *fresh;

    touch (b, @"replacement");
    fresh = [FSNSelectionIdentity identityOfPath: b];
    ids = [FSNSelectionIdentity identitiesForNodes: nodesAt ([NSArray arrayWithObject: b])];
    PASS_EQUAL ([ids objectForKey: b], fresh, "recording examines the item again");
    PASS ([[stale objectForKey: b] isEqual: fresh] == NO, "fixture: two inodes");
  }

  ids = [FSNSelectionIdentity identitiesForNodes: nodesAt ([NSArray arrayWithObject: @"/nonexistent/y"])];
  PASS ([ids count] == 0, "an item that cannot be examined has no identity");
  PASS_EQUAL ([FSNSelectionIdentity pathsOfNodes: nodesAt (selected)], selected, "paths of nodes");

  [fm removeFileAtPath: dir handler: nil];
  [arp release];
  return 0;
}
