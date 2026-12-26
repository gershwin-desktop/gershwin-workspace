/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_AppData.m - Q-B-0002, Q-B-0004, Q-B-0236: moving an application bundle
 * to the Trash offers its user data once; only data in standard user
 * locations is offered; a failing item blocks nothing; a name clash in the
 * Trash gets a numbered copy.  The offer is a modal panel, so the test
 * drives it with key events and checks the Trash afterwards. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"

static NSArray *TrashNames(void)
{
  NSArray *n = [[NSFileManager defaultManager]
      contentsOfDirectoryAtPath: [ShHome() stringByAppendingPathComponent: @".Trash"] error: NULL];

  return n != nil ? n : [NSArray array];
}

static NSUInteger CountContaining(NSArray *names, NSString *part)
{
  NSUInteger i, n = 0;

  for (i = 0; i < [names count]; i++)
    {
      if ([[names objectAtIndex: i] rangeOfString: part].location != NSNotFound)
        {
          n++;
        }
    }
  return n;
}

/* The application's own nameless windows, the offer among them, that are mapped now but were
 * not in before.  The windows the window manager maps for it (a frame for the viewer, a layer
 * under a dialog) have no class and are left out. */
static NSUInteger NewNameless(NSSet *before)
{
  NSEnumerator *e = [ShXWindowIds() objectEnumerator];
  NSString *wid;
  NSUInteger n = 0;

  while ((wid = [e nextObject]) != nil)
    {
      if (![before containsObject: wid]
          && [ShSh([NSString stringWithFormat: @"xprop -id %@ WM_CLASS", wid], NULL)
                rangeOfString: @"\""].location != NSNotFound
          && [[ShX([NSString stringWithFormat: @"getwindowname %@", wid])
                 stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]]
                length] == 0)
        {
          n++;
        }
    }
  return n;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("application data trashing")
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *home = ShHome();
    NSString *apps = [home stringByAppendingPathComponent: @"Applications"];
    NSString *app = [apps stringByAppendingPathComponent: @"WtpDataFix.app"];
    NSString *ident = @"com.example.wtpdatafix";
    NSString *caches = [[home stringByAppendingPathComponent: @"Library/Caches"]
        stringByAppendingPathComponent: ident];
    NSString *logs = [[home stringByAppendingPathComponent: @"Library/Logs"]
        stringByAppendingPathComponent: ident];
    NSString *logsDir = [home stringByAppendingPathComponent: @"Library/Logs"];
    NSString *scratch;
    NSString *decoyDocs = [[home stringByAppendingPathComponent: @"Documents"]
        stringByAppendingPathComponent: ident];
    NSString *decoyScratch;
    NSDictionary *w;
    NSUInteger base;
    NSSet *baseIds;
    NSArray *trash;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    scratch = ShFixture(@"appdata");
    decoyScratch = [scratch stringByAppendingPathComponent: ident];

    [fm removeItemAtPath: app error: NULL];
    ShWrite([app stringByAppendingPathComponent: @"WtpDataFix"], @"#!/bin/sh\n");
    ShWrite([app stringByAppendingPathComponent: @"Resources/Info-gnustep.plist"],
            @"{ CFBundleIdentifier = \"com.example.wtpdatafix\"; ApplicationName = WtpDataFix;"
            @" NSExecutable = WtpDataFix; NSPrincipalClass = NSApplication; }");
    ShWrite([caches stringByAppendingPathComponent: @"c"], @"c");
    ShWrite([logs stringByAppendingPathComponent: @"l"], @"l");
    ShWrite([decoyDocs stringByAppendingPathComponent: @"d"], @"d");
    ShWrite([decoyScratch stringByAppendingPathComponent: @"d"], @"d");
    /* A clash already in the Trash, and a Logs folder that cannot be changed. */
    ShWrite([[[home stringByAppendingPathComponent: @".Trash"] stringByAppendingPathComponent: ident]
                stringByAppendingPathComponent: @"old"], @"old");
    chmod([logsDir fileSystemRepresentation], 0555);

    [client.app openFolder: apps newBrowser: YES];
    [client waitUntilIdle: 10.0];
    w = ShViewerFor(client, apps, 5.0);
    PASS(w != nil, "the Applications folder opens")
    [client.app selectItems: [NSArray arrayWithObject: @"WtpDataFix.app"]
                   inWindow: [w objectForKey: WTPWindowNumber]];
    [client waitUntilIdle: 10.0];

    base = ShXWindowCount();
    baseIds = ShXWindowIds();
    ShX(@"key alt+BackSpace");
    PASS(ShWaitXCountChange(base, 5.0) && NewNameless(baseIds) == 1,
         "Q-B-0236 trashing a bundle offers to trash its data")
    /* The panel needs a moment to take the key focus; press until it closes. */
    {
      int tries;

      for (tries = 0; tries < 6 && NewNameless(baseIds) > 0; tries++)
        {
          [NSThread sleepForTimeInterval: 0.6];
          ShX(@"key Return");
          [NSThread sleepForTimeInterval: 0.6];
        }
    }
    [NSThread sleepForTimeInterval: 1.0];
    PASS(NewNameless(baseIds) == 0, "Q-B-0236 the offer is made once and no second panel follows")
    [client waitUntilIdle: 20.0];

    trash = TrashNames();
    PASS(![fm fileExistsAtPath: app] && [trash containsObject: @"WtpDataFix.app"],
         "Q-B-0004 the bundle is in the Trash although one data item cannot be moved")
    PASS(![fm fileExistsAtPath: caches],
         "Q-B-0004 an item that can be moved is trashed in spite of the failing one")
    PASS(CountContaining(trash, @"wtpdatafix") >= 2,
         "Q-B-0004 a name clash in the Trash gets a numbered copy, nothing is overwritten")
    PASS([fm fileExistsAtPath: [logs stringByAppendingPathComponent: @"l"]],
         "Q-B-0004 the item that cannot be moved is left where it was")
    PASS([fm fileExistsAtPath: [decoyDocs stringByAppendingPathComponent: @"d"]]
             && [fm fileExistsAtPath: [decoyScratch stringByAppendingPathComponent: @"d"]],
         "Q-B-0002 data outside the standard user locations is never touched")

    chmod([logsDir fileSystemRepresentation], 0755);
    ShCloseViewersUnder(client, [apps stringByResolvingSymlinksInPath]);
    [fm removeItemAtPath: logs error: NULL];
    [fm removeItemAtPath: decoyDocs error: NULL];
    [fm removeItemAtPath: scratch error: NULL];
    ShSh([NSString stringWithFormat: @"rm -rf %@/.Trash/WtpDataFix.app %@/.Trash/*wtpdatafix*", home, home], NULL);
  END_SET("application data trashing")

  [pool release];
  return 0;
}
