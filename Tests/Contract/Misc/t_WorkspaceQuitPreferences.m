/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_WorkspaceQuitPreferences.m - a folder's view and window state lives in
 * the .DS_Store records (bwsp under the folder's name in its parent) and
 * is not mirrored into the classic desktop's own preferences file in the
 * home, neither on a change, on close nor on quit (S-VIEW-383).  An early
 * version of the old application wrote such a mirror; it was dropped
 * because the other system never reads it.  The file is named to run last
 * in the suite: it restarts the application, which the old one does not
 * take well for the tests after it (see Viewers/t_WorkspaceRestartViewStyle). */

#import "Testing.h"
#import "WTPExpect.h"
#import "WTPRestart.h"
#import "MiscSupport.h"

/* Interop identifier: the name of the other system's file manager
 * preferences file.  Kept in this one place. */
static NSString *const MSClassicPreferencesName = @"com.apple.finder.plist";

/* Every file under the home whose name is the classic preferences file's,
 * in any case. */
static NSArray *classicPreferenceFiles(void)
{
  NSString *home = NSHomeDirectory();
  NSDirectoryEnumerator *e = [[NSFileManager defaultManager] enumeratorAtPath: home];
  NSMutableArray *found = [NSMutableArray array];
  NSString *rel;

  while ((rel = [e nextObject]) != nil)
    {
      if ([[rel lastPathComponent] caseInsensitiveCompare: MSClassicPreferencesName]
          == NSOrderedSame)
        {
          [found addObject: rel];
        }
    }
  return found;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Misc: no classic preferences mirror of folder state")
    NSString *root, *child;
    NSNumber *win = nil;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    if ([[[[NSProcessInfo processInfo] environment] objectForKey: @"WTP_APP_PIDFILE"] length] == 0)
      {
        SKIP("not run by run-contract.sh, which alone can take a restarted application")
      }
    root = MSFreshRoot(@"quitprefs");
    child = [root stringByAppendingPathComponent: @"child"];
    [[NSFileManager defaultManager] createDirectoryAtPath: child
                              withIntermediateDirectories: YES
                                               attributes: nil
                                                    error: NULL];
    MSWriteFile(child, @"a.txt", @"x");

    MSOpen(client, child, YES, &win);
    PASS(win != nil, "a window of the folder opens")
    if (win == nil)
      {
        SKIP("no window")
      }
    [client.app performMenuItem: @"View > as List"];
    [client waitUntilIdle: 30.0];
    [client.app setFrame: @"{{111, 122}, {533, 344}}" ofWindow: win];
    [client waitUntilIdle: 30.0];
    PASS([classicPreferenceFiles() count] == 0,
         "S-VIEW-383 changing the view and the window writes no classic preferences file (%s)",
         WTPStr(classicPreferenceFiles()))

    [client.app closeWindow: win];
    [client waitUntilIdle: 30.0];
    MS_POLL(MSRecord(root, @"child", @"bwsp") != nil, 10.0);
    PASS(MSRecord(root, @"child", @"bwsp") != nil,
         "S-VIEW-383 the window record is kept under the folder's name in its parent's store")
    PASS([classicPreferenceFiles() count] == 0,
         "S-VIEW-383 closing the window writes no classic preferences file (%s)",
         WTPStr(classicPreferenceFiles()))

    client = WTPRestartApp();
    PASS(client != nil, "the application quits and starts again")
    PASS([classicPreferenceFiles() count] == 0,
         "S-VIEW-383 quitting writes no classic preferences file (%s)",
         WTPStr(classicPreferenceFiles()))
    [[NSFileManager defaultManager] removeItemAtPath: root error: NULL];
  END_SET("Misc: no classic preferences mirror of folder state")
  [pool release];
  return 0;
}
