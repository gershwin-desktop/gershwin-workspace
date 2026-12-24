/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_WTPItemSelection.m - the test protocol selects an item by name even
 * when the item was created a moment ago and the window has not been told
 * about it yet: the folder watcher tells it later, from another process,
 * so a selection made before that used to select nothing, and File > Open
 * was then disabled and did nothing. */

#import "Testing.h"
#import "WTPItemSelection.h"
#import <Foundation/Foundation.h>

@interface FakeNode : NSObject {
@public
  NSString *path;
}
@end

@implementation FakeNode
- (NSString *)path
{
  return path;
}

- (NSString *)name
{
  return [path lastPathComponent];
}
@end

@interface FakeRep : NSObject {
@public
  FakeNode *node;
}
@end

@implementation FakeRep
- (FakeNode *)node
{
  return node;
}
@end

static FakeRep *RepAt(NSString *path)
{
  FakeRep *rep = [FakeRep new];

  rep->node = [FakeNode new];
  rep->node->path = [path copy];
  return rep;
}

/* A view showing what was in its folder when it last read it, which it
 * does again when its viewer reloads it, and selecting only items it
 * shows, as the icon, list and column views do. */
@interface FakeView : NSObject {
@public
  NSString *folder;
  NSMutableArray *reps;
  NSMutableArray *selected;
  int reloads;
}
@end

@implementation FakeView
- (void)readFolder
{
  NSArray *names = [[[NSFileManager defaultManager] contentsOfDirectoryAtPath:folder error:NULL]
      sortedArrayUsingSelector:@selector(compare:)];
  NSUInteger i;

  reps = [NSMutableArray new];
  for (i = 0; i < [names count]; i++) {
    [reps addObject:RepAt([folder stringByAppendingPathComponent:[names objectAtIndex:i]])];
  }
}

- (NSArray *)reps
{
  return reps;
}

- (void)selectRepsOfPaths:(NSArray *)paths
{
  NSUInteger i;

  selected = [NSMutableArray new];
  for (i = 0; i < [reps count]; i++) {
    FakeRep *rep = [reps objectAtIndex:i];

    if ([paths containsObject:[rep->node path]]) {
      [selected addObject:[rep->node name]];
    }
  }
}
@end

@interface FakeViewer : NSObject {
@public
  FakeView *view;
}
@end

@implementation FakeViewer
- (FakeNode *)shownFolderNode
{
  FakeNode *node = [FakeNode new];

  node->path = view->folder;
  return node;
}

- (void)reloadNodeContents
{
  view->reloads++;
  [view readFolder];
}
@end

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *folder = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString
                                         stringWithFormat:@"t_WTPItemSelection-%d", (int)getpid()]];
  FakeView *view = [FakeView new];
  FakeViewer *viewer = [FakeViewer new];

  [fm removeItemAtPath:folder error:NULL];
  [fm createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
  [fm createFileAtPath:[folder stringByAppendingPathComponent:@"a.txt"]
              contents:[NSData data]
            attributes:nil];
  view->folder = folder;
  viewer->view = view;
  [view readFolder];

  START_SET("WTPItemSelection")
  WTPSelectNamedItems(view, viewer, [NSArray arrayWithObject:@"a.txt"]);
  PASS([view->selected isEqual:[NSArray arrayWithObject:@"a.txt"]],
       "an item the window shows is selected")
  PASS(view->reloads == 0, "and the window is not read again for it")

  /* Written after the window read its folder, and not shown yet. */
  [fm createFileAtPath:[folder stringByAppendingPathComponent:@"new.txt"]
              contents:[NSData data]
            attributes:nil];
  WTPSelectNamedItems(view, viewer, [NSArray arrayWithObject:@"new.txt"]);
  PASS([view->selected isEqual:[NSArray arrayWithObject:@"new.txt"]],
       "an item created before the window was told about it is selected (%s)",
       [[view->selected description] UTF8String])

  WTPSelectNamedItems(view, viewer, [NSArray arrayWithObjects:@"a.txt", @"none.txt", nil]);
  PASS([view->selected isEqual:[NSArray arrayWithObject:@"a.txt"]],
       "a name nothing in the folder has selects nothing in its place (%s)",
       [[view->selected description] UTF8String])
  END_SET("WTPItemSelection")

  [fm removeItemAtPath:folder error:NULL];
  [pool release];
  return 0;
}
