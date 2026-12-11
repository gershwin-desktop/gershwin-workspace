/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWSearchEngine.h"

/* Results come one message per file; the window takes them a few times a
 * second, which keeps the list moving without redrawing it per file. */
static const NSTimeInterval kFlushInterval = 0.25;

/* The tool registers itself within this time, or it did not start. */
static const NSTimeInterval kLaunchTimeout = 10.0;

@interface GWSearchEngine (SearchTool)
- (oneway void)registerSearchTool:(id)tool;
- (oneway void)nextResult:(NSString *)path;
- (oneway void)endOfSearch;
@end

@implementation GWSearchEngine

- (void)dealloc
{
  [self stop];
  [[NSNotificationCenter defaultCenter] removeObserver:self];
  [conn invalidate];
  [conn release];
  [pending release];
  [super dealloc];
}

- (id)initWithDelegate:(id<GWSearchEngineDelegate>)aDelegate
{
  self = [super init];
  if (self) {
    delegate = aDelegate;
    pending = [NSMutableArray new];
  }
  return self;
}

- (BOOL)isSearching
{
  return searching;
}

- (NSString *)connectionName
{
  return [NSString stringWithFormat:@"gwsearch_%d_%lu",
                                    [[NSProcessInfo processInfo] processIdentifier],
                                    (unsigned long)self];
}

- (void)listen
{
  if (conn != nil) {
    return;
  }
  conn = [[NSConnection alloc] initWithReceivePort:(NSPort *)[NSPort port] sendPort:nil];
  [conn setRootObject:self];
  [conn setDelegate:self];
  [conn registerName:[self connectionName]];
}

- (void)searchPaths:(NSArray *)paths excluding:(NSArray *)excluded criteria:(NSDictionary *)criteria
{
  NSString *tool = [NSTask launchPathForTool:@"searchtool"];

  [self stop];
  [self listen];
  ASSIGN(searchInfo,
         ([NSDictionary dictionaryWithObjectsAndKeys:paths, @"paths", criteria, @"criteria",
                                                     excluded ? excluded : [NSArray array],
                                                     @"excluded", [NSNumber numberWithBool:YES],
                                                     @"recursion", nil]));
  searching = YES;
  task = [[NSTask alloc] init];
  [task setLaunchPath:tool];
  [task setArguments:[NSArray arrayWithObject:[self connectionName]]];
  [task launch];
  flushTimer = [[NSTimer scheduledTimerWithTimeInterval:kFlushInterval
                                                 target:self
                                               selector:@selector(flush:)
                                               userInfo:nil
                                                repeats:YES] retain];
  launchTimer = [[NSTimer scheduledTimerWithTimeInterval:kLaunchTimeout
                                                  target:self
                                                selector:@selector(launchTimedOut:)
                                                userInfo:nil
                                                 repeats:NO] retain];
}

- (void)dropTool
{
  if (toolConn != nil) {
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:NSConnectionDidDieNotification
                                                  object:toolConn];
    [toolConn invalidate];
    DESTROY(toolConn);
  }
  DESTROY(searchtool);
  /* The tool walks the disk without looking at its messages, so a stop
   * request would wait for the walk to end: it is ended here. */
  if (task != nil) {
    if ([task isRunning]) {
      [task terminate];
    }
    DESTROY(task);
  }
  [launchTimer invalidate];
  DESTROY(launchTimer);
}

- (void)stop
{
  /* A finish already on its way belongs to the search stopped here, not
   * to one that starts next. */
  [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(finish) object:nil];
  [self dropTool];
  [flushTimer invalidate];
  DESTROY(flushTimer);
  [pending removeAllObjects];
  DESTROY(searchInfo);
  searching = NO;
}

- (void)finish
{
  if (searching == NO) {
    return;
  }
  [self flush:nil];
  [self dropTool];
  [flushTimer invalidate];
  DESTROY(flushTimer);
  DESTROY(searchInfo);
  searching = NO;
  [delegate searchEngineDidFinish:self];
}

- (void)flush:(NSTimer *)timer
{
  NSArray *batch;

  if ([pending count] == 0) {
    return;
  }
  batch = [[pending copy] autorelease];
  [pending removeAllObjects];
  [delegate searchEngine:self didFindPaths:batch];
}

- (void)launchTimedOut:(NSTimer *)timer
{
  DESTROY(launchTimer);
  if (searchtool == nil) {
    NSLog(@"The search tool did not start; the search ends without results.");
    [self finish];
  }
}

- (BOOL)connection:(NSConnection *)ancestor shouldMakeNewConnection:(NSConnection *)newConn
{
  if (ancestor == conn) {
    ASSIGN(toolConn, newConn);
    [toolConn setDelegate:self];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(connectionDidDie:)
                                                 name:NSConnectionDidDieNotification
                                               object:toolConn];
  }
  return YES;
}

- (void)connectionDidDie:(NSNotification *)notification
{
  if ([notification object] == toolConn) {
    [self performSelector:@selector(finish) withObject:nil afterDelay:0.0];
  }
}

- (oneway void)registerSearchTool:(id)tool
{
  NSData *info;

  if (searchInfo == nil) {
    [tool terminate];
    return;
  }
  [launchTimer invalidate];
  DESTROY(launchTimer);
  [tool setProtocolForProxy:@protocol(GWSearchToolProtocol)];
  searchtool = (id<GWSearchToolProtocol>)[tool retain];
  info = [NSArchiver archivedDataWithRootObject:searchInfo];
  [searchtool searchWithInfo:info];
}

- (oneway void)nextResult:(NSString *)path
{
  if (searching) {
    [pending addObject:path];
  }
}

/* The tool's connection is in the middle of delivering this message, so it
 * is taken down after the message returned. */
- (oneway void)endOfSearch
{
  [self performSelector:@selector(finish) withObject:nil afterDelay:0.0];
}

@end
