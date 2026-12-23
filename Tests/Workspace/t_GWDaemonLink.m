/* SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 *
 * t_GWDaemonLink - Workspace's link to a helper daemon goes down, launching
 * and up explicitly, and tells its owner how a connect ended and when a
 * connection died.
 *
 * The death is told on a later turn of the run loop.  Workspace answers it
 * with a modal alert; run from inside the dying connection's own
 * notification, that alert nested a run loop inside the port's teardown,
 * and a quit arriving there ended the application from the middle of it.
 */

#import "Testing.h"
#import <Foundation/Foundation.h>
#import <signal.h>
#import <sys/wait.h>
#import <unistd.h>

#include "../../Workspace/GWDaemonLink.m"

@protocol TDaemon
- (int)answer;
@end

@interface TServer : NSObject <TDaemon>
@end
@implementation TServer
- (int)answer
{
  return 42;
}
@end

@interface TOwner : NSObject {
@public
  int ups;
  int deaths;
  id lastProxy;
}
@end
@implementation TOwner
- (void)linkEnded:(GWDaemonLink *)link
{
  ups++;
  lastProxy = [link proxy];
}
- (void)linkDied:(GWDaemonLink *)link
{
  deaths++;
}
@end

static void runFor(NSTimeInterval seconds, BOOL (^done)(void))
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow:seconds];

  while (done() == NO && [end timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  }
}

/* A daemon registered as name in a child process.  Both are forked before
 * the test uses distributed objects itself, which a child would inherit. */
static pid_t serve(NSString *name)
{
  pid_t child = fork();

  if (child == 0) {
    NSConnection *conn = [NSConnection new];
    TServer *server = [TServer new];

    [conn setRootObject:server];
    if ([conn registerName:name] == NO) {
      _exit(1);
    }
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:20]];
    _exit(0);
  }
  return child;
}

static void waitForDaemon(NSString *name)
{
  runFor(5, ^BOOL {
    return [NSConnection rootProxyForConnectionWithRegisteredName:name host:@""] != nil;
  });
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *name = [NSString stringWithFormat:@"t_GWDaemonLink_%d", (int)getpid()];
  NSString *name2 = [name stringByAppendingString:@"_2"];
  TOwner *owner = [TOwner new];
  GWDaemonLink *link;
  pid_t child;
  pid_t child2;

  link = [[GWDaemonLink alloc] initWithName:@"t-gwdaemonlink-no-such-tool"
                                  arguments:nil
                                   protocol:@protocol(TDaemon)
                                       wait:1
                                     target:owner
                                   upAction:@selector(linkEnded:)
                                 diedAction:@selector(linkDied:)];
  PASS([link daemonState] == GWDaemonDown && [link proxy] == nil, "a new link is down");
  [link connect];
  PASS([link daemonState] == GWDaemonDown && owner->ups == 1 && owner->lastProxy == nil,
       "a daemon that neither runs nor is installed ends the connect down at once");
  [link release];

  /* A tool that starts but never registers: true exits at once. */
  owner->ups = 0;
  link = [[GWDaemonLink alloc] initWithName:@"true"
                                  arguments:nil
                                   protocol:@protocol(TDaemon)
                                       wait:0.5
                                     target:owner
                                   upAction:@selector(linkEnded:)
                                 diedAction:@selector(linkDied:)];
  [link connect];
  PASS([link daemonState] == GWDaemonLaunching && owner->ups == 0,
       "a daemon that does not run yet is started and looked for");
  runFor(3, ^BOOL {
    return owner->ups > 0;
  });
  PASS([link daemonState] == GWDaemonDown && owner->ups == 1 && owner->lastProxy == nil,
       "one that never answers ends the connect down when the wait is over");
  [link release];

  child = serve(name);
  child2 = serve(name2);
  waitForDaemon(name);
  waitForDaemon(name2);

  owner->ups = 0;
  link = [[GWDaemonLink alloc] initWithName:name
                                  arguments:nil
                                   protocol:@protocol(TDaemon)
                                       wait:1
                                     target:owner
                                   upAction:@selector(linkEnded:)
                                 diedAction:@selector(linkDied:)];
  [link connect];
  PASS([link daemonState] == GWDaemonUp && owner->ups == 1 && owner->lastProxy != nil,
       "a running daemon is connected at once");
  PASS([(id<TDaemon>)[link proxy] answer] == 42, "and its proxy reaches it");
  [link connect];
  PASS(owner->ups == 1, "connecting a link that is up does nothing");

  kill(child, SIGKILL);
  waitpid(child, NULL, 0);
  /* A message to the dead daemon fails and makes the death noticed. */
  runFor(5, ^BOOL {
    NS_DURING
    [(id<TDaemon>)[link proxy] answer];
    NS_HANDLER
    NS_ENDHANDLER
    return owner->deaths > 0;
  });
  PASS(owner->deaths == 1 && [link daemonState] == GWDaemonDown && [link proxy] == nil,
       "when the daemon dies the link goes down and tells its owner");
  [link release];

  /* The same, with the death noticed by the connection itself. */
  owner->ups = 0;
  owner->deaths = 0;
  link = [[GWDaemonLink alloc] initWithName:name2
                                  arguments:nil
                                   protocol:@protocol(TDaemon)
                                       wait:1
                                     target:owner
                                   upAction:@selector(linkEnded:)
                                 diedAction:@selector(linkDied:)];
  [link connect];
  PASS([link daemonState] == GWDaemonUp, "the link is up with the second daemon");
  [[(NSDistantObject *)[link proxy] connectionForProxy] invalidate];
  PASS([link daemonState] == GWDaemonDown && [link proxy] == nil,
       "a dead connection takes the link down at once");
  PASS(owner->deaths == 0, "but the owner is not told from inside the connection's teardown");
  runFor(2, ^BOOL {
    return owner->deaths > 0;
  });
  PASS(owner->deaths == 1, "it is told on a later turn of the run loop");
  [link connect];
  PASS([link daemonState] == GWDaemonUp && owner->ups == 2, "and can connect again");

  /* A link given up between the death and that turn tells nothing: the
   * owner, quitting, has already let it go. */
  [[(NSDistantObject *)[link proxy] connectionForProxy] invalidate];
  [link disconnect];
  runFor(0.5, ^BOOL {
    return owner->deaths > 1;
  });
  PASS(owner->deaths == 1, "a link disconnected before then does not tell of the death");
  [link release];
  kill(child2, SIGKILL);
  waitpid(child2, NULL, 0);

  [owner release];
  [pool release];
  return 0;
}
