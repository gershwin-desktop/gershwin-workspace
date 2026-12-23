/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNListBulkArrival - files another program creates or removes in a
 * shown folder, reported at once, are put into or taken out of the list
 * with the rows laid out again a fixed number of times, not once for every
 * file: 1400 files removed at once took half a second in a list window. */

#import "FSNListRowModel.h"
#import "FSNListView.h"
#import "FSNode.h"
#import "Testing.h"
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

static const NSUInteger Count = 400;
static NSUInteger rebuilds;
static IMP originalRebuild;

static void countingRebuild(id model, SEL cmd)
{
  rebuilds++;
  ((void (*)(id, SEL))originalRebuild)(model, cmd);
}

static NSDictionary *Change(NSString *dir, NSString *event, NSArray *names)
{
  return [NSDictionary
      dictionaryWithObjectsAndKeys:dir, @"path", event, @"event", names, @"files", nil];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString
                                         stringWithFormat:@"t_FSNListBulkArrival-%d", getpid()]];
  NSMutableArray *names = [NSMutableArray array];
  NSMutableArray *gone = [NSMutableArray array];
  FSNListView *view;
  FSNListViewDataSource *ds;
  NSArray *reps;
  NSUInteger i;
  BOOL ordered = YES;

  [NSApplication sharedApplication];
  [fm removeItemAtPath:dir error:NULL];
  [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];

  view = [[FSNListView alloc] initWithFrame:NSMakeRect(0, 0, 800, 600)
                            dataSourceClass:[FSNListViewDataSource class]];
  ds = (FSNListViewDataSource *)[view dataSource];
  [view showContentsOfNode:[FSNode nodeWithPath:dir]];

  for (i = 0; i < Count; i++) {
    NSString *name = [NSString stringWithFormat:@"r%03lu", (unsigned long)((i * 7) % Count)];

    [@"" writeToFile:[dir stringByAppendingPathComponent:name] atomically:NO];
    [names addObject:name];
  }

  originalRebuild = method_setImplementation(
      class_getInstanceMethod([FSNListRowModel class], @selector(rebuildRows)),
      (IMP)countingRebuild);

  rebuilds = 0;
  [ds watchedPathChanged:Change(dir, @"GWFileCreatedInWatchedDirectory", names)];
  reps = [ds reps];
  for (i = 1; i < [reps count] && ordered; i++) {
    ordered = [[[[reps objectAtIndex:i - 1] node] name]
                  compare:[[[reps objectAtIndex:i] node] name]] == NSOrderedAscending;
  }
  PASS([reps count] == Count && ordered, "%lu files created at once are rows in name order",
       (unsigned long)Count);
  PASS(rebuilds <= 2, "the rows are laid out a fixed number of times, not per file (%lu)",
       (unsigned long)rebuilds);

  for (i = 0; i < Count; i += 2) {
    NSString *name = [names objectAtIndex:i];

    [fm removeItemAtPath:[dir stringByAppendingPathComponent:name] error:NULL];
    [gone addObject:name];
  }
  rebuilds = 0;
  [ds watchedPathChanged:Change(dir, @"GWFileDeletedInWatchedDirectory", gone)];
  reps = [ds reps];
  PASS([reps count] == Count - [gone count], "%lu files removed at once are gone (%lu rows)",
       (unsigned long)[gone count], (unsigned long)[reps count]);
  {
    BOOL stale = NO;

    for (i = 0; i < [reps count]; i++) {
      if ([gone containsObject:[[[reps objectAtIndex:i] node] name]]) {
        stale = YES;
      }
    }
    PASS(stale == NO, "no row is left of a removed file");
  }
  PASS(rebuilds <= 2, "the rows are laid out a fixed number of times, not per file (%lu)",
       (unsigned long)rebuilds);

  method_setImplementation(class_getInstanceMethod([FSNListRowModel class], @selector(rebuildRows)),
                           originalRebuild);
  [view release];
  [fm removeItemAtPath:dir error:NULL];
  [arp release];
  return 0;
}
