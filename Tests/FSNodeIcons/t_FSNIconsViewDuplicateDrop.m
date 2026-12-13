/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Icons let go with Option held in their own window are duplicated where
 * they were dropped: the originals stay where they were, and the copies,
 * named "name copy.ext" as Duplicate names them, turn up at the drop
 * point.  The copies are made by the file operation and appear only when
 * the watcher reports them, so the view has to know their names, and where
 * they go, before the operation runs. */

#import "FSNFunctions.h"
#import "FSNIcon.h"
#import "FSNIconsView.h"
#import "FSNode.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

/* The view asks the desktop application where the trash is, and hands it
 * its file operations. */
@interface FakeDesktop : NSObject {
@public
  NSDictionary *lastOperation;
}
+ (id)sharedFake;
- (NSString *)trashPath;
- (void)performFileOperation:(NSDictionary *)opinfo;
- (void)selectionChanged:(NSArray *)newsel;
@end

@implementation FakeDesktop
+ (id)sharedFake
{
  static id shared;

  if (shared == nil) {
    shared = [self new];
  }
  return shared;
}
- (NSString *)trashPath
{
  return @"/nonexistent/trash";
}
- (void)performFileOperation:(NSDictionary *)opinfo
{
  [lastOperation release];
  lastOperation = [opinfo copy];
}
- (void)selectionChanged:(NSArray *)newsel
{
}
@end

/* Flipped like the spatial windows, so a view center is its iloc. */
@interface FlippedIconsView : FSNIconsView
@end

@implementation FlippedIconsView
- (BOOL)isFlipped
{
  return YES;
}
@end

static FSNIcon *iconNamed(FSNIconsView *view, NSString *name)
{
  NSArray *icons = [view icons];
  NSUInteger i;

  for (i = 0; i < [icons count]; i++) {
    FSNIcon *icon = [icons objectAtIndex:i];

    if ([[[icon node] name] isEqual:name]) {
      return icon;
    }
  }
  return nil;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  FakeDesktop *desktop;
  NSDictionary *op;
  NSString *dir;
  FSNIconsView *view;
  NSArray *dragged;
  NSArray *centers;
  NSRect frameBefore;

  if (getenv("DISPLAY") == NULL) {
    printf("no DISPLAY, skipping\n");
    [arp release];
    return 0;
  }
  [[NSUserDefaults standardUserDefaults] setObject:@"FakeDesktop" forKey:@"DesktopApplicationName"];
  [[NSUserDefaults standardUserDefaults] setObject:@"sharedFake"
                                            forKey:@"DesktopApplicationSelName"];
  [NSApplication sharedApplication];
  desktop = [FakeDesktop sharedFake];

  dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_FSNIconsViewDuplicateDrop_%d",
                                                                (int)getpid()]];
  [fm removeFileAtPath:dir handler:nil];
  [fm createDirectoryAtPath:dir attributes:nil];
  [[NSData data] writeToFile:[dir stringByAppendingPathComponent:@"a.txt"] atomically:NO];
  [[NSData data] writeToFile:[dir stringByAppendingPathComponent:@"b"] atomically:NO];
  [[NSData data] writeToFile:[dir stringByAppendingPathComponent:@"b copy"] atomically:NO];

  PASS_EQUAL(FSNNameForCopyOfName(@"a.txt", dir, [NSBundle mainBundle]), @"a copy.txt",
             "a copy is called name copy.ext");
  PASS_EQUAL(FSNNameForCopyOfName(@"b", dir, [NSBundle mainBundle]), @"b copy 2",
             "and numbered when that name is taken");

  view = [[FlippedIconsView alloc] init];
  [view setFrame:NSMakeRect(0, 0, 600, 400)];
  [view showContentsOfNode:[FSNode nodeWithPath:dir]];
  dragged = [NSArray arrayWithObjects:iconNamed(view, @"a.txt"), iconNamed(view, @"b"), nil];
  frameBefore = [[dragged objectAtIndex:0] frame];
  centers = [NSArray arrayWithObjects:[NSValue valueWithPoint:NSMakePoint(300, 200)],
                                      [NSValue valueWithPoint:NSMakePoint(420, 200)], nil];

  [view duplicateIcons:dragged toCenterPoints:centers];

  op = desktop->lastOperation;
  PASS_EQUAL([op objectForKey:@"operation"], NSWorkspaceDuplicateOperation,
             "the drop duplicates the dragged files");
  PASS_EQUAL([op objectForKey:@"source"], dir, "from their folder");
  PASS_EQUAL([op objectForKey:@"destination"], dir, "into the same folder");
  PASS_EQUAL([op objectForKey:@"files"], ([NSArray arrayWithObjects:@"a.txt", @"b", nil]),
             "all of them");

  PASS(NSEqualPoints([[[view customIconPositions] objectForKey:@"a copy.txt"] pointValue],
                     NSMakePoint(300, 200)),
       "each copy is placed where its icon was let go");
  PASS(NSEqualPoints([[[view customIconPositions] objectForKey:@"b copy 2"] pointValue],
                     NSMakePoint(420, 200)),
       "under the name Duplicate will give it");
  PASS(NSEqualRects([[dragged objectAtIndex:0] frame], frameBefore),
       "and the originals stay where they were");

  [view release];
  [fm removeFileAtPath:dir handler:nil];
  [arp release];
  return 0;
}
