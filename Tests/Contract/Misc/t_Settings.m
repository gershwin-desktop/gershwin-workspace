/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_Settings.m - preferences written by other tools and the idle cost of
 * the application: Q-B-0208 (an external change survives the application's
 * own writes), Q-B-0131 (no scan timer while nothing bounces; the bound
 * is far above what the old application uses when idle). */

#import "Testing.h"
#import "WTPExpect.h"
#import "MiscSupport.h"

static WTPClient *client;

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];

  client = [WTPClient connectWithTimeout: 3.0];

  START_SET("Q-B-0208 external preference change survives")
    NSString *plist = [NSHomeDirectory()
        stringByAppendingPathComponent: @"Library/Preferences/org.gnustep.Workspace.plist"];
    NSMutableDictionary *d;
    NSString *root;
    NSNumber *win = nil;
    NSNumber *marker = [NSNumber numberWithInt: 4242];
    NSDictionary *after;

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    d = [NSMutableDictionary dictionaryWithContentsOfFile: plist];
    if (d == nil)
      {
        d = [NSMutableDictionary dictionary];
      }
    [d setObject: marker forKey: @"dockmagnifiedsize"];
    PASS([d writeToFile: plist atomically: YES], "Q-B-0208 another tool writes the preference file")
    root = MSFreshRoot(@"prefs");
    MSWriteFile(root, @"a.txt", @"x");
    MSOpen(client, root, YES, &win);
    [client.app performMenuItem: @"View > as List"];
    [client waitUntilIdle: 30.0];
    [client.app performMenuItem: @"View > as Icons"];
    [client.app closeWindow: win];
    [client waitUntilIdle: 30.0];
    [NSThread sleepForTimeInterval: 2.0];
    after = [NSDictionary dictionaryWithContentsOfFile: plist];
    PASS([[after objectForKey: @"dockmagnifiedsize"] isEqual: marker],
         "Q-B-0208 the application's own writes keep the value another tool stored")
    d = [NSMutableDictionary dictionaryWithContentsOfFile: plist];
    [d removeObjectForKey: @"dockmagnifiedsize"];
    [d writeToFile: plist atomically: YES];
  END_SET("Q-B-0208 external preference change survives")

  START_SET("Q-B-0131 idle application does not spin")
    int pid;
    long t0, t1;
    /* Idle for 5 s the old application uses a handful of ticks; the bound
     * allows 50 ticks (0.5 s of CPU in 5 s) to stay safe on a busy host. */
    const long bound = 50;

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 30.0];
    [NSThread sleepForTimeInterval: 1.0];
    pid = MSAppPid();
    PASS(pid > 0, "Q-B-0131 the application process was found")
    t0 = MSCpuTicks(pid);
    [NSThread sleepForTimeInterval: 5.0];
    t1 = MSCpuTicks(pid);
    PASS(t0 >= 0 && t1 >= 0 && t1 - t0 <= bound,
         "Q-B-0131 CPU over 5 idle seconds stays under an upper bound of %ld ticks (used %ld)", bound,
         t1 - t0)
  END_SET("Q-B-0131 idle application does not spin")

  (void)fm;
  [pool release];
  return 0;
}
