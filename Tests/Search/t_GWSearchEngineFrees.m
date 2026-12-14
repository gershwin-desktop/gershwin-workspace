/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GWSearchEngineFrees - a search engine goes when its window lets go of
 * it.  The connection the search tool reports through held the engine,
 * so every search typed in a window kept an engine, its connection and
 * the port it listened on for as long as Workspace ran. */

#import "GWSearchEngine.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

static int freed = 0;

@interface CountedEngine : GWSearchEngine
@end

@implementation CountedEngine
- (void)dealloc
{
  freed++;
  [super dealloc];
}
@end

@interface Listener : NSObject <GWSearchEngineDelegate> {
@public
  BOOL finished;
}
@end

@implementation Listener
- (void)searchEngine:(GWSearchEngine *)engine didFindPaths:(NSArray *)paths
{
}
- (void)searchEngineDidFinish:(GWSearchEngine *)engine
{
  finished = YES;
}
@end

static void runFor(NSTimeInterval seconds)
{
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

/* Distributed objects keep an object a connection vended for a few seconds
 * after the connection went, for messages still on their way. */
static BOOL freedWithin(int count, NSTimeInterval seconds)
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:seconds];

  while (freed < count && [limit timeIntervalSinceNow] > 0) {
    runFor(0.1);
  }
  return freed == count;
}

static NSDictionary *criteria(void)
{
  NSDictionary *byName = [NSDictionary
      dictionaryWithObjectsAndKeys:@"t_GWSearchEngineFrees-nothing-is-called-so", @"what",
                                   [NSNumber numberWithInt:0], @"how",
                                   [NSNumber numberWithBool:YES], @"caseInsensitive", nil];

  return [NSDictionary dictionaryWithObject:byName forKey:@"FModuleName"];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *dir = NSTemporaryDirectory();
  NSArray *paths = [NSArray arrayWithObject:dir];
  Listener *listener = [[Listener new] autorelease];
  CountedEngine *engine;
  NSDate *limit;

  START_SET("the engine goes with its owner");
  if ([NSTask launchPathForTool:@"searchtool"] == nil) {
    SKIP("the search tool is not installed")
  }

  engine = [[CountedEngine alloc] initWithDelegate:listener];
  [engine searchPaths:paths excluding:nil criteria:criteria()];
  [engine stop];
  [engine release];
  PASS(freedWithin(1, 10), "an engine stopped in the middle of a search is freed");

  engine = [[CountedEngine alloc] initWithDelegate:listener];
  [engine searchPaths:paths excluding:nil criteria:criteria()];
  limit = [NSDate dateWithTimeIntervalSinceNow:20];
  while (listener->finished == NO && [limit timeIntervalSinceNow] > 0) {
    runFor(0.1);
  }
  PASS(listener->finished, "the search ends");
  [engine release];
  PASS(freedWithin(2, 10), "an engine whose search ended is freed");
  END_SET("the engine goes with its owner");

  [arp release];
  return 0;
}
