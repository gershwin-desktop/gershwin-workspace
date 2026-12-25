/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_OpenQueue.m - S-SHELL-150 to S-SHELL-155: several documents opened at
 * once with an application that is not running yet all arrive, in order,
 * although the application takes a while before it can be asked; an X11
 * program that never answers comes forward at once when it is opened
 * again, and no second copy of it is started.
 *
 * The slow application is a real GNUstep application this test builds: it
 * waits 2.5 s before it registers, writes one line for each file it is
 * asked to open and one for each copy that starts. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"

static NSString *const SlowSource =
  @"#import <AppKit/AppKit.h>\n"
  @"static void Note(NSString *line)\n"
  @"{\n"
  @"  NSString *log = [NSHomeDirectory() stringByAppendingPathComponent: @\"wtp-openqueue.log\"];\n"
  @"  NSFileHandle *h;\n"
  @"  if (![[NSFileManager defaultManager] fileExistsAtPath: log])\n"
  @"    [[NSFileManager defaultManager] createFileAtPath: log contents: nil attributes: nil];\n"
  @"  h = [NSFileHandle fileHandleForWritingAtPath: log];\n"
  @"  [h seekToEndOfFile];\n"
  @"  [h writeData: [[line stringByAppendingString: @\"\\n\"] dataUsingEncoding: NSUTF8StringEncoding]];\n"
  @"  [h closeFile];\n"
  @"}\n"
  @"@interface SlowDelegate : NSObject\n"
  @"@end\n"
  @"@implementation SlowDelegate\n"
  @"- (void) applicationWillFinishLaunching: (NSNotification *)n\n"
  @"{\n"
  @"  [NSThread sleepForTimeInterval: 2.5];\n"
  @"}\n"
  @"- (BOOL) application: (NSApplication *)a openFile: (NSString *)f\n"
  @"{\n"
  @"  Note([@\"open \" stringByAppendingString: [f lastPathComponent]]);\n"
  @"  return YES;\n"
  @"}\n"
  @"- (BOOL) application: (NSApplication *)a openTempFile: (NSString *)f\n"
  @"{\n"
  @"  Note([@\"temp \" stringByAppendingString: [f lastPathComponent]]);\n"
  @"  return YES;\n"
  @"}\n"
  @"@end\n"
  @"int main(int argc, const char **argv)\n"
  @"{\n"
  @"  NSAutoreleasePool *pool = [NSAutoreleasePool new];\n"
  @"  Note([NSString stringWithFormat: @\"start %d\", (int)getpid()]);\n"
  @"  [NSApplication sharedApplication];\n"
  @"  [NSApp setDelegate: [SlowDelegate new]];\n"
  @"  [NSApp run];\n"
  @"  [pool release];\n"
  @"  return 0;\n"
  @"}\n";

static NSString *const SlowMakefile =
  @"include $(GNUSTEP_MAKEFILES)/common.make\n"
  @"APP_NAME = WtpSlowOpen\n"
  @"WtpSlowOpen_OBJC_FILES = main.m\n"
  @"include $(GNUSTEP_MAKEFILES)/application.make\n";

static NSString *const SlowInfo =
  @"{ NSTypes = ( { NSName = WtpSlowDocument; NSRole = Editor; "
  @"NSUnixExtensions = ( wtpslow ); } ); }\n";

static NSString *LogPath(void)
{
  return [ShHome() stringByAppendingPathComponent: @"wtp-openqueue.log"];
}

/* The lines of the log that start with prefix, without it; an empty
 * prefix takes every line. */
static NSArray *LogLines(NSString *prefix)
{
  NSString *text = [NSString stringWithContentsOfFile: LogPath()];
  NSArray *lines = [text componentsSeparatedByString: @"\n"];
  NSMutableArray *found = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [lines count]; i++)
    {
      NSString *line = [lines objectAtIndex: i];

      if ([line length] > 0 && ([prefix length] == 0 || [line hasPrefix: prefix]))
        {
          [found addObject: [line substringFromIndex: [prefix length]]];
        }
    }
  return found;
}

/* The names that arrived, once count of them have or the time is up. */
static NSArray *WaitOpened(NSString *prefix, NSUInteger count, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  while ([LogLines(prefix) count] < count && [deadline timeIntervalSinceNow] > 0)
    {
      [NSThread sleepForTimeInterval: 0.2];
    }
  return LogLines(prefix);
}

/* Whether File > Open With lists the application for the selected item:
 * the running application has read the list the test registered. */
static BOOL WaitClaimed(WTPClient *client, NSNumber *window, NSString *item, NSString *name)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 20.0];

  do
    {
      NSArray *menu;
      NSUInteger i;

      [client.app selectItems: [NSArray arrayWithObject: item] inWindow: window];
      [client waitUntilIdle: 10.0];
      menu = ShMenu(client, @"File > Open With");
      for (i = 0; i < [menu count]; i++)
        {
          if ([[[[menu objectAtIndex: i] objectForKey: WTPMenuPath] lastPathComponent]
                  rangeOfString: name].location != NSNotFound)
            {
              return YES;
            }
        }
      [NSThread sleepForTimeInterval: 0.5];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return NO;
}

/* Registers the bundles of ~/Applications and has every running
 * NSWorkspace read the list again, the application under test included. */
static void Register(NSString *application, NSString *extension)
{
  ShSh(@"make_services >/dev/null 2>&1", NULL);
  [[NSWorkspace sharedWorkspace] findApplications];
  [[NSWorkspace sharedWorkspace] setBestApp: application inRole: nil forExtension: extension];
}

/* The window that has the focus, by number. */
static NSString *ActiveWindow(void)
{
  return [ShX(@"getactivewindow")
      stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

/* The mapped windows whose instance name is instance. */
static NSArray *WindowsOf(NSString *instance)
{
  NSString *out = ShX([NSString stringWithFormat: @"search --onlyvisible --classname '^%@$'", instance]);
  NSArray *lines = [out componentsSeparatedByString: @"\n"];
  NSMutableArray *ids = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [lines count]; i++)
    {
      if ([[lines objectAtIndex: i] length] > 0)
        {
          [ids addObject: [lines objectAtIndex: i]];
        }
    }
  return ids;
}

static BOOL ActiveIs(NSString *instance)
{
  return [WindowsOf(instance) containsObject: ActiveWindow()];
}

static BOOL WaitActive(NSString *instance, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      if (ActiveIs(instance))
        {
          return YES;
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return NO;
}

static NSUInteger WindowsOfInstance(NSString *instance)
{
  return [WindowsOf(instance) count];
}

/* Waits until the viewer numbered n is the key window of the application
 * under test, so that File > Open acts on its selection: the focus the
 * window manager gives it reaches the application a moment later. */
static BOOL WaitKey(WTPClient *client, NSString *root, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      if ([[ShViewerFor(client, root, 0.5) objectForKey: WTPWindowKey] boolValue])
        {
          return YES;
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return NO;
}

/* A real click on the icon of name in window n: it selects the item and
 * makes the window key where the window manager's focus alone did not.
 * Only the old application needs it for that: a search by name can find
 * the frame the window manager put around the viewer first, and its
 * toolkit makes no window key when the frame is activated (S-SHELL-340). */
static void ClickItem(WTPClient *client, NSNumber *n, NSString *name)
{
  NSRect r = NSRectFromString([ShItemNamed(client, n, name) objectForKey: WTPItemIconFrame]);
  int height = [[[[ShX(@"getdisplaygeometry") stringByTrimmingCharactersInSet:
                     [NSCharacterSet whitespaceAndNewlineCharacterSet]]
                    componentsSeparatedByString: @" "] lastObject] intValue];

  if (!NSIsEmptyRect(r) && height > 0)
    {
      ShX([NSString stringWithFormat: @"mousemove %d %d click 1", (int)NSMidX(r),
                                      height - (int)NSMidY(r)]);
      [client waitUntilIdle: 10.0];
    }
}

/* Gives the viewer of root the focus, so that whatever comes forward next
 * is seen to take it.  The window manager may take a moment, so the
 * request is made again a few times. */
static BOOL FocusViewer(NSString *root)
{
  int round;

  for (round = 0; round < 4 && ActiveIs(@"wtpxclock"); round++)
    {
      NSString *ids = ShX([NSString stringWithFormat: @"search --onlyvisible --pid %@ --name '%@'",
                                                      ShAppPid(), [root lastPathComponent]]);
      NSArray *lines = [ids componentsSeparatedByString: @"\n"];
      NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 2.0];

      if ([[lines objectAtIndex: 0] length] > 0)
        {
          ShX([NSString stringWithFormat: @"windowactivate %@", [lines objectAtIndex: 0]]);
        }
      while (ActiveIs(@"wtpxclock") && [deadline timeIntervalSinceNow] > 0)
        {
          [NSThread sleepForTimeInterval: 0.2];
        }
    }
  return !ActiveIs(@"wtpxclock");
}

/* Where the window manager did not move the focus on request (the old
 * application on Debian at e40a1b7d), a click on an item of the viewer
 * does, as for a user. */
static BOOL ClickFocus(WTPClient *client, NSNumber *n, NSString *name)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 3.0];

  ClickItem(client, n, name);
  while (ActiveIs(@"wtpxclock") && [deadline timeIntervalSinceNow] > 0)
    {
      [NSThread sleepForTimeInterval: 0.2];
    }
  return !ActiveIs(@"wtpxclock");
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("documents for an application that is starting")
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *apps = [ShHome() stringByAppendingPathComponent: @"Applications"];
    NSString *root, *build, *app;
    NSNumber *n;
    NSArray *opened, *want;
    int status = -1;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = ShFixture(@"openqueue");
    build = ShFixture(@"openqueue-build");
    ShWrite([build stringByAppendingPathComponent: @"main.m"], SlowSource);
    ShWrite([build stringByAppendingPathComponent: @"GNUmakefile"], SlowMakefile);
    ShWrite([build stringByAppendingPathComponent: @"WtpSlowOpenInfo.plist"], SlowInfo);
    ShSh([NSString stringWithFormat: @"cd '%@' && $(command -v gmake || echo make) messages=no"
                                     @" >build.log 2>&1", build], &status);
    app = [apps stringByAppendingPathComponent: @"WtpSlowOpen.app"];
    [fm removeItemAtPath: app error: NULL];
    ShSh([NSString stringWithFormat: @"mkdir -p '%@' && cp -R '%@/WtpSlowOpen.app' '%@/'",
                                     apps, build, apps], NULL);
    PASS(status == 0 && [fm isExecutableFileAtPath: [app stringByAppendingPathComponent: @"WtpSlowOpen"]],
         "the slow test application builds (%s)",
         [[NSString stringWithContentsOfFile: [build stringByAppendingPathComponent: @"build.log"]]
             UTF8String])
    Register(@"WtpSlowOpen.app", @"wtpslow");
    [fm removeItemAtPath: LogPath() error: NULL];

    ShWrite([root stringByAppendingPathComponent: @"a.wtpslow"], @"a");
    ShWrite([root stringByAppendingPathComponent: @"b.wtpslow"], @"b");
    ShWrite([root stringByAppendingPathComponent: @"c.wtpslow"], @"c");
    [client.app openFolder: root newBrowser: YES];
    [client waitUntilIdle: 10.0];
    n = [ShViewerFor(client, root, 5.0) objectForKey: WTPWindowNumber];
    PASS(WaitClaimed(client, n, @"a.wtpslow", @"WtpSlowOpen"),
         "the application under test knows that the slow application opens the documents")

    [client.app selectItems: [NSArray arrayWithObjects: @"a.wtpslow", @"b.wtpslow", @"c.wtpslow", nil]
                   inWindow: n];
    [client waitUntilIdle: 10.0];
    [client.app performMenuItem: @"File > Open"];
    opened = WaitOpened(@"open ", 3, 20.0);
    want = [NSArray arrayWithObjects: @"a.wtpslow", @"b.wtpslow", @"c.wtpslow", nil];
    WTP_PASS_FIXED([opened isEqual: want],
                   "S-SHELL-151", "three documents opened at once all arrive, in order (%s)",
                   [[opened description] UTF8String]);
    PASS([LogLines(@"start ") count] == 1,
         "S-SHELL-150 one copy of the application is started for them (%s)",
         [[LogLines(@"start ") description] UTF8String])

    /* Once it runs, a document goes to it at once and no copy starts. */
    ShWrite([root stringByAppendingPathComponent: @"d.wtpslow"], @"d");
    [client waitUntilIdle: 10.0];
    [client.app selectItems: [NSArray arrayWithObject: @"d.wtpslow"] inWindow: n];
    [client waitUntilIdle: 10.0];
    [client.app performMenuItem: @"File > Open"];
    opened = WaitOpened(@"open ", 4, 10.0);
    PASS([[opened lastObject] isEqual: @"d.wtpslow"] && [LogLines(@"start ") count] == 1,
         "S-SHELL-150 a document for the running application goes to it (%s)",
         [[opened description] UTF8String])

    ShSh(@"pkill -u $(id -u) -x WtpSlowOpen", NULL);
    [NSThread sleepForTimeInterval: 2.0];

    /* Temporary files another program asks the workspace to open, the
     * same way (S-SHELL-155). */
    [fm removeItemAtPath: LogPath() error: NULL];
    ShWrite([root stringByAppendingPathComponent: @"e.wtpslow"], @"e");
    ShWrite([root stringByAppendingPathComponent: @"f.wtpslow"], @"f");
    [[NSWorkspace sharedWorkspace] openTempFile: [root stringByAppendingPathComponent: @"e.wtpslow"]];
    [[NSWorkspace sharedWorkspace] openTempFile: [root stringByAppendingPathComponent: @"f.wtpslow"]];
    /* The system's own start hands a temporary file to the application's
     * open-file method, a running one gets it as a temporary file. */
    opened = WaitOpened(@"", 3, 20.0);
    want = [NSArray arrayWithObjects: @"open e.wtpslow", @"temp f.wtpslow", nil];
    WTP_PASS_FIXED([opened count] == 3 && [LogLines(@"start ") count] == 1
                     && [[opened subarrayWithRange: NSMakeRange(1, 2)] isEqual: want],
                   "S-SHELL-155", "two temporary files arrive, in order, in one copy (%s)",
                   [[opened description] UTF8String]);

    ShSh(@"pkill -u $(id -u) -x WtpSlowOpen", NULL);
    [NSThread sleepForTimeInterval: 1.0];
    ShCloseViewersUnder(client, root);
    [fm removeItemAtPath: root error: NULL];
    [fm removeItemAtPath: build error: NULL];
    [fm removeItemAtPath: app error: NULL];
    [fm removeItemAtPath: LogPath() error: NULL];
  END_SET("documents for an application that is starting")

  START_SET("an X11 program comes forward")
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *apps = [ShHome() stringByAppendingPathComponent: @"Applications"];
    NSString *root, *app;
    NSNumber *n;
    NSDate *launched;
    BOOL key;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = ShFixture(@"openqueue-x11");
    app = [apps stringByAppendingPathComponent: @"WtpXClock.app"];
    [fm removeItemAtPath: app error: NULL];
    /* A bundle around a plain X11 program: it never registers with
     * GNUstep, so it can never be asked to open a file. */
    ShWrite([app stringByAppendingPathComponent: @"Resources/Info-gnustep.plist"],
            @"{ NSExecutable = WtpXClock; ApplicationName = WtpXClock; NSTypes = ( { NSName ="
            @" WtpXClockDocument; NSRole = Viewer; NSUnixExtensions = ( wtpx11 ); } ); }");
    ShWrite([app stringByAppendingPathComponent: @"WtpXClock"],
            @"#!/bin/sh\nexec xclock -name wtpxclock\n");
    ShSh([NSString stringWithFormat: @"chmod +x '%@/WtpXClock'", app], NULL);
    Register(@"WtpXClock.app", @"wtpx11");
    ShWrite([root stringByAppendingPathComponent: @"one.wtpx11"], @"1");
    ShWrite([root stringByAppendingPathComponent: @"two.wtpx11"], @"2");
    ShWrite([root stringByAppendingPathComponent: @"three.wtpx11"], @"3");
    [client.app openFolder: root newBrowser: YES];
    [client waitUntilIdle: 10.0];
    n = [ShViewerFor(client, root, 5.0) objectForKey: WTPWindowNumber];
    PASS(WaitClaimed(client, n, @"one.wtpx11", @"WtpXClock"),
         "the application under test knows that the X11 program opens the documents")

    [client.app selectItems: [NSArray arrayWithObject: @"one.wtpx11"] inWindow: n];
    [client waitUntilIdle: 10.0];
    [client.app performMenuItem: @"File > Open"];
    launched = [NSDate date];
    {
      NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 15.0];

      while (WindowsOfInstance(@"wtpxclock") == 0 && [deadline timeIntervalSinceNow] > 0)
        {
          [NSThread sleepForTimeInterval: 0.2];
        }
    }
    PASS(WindowsOfInstance(@"wtpxclock") == 1, "opening a document starts the X11 program")

    PASS(FocusViewer(root) || ClickFocus(client, n, @"two.wtpx11"),
         "the viewer takes the focus from the X11 program");
    [client.app selectItems: [NSArray arrayWithObject: @"two.wtpx11"] inWindow: n];
    [client waitUntilIdle: 10.0];
    key = WaitKey(client, root, 3.0);
    if (!key && WTPTargetIsOldApp())
      {
        ClickItem(client, n, @"two.wtpx11");
        key = WaitKey(client, root, 3.0);
      }
    [client.app performMenuItem: @"File > Open"];
    PASS(WaitActive(@"wtpxclock", 3.0),
         "S-SHELL-154 opened again while it starts, the X11 program comes forward at once"
         " (the viewer was key: %d)", key)
    PASS(WindowsOfInstance(@"wtpxclock") == 1, "S-SHELL-154 and no second copy starts")

    /* Long after its start it is no longer taken for one that starts. */
    while ([launched timeIntervalSinceNow] > -32.0)
      {
        [NSThread sleepForTimeInterval: 0.5];
      }
    PASS(FocusViewer(root) || ClickFocus(client, n, @"three.wtpx11"),
         "the viewer takes the focus from the X11 program again");
    [client.app selectItems: [NSArray arrayWithObject: @"three.wtpx11"] inWindow: n];
    [client waitUntilIdle: 10.0];
    if (!WaitKey(client, root, 3.0) && WTPTargetIsOldApp())
      {
        ClickItem(client, n, @"three.wtpx11");
        WaitKey(client, root, 3.0);
      }
    [client.app performMenuItem: @"File > Open"];
    PASS(WaitActive(@"wtpxclock", 3.0),
         "S-SHELL-154 opened again after 30 s, the X11 program comes forward at once")
    [NSThread sleepForTimeInterval: 2.0];
    PASS(WindowsOfInstance(@"wtpxclock") == 1, "S-SHELL-154 and still no second copy starts")

    ShSh(@"pkill -u $(id -u) -x xclock", NULL);
    ShCloseViewersUnder(client, root);
    [fm removeItemAtPath: root error: NULL];
    [fm removeItemAtPath: app error: NULL];
  END_SET("an X11 program comes forward")

  [pool release];
  return 0;
}
