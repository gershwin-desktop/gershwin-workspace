/* SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDaemonLink.h"

/* How often a daemon being started is looked for. */
#define GW_DAEMON_PROBE_INTERVAL 0.2

@implementation GWDaemonLink

- (id)initWithName:(NSString *)name
         arguments:(NSArray *)arguments
          protocol:(Protocol *)protocol
              wait:(NSTimeInterval)wait
            target:(id)target
          upAction:(SEL)upAction
        diedAction:(SEL)diedAction
{
  self = [super init];
  if (self) {
    _name = [name copy];
    _arguments = [arguments copy];
    _protocol = protocol;
    _wait = wait;
    _target = target;
    _upAction = upAction;
    _diedAction = diedAction;
    _state = GWDaemonDown;
  }
  return self;
}

- (void)dealloc
{
  [self disconnect];
  [_name release];
  [_arguments release];
  [super dealloc];
}

- (GWDaemonState)daemonState
{
  return _state;
}

- (id)proxy
{
  if (_state == GWDaemonUp && [[(NSDistantObject *)_proxy connectionForProxy] isValid]) {
    return _proxy;
  }
  return nil;
}

/* Takes the daemon's proxy if it runs; YES when the link is up then. */
- (BOOL)adoptRunningDaemon
{
  id proxy = [NSConnection rootProxyForConnectionWithRegisteredName:_name host:@""];

  if (proxy == nil) {
    return NO;
  }
  _proxy = [proxy retain];
  [_proxy setProtocolForProxy:_protocol];
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(connectionDidDie:)
                                               name:NSConnectionDidDieNotification
                                             object:[_proxy connectionForProxy]];
  _state = GWDaemonUp;
  return YES;
}

- (void)stopProbing
{
  [_probe invalidate];
  _probe = nil;
  [_deadline release];
  _deadline = nil;
}

/* Ends a connect, up or not, and tells the target. */
- (void)finishConnect
{
  [self stopProbing];
  if (_state != GWDaemonUp) {
    _state = GWDaemonDown;
  }
  [_target performSelector:_upAction withObject:self];
}

- (void)connect
{
  NSString *tool;

  if (_state != GWDaemonDown) {
    return;
  }
  if ([self adoptRunningDaemon]) {
    [self finishConnect];
    return;
  }
  tool = [NSTask launchPathForTool:_name];
  if (tool == nil) {
    NSLog(@"%@ tool not found; it is unavailable", _name);
    [self finishConnect];
    return;
  }
  [NSTask launchedTaskWithLaunchPath:tool arguments:_arguments];
  _state = GWDaemonLaunching;
  _deadline = [[NSDate alloc] initWithTimeIntervalSinceNow:_wait];
  _probe = [NSTimer scheduledTimerWithTimeInterval:GW_DAEMON_PROBE_INTERVAL
                                            target:self
                                          selector:@selector(probe:)
                                          userInfo:nil
                                           repeats:YES];
}

- (void)probe:(NSTimer *)timer
{
  if ([self adoptRunningDaemon] || [_deadline timeIntervalSinceNow] <= 0) {
    [self finishConnect];
  }
}

- (void)dropProxy
{
  [[NSNotificationCenter defaultCenter] removeObserver:self
                                                  name:NSConnectionDidDieNotification
                                                object:nil];
  [_proxy release];
  _proxy = nil;
  _state = GWDaemonDown;
}

/* A death not told yet is not told after a disconnect: the owner let the
 * link go, when quitting for one. */
- (void)disconnect
{
  [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(tellDied) object:nil];
  [self stopProbing];
  [self dropProxy];
}

- (void)tellDied
{
  [_target performSelector:_diedAction withObject:self];
}

/* The proxy of a dead connection must not be messaged any more, so it is
 * dropped at once.  The owner is told on a later turn of the run loop: this
 * runs inside the connection's teardown, below the port that is closing
 * the socket, and the owner answers with a modal alert, whose run loop
 * would run there, and a quit arriving in it would end the application
 * from the middle of that teardown. */
- (void)connectionDidDie:(NSNotification *)notification
{
  [self dropProxy];
  [self performSelector:@selector(tellDied) withObject:nil afterDelay:0];
}

@end
