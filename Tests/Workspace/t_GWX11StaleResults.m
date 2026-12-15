/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GWX11StaleResults.m - a scan result belongs to the registration it was
 * taken from. The scan thread works on a snapshot; when the app quits and is
 * launched again before the result reaches the main thread, the old
 * instance's "terminated" must not drop the new instance's registration or
 * take its Dock entry down. No display is needed: only the main-thread
 * apply step is exercised. */

#include "../../Workspace/GWProcessOwnership.m"
#include "../../Workspace/X11AppSupport.m"
#import "Testing.h"
#import <Foundation/Foundation.h>

/* Private in X11AppSupport.m; implemented there. */
@interface GWX11AppManager (MonitorApply)
- (void)applyMonitorResults:(NSDictionary *)results;
@end

@interface GWX11AppManager (StaleProbe)
- (BOOL)probeIsRegistered:(NSString *)name;
@end
@implementation GWX11AppManager (StaleProbe)
- (BOOL)probeIsRegistered:(NSString *)name
{
  return [x11Apps objectForKey:name] != nil;
}
@end

@interface StaleDelegate : NSObject <GWX11AppManagerDelegate> {
@public
  int launched;
  int terminated;
  int appeared;
}
@end
@implementation StaleDelegate
- (void)x11AppDidLaunch:(NSString *)n path:(NSString *)p pid:(pid_t)pid
{
  launched++;
}
- (void)x11AppDidTerminate:(NSString *)n path:(NSString *)p
{
  terminated++;
}
- (void)x11AppWindowsDidAppear:(NSString *)n path:(NSString *)p
{
  appeared++;
}
@end

static NSDictionary *Result(NSString *key, pid_t pid)
{
  NSDictionary *app =
      [NSDictionary dictionaryWithObjectsAndKeys:@"xterm", @"name", @"/usr/bin/xterm", @"path",
                                                 [NSNumber numberWithInt:(int)pid], @"pid", nil];
  NSString *other = [key isEqual:@"appeared"] ? @"terminated" : @"appeared";
  return [NSDictionary
      dictionaryWithObjectsAndKeys:[NSArray arrayWithObject:app], key, [NSArray array], other, nil];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  GWX11AppManager *manager = [GWX11AppManager sharedManager];
  StaleDelegate *delegate = [StaleDelegate new];
  /* Any live process other than this one stands in for the new instance. */
  pid_t current = getppid();
  pid_t previous = current + 100000;

  [manager setDelegate:delegate];

  START_SET("X11 monitor results apply only to their own registration")
  [manager registerX11App:@"xterm" path:@"/usr/bin/xterm" pid:current];
  PASS(delegate->launched == 1, "the new instance is registered");

  [manager applyMonitorResults:Result(@"terminated", previous)];
  PASS([manager probeIsRegistered:@"xterm"],
       "an earlier instance's termination keeps the new registration");
  PASS(delegate->terminated == 0, "an earlier instance's termination is not reported");

  [manager applyMonitorResults:Result(@"appeared", previous)];
  PASS(delegate->appeared == 0, "an earlier instance's window does not count for the new one");

  [manager applyMonitorResults:Result(@"appeared", current)];
  PASS(delegate->appeared == 1, "the instance's own window is reported");

  [manager applyMonitorResults:Result(@"terminated", current)];
  PASS(![manager probeIsRegistered:@"xterm"],
       "the instance's own termination drops its registration");
  PASS(delegate->terminated == 1, "the instance's own termination is reported");

  [manager applyMonitorResults:Result(@"terminated", current)];
  PASS(delegate->terminated == 1, "a result for a registration already gone is not reported again");
  END_SET("X11 monitor results apply only to their own registration")

  [manager setDelegate:nil];
  [delegate release];
  [arp release];
  return 0;
}
