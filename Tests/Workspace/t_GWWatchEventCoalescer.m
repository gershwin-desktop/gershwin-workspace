/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GWWatchEventCoalescer.m - files that another program creates or removes
 * in a watched folder one after the other reach the views as one change,
 * not as one change for every few files fswatcher happened to read at once:
 * each change makes every view showing the folder sort and lay out all its
 * items again, so a burst of 2000 files cost thousands of layout passes.
 * What the views end up showing stays what the folder holds, and changes
 * of another kind keep their place in the order of events. */

#import "GWWatchEventCoalescer.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

static NSString *const Created = @"GWFileCreatedInWatchedDirectory";
static NSString *const Deleted = @"GWFileDeletedInWatchedDirectory";
static NSString *const Modified = @"GWWatchedFileModified";

static NSDictionary *Event(NSString *path, NSString *event, NSArray *files)
{
  NSMutableDictionary *d = [NSMutableDictionary dictionary];

  [d setObject:path forKey:@"path"];
  [d setObject:event forKey:@"event"];
  if (files != nil) {
    [d setObject:files forKey:@"files"];
  }
  return d;
}

static void RunFor(NSTimeInterval seconds)
{
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

/* The names of all delivered changes of one kind in one folder. */
static NSSet *NamesOf(NSArray *delivered, NSString *path, NSString *event)
{
  NSMutableSet *names = [NSMutableSet set];

  for (NSDictionary *d in delivered) {
    if ([[d objectForKey:@"path"] isEqual:path] && [[d objectForKey:@"event"] isEqual:event]) {
      [names addObjectsFromArray:[d objectForKey:@"files"]];
    }
  }
  return names;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSMutableArray *delivered = [NSMutableArray array];
  GWWatchEventCoalescer *c;
  NSUInteger i;

  c = [[GWWatchEventCoalescer alloc] initWithHandler:^(NSDictionary *info) {
    [delivered addObject:info];
  }];
  [c setQuietInterval:0.05];
  [c setMaximumDelay:0.5];

  START_SET("a burst of creations reaches the views as one change")
  NSMutableSet *all = [NSMutableSet set];

  for (i = 0; i < 200; i++) {
    NSString *name = [NSString stringWithFormat:@"f%03lu", (unsigned long)i];

    [all addObject:name];
    [c addEvent:Event(@"/d", Created, [NSArray arrayWithObject:name])];
  }
  PASS([delivered count] == 0, "nothing goes out while the burst goes on");
  RunFor(0.3);
  PASS([delivered count] == 1, "200 creations in one folder are one change (%lu)",
       (unsigned long)[delivered count]);
  PASS_EQUAL(NamesOf(delivered, @"/d", Created), all, "the change names every file created");
  PASS_EQUAL([[delivered lastObject] objectForKey:@"event"], Created, "and is a creation");
  END_SET("a burst of creations reaches the views as one change")

  START_SET("a burst of removals reaches the views as one change")
  [delivered removeAllObjects];
  for (i = 0; i < 200; i += 10) {
    NSMutableArray *names = [NSMutableArray array];
    NSUInteger j;

    for (j = i; j < i + 10; j++) {
      [names addObject:[NSString stringWithFormat:@"f%03lu", (unsigned long)j]];
    }
    [c addEvent:Event(@"/d", Deleted, names)];
  }
  RunFor(0.3);
  PASS([delivered count] == 1, "20 removals of 10 files each are one change (%lu)",
       (unsigned long)[delivered count]);
  PASS([NamesOf(delivered, @"/d", Deleted) count] == 200, "the change names every file removed");
  END_SET("a burst of removals reaches the views as one change")

  START_SET("folders are kept apart")
  [delivered removeAllObjects];
  [c addEvent:Event(@"/a", Created, [NSArray arrayWithObject:@"x"])];
  [c addEvent:Event(@"/b", Created, [NSArray arrayWithObject:@"y"])];
  [c addEvent:Event(@"/a", Created, [NSArray arrayWithObject:@"z"])];
  RunFor(0.3);
  PASS([delivered count] == 2, "one change per folder (%lu)", (unsigned long)[delivered count]);
  PASS_EQUAL(NamesOf(delivered, @"/a", Created), ([NSSet setWithObjects:@"x", @"z", nil]),
             "each change names only its own folder's files");
  END_SET("folders are kept apart")

  START_SET("what the folder ends up holding is what the views are told")
  [delivered removeAllObjects];
  /* Made and gone again: the views take it away (or never show it). */
  [c addEvent:Event(@"/d", Created, [NSArray arrayWithObject:@"tmp"])];
  [c addEvent:Event(@"/d", Deleted, [NSArray arrayWithObject:@"tmp"])];
  /* Replaced: gone, then there again, so the views show the new file. */
  [c addEvent:Event(@"/d", Deleted, [NSArray arrayWithObject:@"doc"])];
  [c addEvent:Event(@"/d", Created, [NSArray arrayWithObject:@"doc"])];
  RunFor(0.3);
  PASS([NamesOf(delivered, @"/d", Deleted) containsObject:@"tmp"],
       "a file created and removed again is removed");
  PASS([NamesOf(delivered, @"/d", Created) containsObject:@"tmp"] == NO, "and is not created");
  PASS([NamesOf(delivered, @"/d", Deleted) containsObject:@"doc"] &&
           [NamesOf(delivered, @"/d", Created) containsObject:@"doc"],
       "a file removed and created again is removed and created");
  {
    NSUInteger del = NSNotFound, cre = NSNotFound;

    for (i = 0; i < [delivered count]; i++) {
      NSDictionary *d = [delivered objectAtIndex:i];

      if ([[d objectForKey:@"event"] isEqual:Deleted] && del == NSNotFound) {
        del = i;
      }
      if ([[d objectForKey:@"event"] isEqual:Created] && cre == NSNotFound) {
        cre = i;
      }
    }
    PASS(del != NSNotFound && cre != NSNotFound && del < cre,
         "the removal goes out before the creation");
  }
  END_SET("what the folder ends up holding is what the views are told")

  START_SET("a change of another kind keeps its place")
  [delivered removeAllObjects];
  [c addEvent:Event(@"/d", Created, [NSArray arrayWithObject:@"a"])];
  [c addEvent:Event(@"/d/a", Modified, nil)];
  PASS([delivered count] == 2, "the creations waiting go out first, then the other change (%lu)",
       (unsigned long)[delivered count]);
  PASS_EQUAL([[delivered objectAtIndex:0] objectForKey:@"event"], Created, "creation first");
  PASS_EQUAL([[delivered objectAtIndex:1] objectForKey:@"event"], Modified, "then the other");
  END_SET("a change of another kind keeps its place")

  START_SET("a long burst is shown as it goes")
  NSDate *start = [NSDate date];

  [delivered removeAllObjects];
  /* Files keep coming, each before the quiet interval is over. */
  while ([start timeIntervalSinceNow] > -1.2) {
    [c addEvent:Event(@"/d", Created, [NSArray arrayWithObject:[[NSUUID UUID] UUIDString]])];
    RunFor(0.01);
  }
  PASS([delivered count] >= 2, "the views are told at least every maximum delay (%lu)",
       (unsigned long)[delivered count]);
  RunFor(0.3);
  END_SET("a long burst is shown as it goes")

  [c release];
  [pool release];
  return 0;
}
