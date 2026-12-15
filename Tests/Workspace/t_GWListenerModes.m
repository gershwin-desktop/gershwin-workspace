/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GWListenerModes.m - another process must reach the application while
 * one of its alerts is up. The main run loop then runs in the modal panel
 * mode; when the listener connection does not take requests there,
 * NSWorkspace clients time out and start a second Workspace. The client is
 * a thread of this process with its own connection, which goes through the
 * same name server and ports. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "../../Workspace/GWListenerModes.h"

@interface Provider : NSObject
@end
@implementation Provider
@end

@interface Client : NSObject
{
@public
  NSString *name;
  volatile BOOL done;
  volatile BOOL answered;
}
- (void)reach:(id)ignored;
@end
@implementation Client
- (void)reach:(id)ignored
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NS_DURING
    {
      NSConnection *conn = [NSConnection connectionWithRegisteredName: name
                                                                 host: @""];
      [conn setRequestTimeout: 2.0];
      [conn setReplyTimeout: 2.0];
      answered = ([conn rootProxy] != nil);
    }
  NS_HANDLER
    {
      answered = NO;
    }
  NS_ENDHANDLER
  done = YES;
  [pool release];
}
@end

static BOOL ReachedIn(NSString *mode, NSString *name)
{
  Client *client = [[Client new] autorelease];
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 4.0];

  client->name = name;
  [NSThread detachNewThreadSelector: @selector(reach:)
                           toTarget: client
                         withObject: nil];
  while (!client->done && [deadline timeIntervalSinceNow] > 0)
    {
      [[NSRunLoop currentRunLoop]
             runMode: mode
          beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.05]];
    }
  return client->answered;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  Provider *provider = [Provider new];
  NSString *name;

  [NSApplication sharedApplication];
  /* What -[NSApplication setServicesProvider:] does under the name of the
   * application's bundle, which a test tool does not have. */
  name = [NSString stringWithFormat: @"t_GWListenerModes-%d",
                   [[NSProcessInfo processInfo] processIdentifier]];
  NSRegisterServicesProvider(provider, name);

  START_SET("listener takes requests while a modal panel runs")
  PASS(ReachedIn(NSDefaultRunLoopMode, name),
       "another process reaches the application while no panel is up");
  GWListenerServesModalPanels();
  PASS(ReachedIn(NSModalPanelRunLoopMode, name),
       "another process reaches the application during an alert");
  NSRegisterServicesProvider(provider, name);
  GWListenerServesModalPanels();
  PASS(ReachedIn(NSModalPanelRunLoopMode, name),
       "a replaced listener is reached during an alert as well");
  END_SET("listener takes requests while a modal panel runs")

  [provider release];
  [arp release];
  return 0;
}
