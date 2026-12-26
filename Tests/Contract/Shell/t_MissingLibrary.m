/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_MissingLibrary.m - S-SHELL-126 to S-SHELL-128: an application that
 * cannot start because a library it needs is missing gets no crash alert
 * but an alert that offers to install the package with PackageManager,
 * and Install hands PackageManager's installer (OnDemand) a request that
 * lists the package.  A stand-in OnDemand in ~/Applications records what
 * it is given, so nothing is installed.  S-SHELL-129: a helper program
 * that is not installed (squashfuse for a squashfs image) gets the same
 * offer. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"

/* What the stand-in installer was started with, nil until it ran. */
static NSString *WaitHandOff(NSString *log, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      NSString *text = [NSString stringWithContentsOfFile: log];

      if ([text length] > 0)
        {
          return [text stringByTrimmingCharactersInSet:
                         [NSCharacterSet whitespaceAndNewlineCharacterSet]];
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return nil;
}

/* Presses the button called title in whichever window has one, polling;
 * YES when one was pressed.  The theme's alert panel has no title of its
 * own to look for. */
static BOOL PressWhereOffered(WTPClient *client, NSString *title, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      NSArray *all = ShWindows(client);
      NSUInteger i;

      for (i = 0; i < [all count]; i++)
        {
          NSNumber *w = [[all objectAtIndex: i] objectForKey: WTPWindowNumber];

          if ([WTPClient succeeded: [client.app pressButton: title inWindow: w]])
            {
              return YES;
            }
        }
      [NSThread sleepForTimeInterval: 0.3];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return NO;
}

/* Whether a window of the application has this title. */
static BOOL Titled(WTPClient *client, NSString *title)
{
  NSArray *all = ShWindows(client);
  NSUInteger i;

  for (i = 0; i < [all count]; i++)
    {
      if ([[[all objectAtIndex: i] objectForKey: WTPWindowTitle] isEqual: title])
        {
          return YES;
        }
    }
  return NO;
}

/* The text of the last alert the theme logged, all its lines, "" when
 * none. */
static NSString *LastAlertText(void)
{
  return ShSh(@"awk '/EauAlertPanel runModal/ { b = \"\" } { b = b $0 \"\\n\" } END { printf \"%s\", b }'"
              @" \"$CONTRACT_KEEP\"/Contract-Shell-app.log", NULL);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("an application that misses a library")
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *apps = [ShHome() stringByAppendingPathComponent: @"Applications"];
    NSString *installer = [apps stringByAppendingPathComponent: @"OnDemand.app"];
    NSString *log = [ShHome() stringByAppendingPathComponent: @"wtp-ondemand.log"];
    NSString *root, *app, *handed, *request;
    NSArray *packages;
    NSNumber *n;
    BOOL offered;
    int status = -1;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = ShFixture(@"missinglib");
    app = [root stringByAppendingPathComponent: @"WtpNeedy.app"];
    ShWrite([root stringByAppendingPathComponent: @"gone.c"], @"int wtp_gone(void) { return 0; }\n");
    ShWrite([root stringByAppendingPathComponent: @"needy.c"],
            @"int wtp_gone(void);\nint main(void) { return wtp_gone(); }\n");
    ShWrite([app stringByAppendingPathComponent: @"Resources/Info-gnustep.plist"],
            @"{NSExecutable = WtpNeedy;}");
    ShWrite([app stringByAppendingPathComponent: @"Resources/Dependencies.plist"],
            @"{packages = (wtp-fake-package);}");
    /* A real program whose library is gone: the loader, not a script,
     * writes the message. */
    ShSh([NSString stringWithFormat:
                     @"cd '%@' && cc -shared -fPIC -o libwtpgone.so.1 -Wl,-soname,libwtpgone.so.1"
                     @" gone.c && cc -o WtpNeedy.app/WtpNeedy needy.c -L. -l:libwtpgone.so.1"
                     @" && rm libwtpgone.so.1", root], &status);
    PASS(status == 0 && [fm isExecutableFileAtPath: [app stringByAppendingPathComponent: @"WtpNeedy"]],
         "the program that misses a library builds")

    [fm removeItemAtPath: log error: NULL];
    [fm removeItemAtPath: installer error: NULL];
    ShWrite([installer stringByAppendingPathComponent: @"Resources/Info-gnustep.plist"],
            @"{NSExecutable = OnDemand;}");
    ShWrite([installer stringByAppendingPathComponent: @"OnDemand"],
            [NSString stringWithFormat: @"#!/bin/sh\necho \"$@\" > '%@'\n", log]);
    ShSh([NSString stringWithFormat: @"chmod +x '%@/OnDemand'", installer], NULL);
    /* Every running NSWorkspace reads the list again, the application
     * under test included. */
    ShSh(@"make_services >/dev/null 2>&1", NULL);
    [[NSWorkspace sharedWorkspace] findApplications];

    [client.app openFolder: root newBrowser: YES];
    [client waitUntilIdle: 10.0];
    n = [ShViewerFor(client, root, 5.0) objectForKey: WTPWindowNumber];
    [client.app selectItems: [NSArray arrayWithObject: @"WtpNeedy.app"] inWindow: n];
    [client waitUntilIdle: 10.0];
    ShSetReplyTimeout(client, 8.0);
    NS_DURING
      [client.app performMenuItem: @"File > Open"];
    NS_HANDLER
    NS_ENDHANDLER
    ShSetReplyTimeout(client, 60.0);
    offered = PressWhereOffered(client, @"Install", 15.0);
    WTP_PASS_FIXED([LastAlertText() rangeOfString: @"Application Error"].location == NSNotFound
                   && !Titled(client, @"Application Error"),
                   "S-SHELL-126", "a missing library raises no crash alert");
    WTP_PASS_FIXED(offered, "S-SHELL-126", "the alert offers to install what is missing");
    WTP_PASS_FIXED([LastAlertText() rangeOfString: @"software it needs is missing"].location
                   != NSNotFound, "S-SHELL-126", "and says that software is missing");
    handed = WaitHandOff(log, 10.0);
    request = [[handed componentsSeparatedByString: @" "] lastObject];
    packages = [[NSDictionary dictionaryWithContentsOfFile: request] objectForKey: @"packages"];
    WTP_PASS_FIXED([packages containsObject: @"wtp-fake-package"], "S-SHELL-128",
                   "Install hands PackageManager a request for the package (%s)",
                   [handed UTF8String]);
    WTP_PASS_FIXED([[request lastPathComponent] isEqual: @"WtpNeedy.plist"], "S-SHELL-128",
                   "named after the application");
    if (!offered)
      {
        /* The old app's crash alert, which has no title, is still open. */
        ShX(@"key Return");
      }
    [NSThread sleepForTimeInterval: 1.0];
    [client waitUntilIdle: 10.0];
    ShCloseViewersUnder(client, root);
    [fm removeItemAtPath: root error: NULL];
    [fm removeItemAtPath: installer error: NULL];
    [fm removeItemAtPath: log error: NULL];
    ShSh(@"make_services >/dev/null 2>&1", NULL);
  END_SET("an application that misses a library")

  START_SET("a helper program that is missing")
    NSString *root, *image, *said = @"";
    NSNumber *n;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    if ([ShSh(@"command -v squashfuse", NULL) length] > 0)
      {
        SKIP("squashfuse is installed, so nothing is missing")
      }
    [client waitUntilIdle: 20.0];
    root = ShFixture(@"missingtool");
    image = [root stringByAppendingPathComponent: @"wtp.squashfs"];
    ShWrite(image, @"not really a file system");
    [client.app openFolder: root newBrowser: YES];
    [client waitUntilIdle: 10.0];
    n = [ShViewerFor(client, root, 5.0) objectForKey: WTPWindowNumber];
    [client.app selectItems: [NSArray arrayWithObject: @"wtp.squashfs"] inWindow: n];
    [client waitUntilIdle: 10.0];
    ShSetReplyTimeout(client, 8.0);
    NS_DURING
      [client.app performMenuItem: @"File > Open"];
    NS_HANDLER
    NS_ENDHANDLER
    ShSetReplyTimeout(client, 60.0);
    /* The alert is waited for in the log, without asking the
     * application: the old app's alert runs modally, and while it is up
     * the application may not answer. */
    {
      NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 30.0];

      do
        {
          [NSThread sleepForTimeInterval: 0.5];
          said = LastAlertText();
        }
      while ([said rangeOfString: @"squashfuse"].location == NSNotFound
             && [deadline timeIntervalSinceNow] > 0);
    }
    PASS([said rangeOfString: @"squashfuse"].location != NSNotFound,
         "S-SHELL-129 opening the image raises an alert that names squashfuse")
    /* Without a package search on this system the offer only tells; with
     * one it offers Install.  Either way the package question was
     * asked. */
    WTP_PASS_FIXED([said rangeOfString: @"PackageManager can install"].location != NSNotFound
                   || [said rangeOfString: @"No package that provides it"].location
                   != NSNotFound,
                   "S-SHELL-129", "it answers where its package is (%s)", [said UTF8String]);
    if ([said rangeOfString: @"PackageManager can install"].location != NSNotFound)
      {
        PressWhereOffered(client, @"Cancel", 10.0);
      }
    else if ([said rangeOfString: @"No package that provides it"].location != NSNotFound)
      {
        PressWhereOffered(client, @"OK", 10.0);
      }
    else
      {
        /* The alert takes the keyboard a moment after it is logged. */
        [NSThread sleepForTimeInterval: 3.0];
        ShX(@"key Return");
      }
    [NSThread sleepForTimeInterval: 1.0];
    [client waitUntilIdle: 10.0];
    ShCloseViewersUnder(client, root);
    [[NSFileManager defaultManager] removeItemAtPath: root error: NULL];
  END_SET("a helper program that is missing")

  [pool release];
  return 0;
}
