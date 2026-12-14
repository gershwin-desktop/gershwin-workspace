/* SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 *
 * t_GitWatcherConnection - the git badge extension connects to fswatcher,
 * launching it once and polling a while for it to come up. Each attempt to
 * connect polls as long as the first did: the polls were counted across
 * attempts, so once one attempt had given up, every later one gave up
 * after a single poll.
 */
#import <Foundation/Foundation.h>
#import "Testing.h"
#include "../../GitContextMenu/GitContextMenu.m"

/* Stands in for the fswatcher service once it is up. */
@interface TFakeWatcher : NSObject
@end

@implementation TFakeWatcher
- (void)setProtocolForProxy:(Protocol *)p
{
}
- (oneway void)registerClient:(id)client isGlobalWatcher:(BOOL)global
{
}
- (NSConnection *)connectionForProxy
{
  return nil;
}
@end

/* fswatcher comes up after a given number of polls, or never. */
@interface TGitConnecting : GitContextMenu
{
@public
  NSInteger upAfterPolls;
  NSInteger polls;
  NSInteger launches;
}
@end

@implementation TGitConnecting
- (id)fswatcherProxy
{
  polls++;
  if (upAfterPolls >= 0 && polls > upAfterPolls)
    {
      return [[TFakeWatcher new] autorelease];
    }
  return nil;
}
- (void)launchFSWatcher
{
  launches++;
}
- (BOOL)isConnected
{
  return fswatcher != nil;
}
@end

static void runFor(NSTimeInterval seconds)
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow: seconds];

  while ([limit timeIntervalSinceNow] > 0)
    {
      [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
                               beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
    }
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  TGitConnecting *git = [TGitConnecting new];

  git->upAfterPolls = -1;
  [git ensureWatcher];
  runFor(4.0);
  PASS([git isConnected] == NO, "a watcher that never comes up is given up on");
  PASS(git->launches == 1, "after launching it once");

  git->polls = 0;
  git->upAfterPolls = 3;
  [git ensureWatcher];
  runFor(2.0);
  PASS([git isConnected], "a later attempt polls again until the watcher is up");

  [git release];
  [pool release];
  return 0;
}
