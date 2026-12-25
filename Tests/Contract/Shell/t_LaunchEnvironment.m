/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_LaunchEnvironment.m - S-SHELL-102, S-SHELL-103, S-SHELL-104: every
 * program the workspace application starts gets the variables that show
 * its menus in Menu: the GTK, GIO and Qt module settings and the libraries
 * preloaded for egui (PhotoCraft and its siblings), Tk and Java programs
 * and for GTK header bars, each only when it is installed, in front of
 * what the application itself has, and Firefox's menu preference.
 *
 * The expected values are worked out here from the files the system has,
 * so on a system without the modules the test still checks that nothing
 * is preloaded, instead of passing without a look.  Each way of starting
 * a program is checked: Open on a program file, on an AppImage and on an
 * application, a launch and an open another process asks NSWorkspace for
 * (handed to the workspace application), and a click on an application's
 * Dock tile.  The environment is read from /proc, or written by the
 * started script. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"
#import "AppImageFixture.h"

#define MODULES @"/System/Library/Libraries/MenuIntegration"

/* The variables Menu depends on; every one is compared. */
static NSArray *MenuVariables(void)
{
  return [NSArray arrayWithObjects: @"LD_PRELOAD", @"GTK_PATH", @"GTK_MODULES",
                  @"QT_PLUGIN_PATH", @"QT_QPA_PLATFORMTHEME", @"GIO_EXTRA_MODULES",
                  @"MOZ_DEFAULT_PREFS", nil];
}

/* item in front of the colon-separated list, unless the list has it. */
static NSString *InFront(NSString *item, NSString *list)
{
  if ([list length] == 0)
    {
      return item;
    }
  if ([[list componentsSeparatedByCharactersInSet:
                [NSCharacterSet characterSetWithCharactersInString: @": "]] containsObject: item])
    {
      return list;
    }
  return [NSString stringWithFormat: @"%@:%@", item, list];
}

/* What a started program must have, given the environment of the
 * application and the files of this system. */
static NSDictionary *Expected(NSDictionary *app)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSMutableDictionary *env = [NSMutableDictionary dictionary];
  NSArray *preloads = [NSArray arrayWithObjects:
    MODULES @"/lib/libgad-egui.so", MODULES @"/lib/libgad-tk.so",
    MODULES @"/lib/libgad-java.so", @"/System/Library/Libraries/libgershwin-gtk-nocsd.so", nil];
  NSEnumerator *e = [MenuVariables() objectEnumerator];
  NSString *name;
  NSUInteger i;

  while ((name = [e nextObject]) != nil)
    {
      if ([app objectForKey: name] != nil)
        {
          [env setObject: [app objectForKey: name] forKey: name];
        }
    }
  if ([fm fileExistsAtPath: MODULES])
    {
      [env setObject: InFront(MODULES, [env objectForKey: @"GTK_PATH"]) forKey: @"GTK_PATH"];
      [env setObject: InFront(@"gtk-appmenu-do", [env objectForKey: @"GTK_MODULES"])
              forKey: @"GTK_MODULES"];
      [env setObject: InFront(MODULES, [env objectForKey: @"QT_PLUGIN_PATH"])
              forKey: @"QT_PLUGIN_PATH"];
      [env setObject: InFront(@"gad", [env objectForKey: @"QT_QPA_PLATFORMTHEME"])
              forKey: @"QT_QPA_PLATFORMTHEME"];
      [env setObject: InFront(MODULES @"/gio/modules", [env objectForKey: @"GIO_EXTRA_MODULES"])
              forKey: @"GIO_EXTRA_MODULES"];
    }
  for (i = 0; i < [preloads count]; i++)
    {
      NSString *library = [preloads objectAtIndex: i];

      if ([fm fileExistsAtPath: library])
        {
          [env setObject: InFront(library, [env objectForKey: @"LD_PRELOAD"]) forKey: @"LD_PRELOAD"];
        }
    }
  if ([env objectForKey: @"MOZ_DEFAULT_PREFS"] == nil)
    {
      [env setObject: @"pref(\"widget.gtk.global-menu.enabled\", true);"
              forKey: @"MOZ_DEFAULT_PREFS"];
    }
  return env;
}

static NSDictionary *ParseEnvironment(NSString *text, NSString *separator)
{
  NSMutableDictionary *env = [NSMutableDictionary dictionary];
  NSArray *lines = [text componentsSeparatedByString: separator];
  NSUInteger i;

  for (i = 0; i < [lines count]; i++)
    {
      NSString *line = [lines objectAtIndex: i];
      NSRange equals = [line rangeOfString: @"="];

      if (equals.location != NSNotFound && equals.location > 0)
        {
          [env setObject: [line substringFromIndex: NSMaxRange(equals)]
                  forKey: [line substringToIndex: equals.location]];
        }
    }
  return env;
}

/* The environment a process was started with; nil when it cannot be read. */
static NSDictionary *EnvironmentOfProcess(NSString *pid)
{
  NSData *data;
  NSString *text;

  if ([pid intValue] <= 0)
    {
      return nil;
    }
  data = [NSData dataWithContentsOfFile:
                   [NSString stringWithFormat: @"/proc/%@/environ", pid]];
  if (data == nil)
    {
      return nil;
    }
  text = [[[NSString alloc] initWithData: data encoding: NSUTF8StringEncoding] autorelease];
  return ParseEnvironment(text, @"\0");
}

/* The environment a probe script wrote to path, once it is there. */
static NSDictionary *EnvironmentInFile(NSString *path, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];
  NSFileManager *fm = [NSFileManager defaultManager];

  while (![fm fileExistsAtPath: path])
    {
      if ([deadline timeIntervalSinceNow] <= 0)
        {
          return nil;
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  return ParseEnvironment([NSString stringWithContentsOfFile: path], @"\n");
}

/* The newest process called name, once one runs. */
static NSString *WaitProcess(NSString *name, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  while ([deadline timeIntervalSinceNow] > 0)
    {
      NSArray *pids = ShLivePids(name);

      if ([pids count] > 0)
        {
          return [pids lastObject];
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  return nil;
}

/* One check for each variable; what differs is named. */
static void Compare(NSString *how, NSDictionary *expected, NSDictionary *got)
{
  NSEnumerator *e = [MenuVariables() objectEnumerator];
  NSString *name;

  PASS(got != nil, "S-SHELL-104 %s starts the program and its environment is read",
       [how UTF8String])
  if (got == nil)
    {
      return;
    }
  while ((name = [e nextObject]) != nil)
    {
      id want = [expected objectForKey: name];
      id have = [got objectForKey: name];

      PASS((want == nil && have == nil) || [want isEqual: have],
           "S-SHELL-103 %s: %s is %s (got %s)", [how UTF8String], [name UTF8String],
           want != nil ? [want UTF8String] : "unset", have != nil ? [have UTF8String] : "unset")
    }
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-SHELL-103 the menu settings of started programs")
    WTPClient *client = [WTPClient connectWithTimeout: 3.0];
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root = ShFixture(@"launchenv");
    NSString *xclock = [ShSh(@"command -v xclock", NULL)
      stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *out = [root stringByAppendingPathComponent: @"env"];
    NSString *app = [root stringByAppendingPathComponent: @"WtpEnvProbe.app"];
    NSString *doc = [root stringByAppendingPathComponent: @"note.wtpenvdoc"];
    NSDictionary *appEnv, *expected, *tile = nil;
    NSArray *tiles;
    NSString *pid, *running;
    NSNumber *n;
    NSData *image;
    NSUInteger i;

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    if ([xclock length] == 0)
      {
        SKIP("xclock is not installed")
      }
    appEnv = EnvironmentOfProcess(ShAppPid());
    if (appEnv == nil)
      {
        SKIP("the environment of processes cannot be read here (no /proc)")
      }
    [client waitUntilIdle: 20.0];
    expected = Expected(appEnv);
    fprintf(stderr, "Installed modules: %s\nExpected LD_PRELOAD: %s\n",
            [fm fileExistsAtPath: MODULES] ? "yes" : "no",
            [[[expected objectForKey: @"LD_PRELOAD"] description] UTF8String]);

    /* A program, an AppImage carrying it, and an application whose
     * executable writes its environment down and ends. */
    ShSh([NSString stringWithFormat: @"cp '%@' '%@/wtpenvbin' && chmod 755 '%@/wtpenvbin'",
                                     xclock, root, root], NULL);
    image = AIFAppImageOfProgram(xclock, AIFSquashFS([NSDictionary dictionary], YES));
    [image writeToFile: [root stringByAppendingPathComponent: @"wtpenvai.AppImage"] atomically: NO];
    ShSh([NSString stringWithFormat: @"chmod 755 '%@/wtpenvai.AppImage'", root], NULL);
    ShSh([NSString stringWithFormat: @"mkdir -p '%@/Resources'", app], NULL);
    ShWrite([app stringByAppendingPathComponent: @"Resources/Info-gnustep.plist"],
            @"{ NSExecutable = WtpEnvProbe; ApplicationName = WtpEnvProbe;"
            @" NSTypes = ({ NSUnixExtensions = (wtpenvdoc); NSRole = Editor; }); }\n");
    ShWrite([app stringByAppendingPathComponent: @"WtpEnvProbe"], [NSString stringWithFormat:
      @"#!/bin/sh\nenv > '%@.new' && mv '%@.new' '%@'\n", out, out, out]);
    ShSh([NSString stringWithFormat: @"chmod 755 '%@/WtpEnvProbe'", app], NULL);
    ShWrite(doc, @"probe\n");

    [client.app openFolder: root newBrowser: YES];
    [client waitUntilIdle: 10.0];
    n = [ShViewerFor(client, root, 5.0) objectForKey: WTPWindowNumber];

    [client.app selectItems: [NSArray arrayWithObject: @"wtpenvbin"] inWindow: n];
    [client waitUntilIdle: 10.0];
    [client.app performMenuItem: @"File > Open"];
    pid = WaitProcess(@"wtpenvbin", 15.0);
    Compare(@"Open on a program", expected, EnvironmentOfProcess(pid));
    ShStopProgram(@"wtpenvbin", 10.0);

    [client.app selectItems: [NSArray arrayWithObject: @"wtpenvai.AppImage"] inWindow: n];
    [client waitUntilIdle: 10.0];
    [client.app performMenuItem: @"File > Open"];
    /* The process name is the file name cut to 15 characters. */
    pid = WaitProcess(@"wtpenvai.AppIma", 15.0);
    Compare(@"Open on an AppImage", expected, EnvironmentOfProcess(pid));
    ShStopProgram(@"wtpenvai.AppIma", 10.0);

    [fm removeItemAtPath: out error: NULL];
    [client.app selectItems: [NSArray arrayWithObject: @"WtpEnvProbe.app"] inWindow: n];
    [client waitUntilIdle: 10.0];
    [client.app performMenuItem: @"File > Open"];
    Compare(@"Open on an application", expected, EnvironmentInFile(out, 15.0));

    [fm removeItemAtPath: out error: NULL];
    [[NSWorkspace sharedWorkspace] launchApplication: app];
    Compare(@"a launch another process asks for", expected, EnvironmentInFile(out, 15.0));

    [fm removeItemAtPath: out error: NULL];
    [[NSWorkspace sharedWorkspace] openFile: doc withApplication: app];
    Compare(@"an open with an application another process asks for", expected,
            EnvironmentInFile(out, 15.0));

    /* A Dock tile of an application that does not run yet. */
    tiles = ShTiles(client);
    for (i = 0; i < [tiles count] && tile == nil; i++)
      {
        NSDictionary *t = [tiles objectAtIndex: i];
        NSString *path = [t objectForKey: WTPTilePath];
        NSString *exe = [[path lastPathComponent] stringByDeletingPathExtension];

        if ([[path pathExtension] isEqual: @"app"] && ![[t objectForKey: WTPTileRunning] boolValue]
            && [ShLivePids(exe) count] == 0
            && [[NSWorkspace sharedWorkspace] locateApplicationBinary: path] != nil
            && ![exe isEqual: @"Workspace"] && ![exe isEqual: @"WorkspaceNext"])
          {
            tile = t;
          }
      }
    if (tile == nil)
      {
        fprintf(stderr, "No Dock tile of an application that is not running; "
                "the Dock is left out\n");
      }
    else
      {
        NSRect frame = NSRectFromString([tile objectForKey: WTPTileFrame]);
        NSString *exe = [[[NSWorkspace sharedWorkspace]
          locateApplicationBinary: [tile objectForKey: WTPTilePath]] lastPathComponent];

        running = [[[tile objectForKey: WTPTilePath] lastPathComponent]
                    stringByDeletingPathExtension];
        if ([exe length] > 15)
          {
            exe = [exe substringToIndex: 15];
          }
        ShX([NSString stringWithFormat: @"mousemove %d %d click 1 sleep 0.2 mousemove 400 300",
                                        (int)NSMidX(frame), 600 - (int)NSMidY(frame)]);
        pid = WaitProcess(exe, 20.0);
        Compare([NSString stringWithFormat: @"a click on the Dock tile of %@", running],
                expected, EnvironmentOfProcess(pid));
        ShStopProgram(exe, 10.0);
      }

    [client.app closeWindow: n];
    [fm removeItemAtPath: root error: NULL];
  END_SET("S-SHELL-103 the menu settings of started programs")

  [pool release];
  return 0;
}
