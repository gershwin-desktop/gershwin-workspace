/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_GermanAlerts.m - with NSLanguages (German) the questions, windows and
 * the names an operation gives read German (S-SHELL-403, S-SHELL-404):
 * the question of Delete Immediately and its buttons, the name of a new
 * folder, the Connect to Server window and the alerts of Workspace Help
 * and of a crashed application (Programmfehler).  Where the old
 * application words them otherwise, the check is dashed. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPClient.h"
#import "WTPExpect.h"

/* German text, written with escapes so that the source stays ASCII. */
#define DE(utf8) [NSString stringWithUTF8String: utf8]

static WTPClient *C;

/* A command that raises a modal question answers late: the timeout
 * absorbs it. */
static void Menu(NSString *path)
{
  [[(NSDistantObject *)C.app connectionForProxy] setReplyTimeout: 4.0];
  NS_DURING
    [C.app performMenuItem: path];
  NS_HANDLER
  NS_ENDHANDLER
  [[(NSDistantObject *)C.app connectionForProxy] setReplyTimeout: 60.0];
}

static NSNumber *Modal(NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      NSArray *all = WTPPlain([C.app windows]);
      NSUInteger i;

      for (i = 0; i < [all count]; i++)
        {
          NSDictionary *d = [all objectAtIndex: i];

          if ([[d objectForKey: WTPWindowModal] boolValue])
            {
              return [d objectForKey: WTPWindowNumber];
            }
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return nil;
}

/* Every text of the window's controls, joined by newlines; empty where
 * the application cannot list them (the old one has no -controlsInWindow:). */
static NSString *Texts(NSNumber *window)
{
  NSArray *controls = nil;
  NSMutableArray *texts = [NSMutableArray array];
  NSUInteger i;

  NS_DURING
    controls = WTPPlain([C.app controlsInWindow: window]);
  NS_HANDLER
    controls = nil;
  NS_ENDHANDLER
  for (i = 0; i < [controls count]; i++)
    {
      NSString *title = [[controls objectAtIndex: i] objectForKey: WTPControlTitle];

      if ([title length] > 0)
        {
          [texts addObject: title];
        }
    }
  return [texts componentsJoinedByString: @"\n"];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];

  START_SET("German: the questions of operations")
    NSString *root;
    NSNumber *win;
    NSNumber *modal;
    NSString *texts;

    C = [WTPClient connectWithTimeout: 3.0];
    if (C == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [C waitUntilIdle: 20.0];

    root = [[NSTemporaryDirectory() stringByAppendingPathComponent: @"wtp-german-alerts"]
             stringByResolvingSymlinksInPath];
    [fm removeItemAtPath: root error: NULL];
    [fm createDirectoryAtPath: root withIntermediateDirectories: YES attributes: nil error: NULL];
    [fm createFileAtPath: [root stringByAppendingPathComponent: @"a.txt"]
                contents: [@"a" dataUsingEncoding: NSUTF8StringEncoding]
              attributes: nil];
    [C.app openFolder: root newBrowser: YES];
    [C waitUntilIdle: 20.0];
    win = [[C windowForPath: root] objectForKey: WTPWindowNumber];
    PASS(win != nil, "a viewer window opens")
    [C.app setViewType: WTPViewTypeIcon ofWindow: win];
    [C.app selectItems: [NSArray arrayWithObject: @"a.txt"] inWindow: win];
    [C waitUntilIdle: 20.0];

    Menu(@"File > Delete Immediately...");
    modal = Modal(5.0);
    PASS(modal != nil, "S-SHELL-403 Delete Immediately asks first")
    texts = modal != nil ? Texts(modal) : @"";
    WTP_PASS_FIXED([texts rangeOfString: DE("M\xc3\xb6" "chten Sie")].location != NSNotFound
                   && [texts rangeOfString: DE("wirklich l\xc3\xb6" "schen?")].location
                        != NSNotFound,
                   "S-SHELL-403",
                   "the question reads German (%s)", [texts UTF8String]);
    WTP_PASS_FIXED([texts rangeOfString: DE("L\xc3\xb6" "schen")].location != NSNotFound
                   && [texts rangeOfString: @"Abbrechen"].location != NSNotFound,
                   "S-SHELL-403",
                   "its buttons are Loeschen and Abbrechen (%s)", [texts UTF8String]);
    if (modal != nil)
      {
        BOOL pressed = [WTPClient succeeded: [C.app pressButton: @"Abbrechen" inWindow: modal]];

        PASS(pressed, "S-SHELL-403 Abbrechen is pressed by its German title")
        if (!pressed)
          {
            [C.app pressButton: @"Cancel" inWindow: modal];
          }
        [C waitUntilIdle: 20.0];
      }
    PASS([fm fileExistsAtPath: [root stringByAppendingPathComponent: @"a.txt"]],
         "S-SHELL-403 Abbrechen keeps the item")

    Menu(@"File > New Folder");
    [C waitUntilIdle: 20.0];
    [NSThread sleepForTimeInterval: 1.0];
    /* The old application names it in English in any language. */
    WTP_PASS_FIXED([fm fileExistsAtPath: [root stringByAppendingPathComponent: @"Neuer Ordner"]],
                   "S-SHELL-403",
                   "a new folder is named Neuer Ordner (%s)",
                   WTPStr([fm contentsOfDirectoryAtPath: root error: NULL]));

    [C.app selectItems: [NSArray arrayWithObject: @"a.txt"] inWindow: win];
    [C waitUntilIdle: 20.0];
    Menu(@"File > Get Info");
    [C waitUntilIdle: 20.0];
    [NSThread sleepForTimeInterval: 1.0];
    {
      NSArray *all = WTPPlain([C.app windows]);
      NSNumber *info = nil;
      NSUInteger i;

      for (i = 0; i < [all count]; i++)
        {
          NSString *title = [[all objectAtIndex: i] objectForKey: WTPWindowTitle];

          if ([title rangeOfString: @"a.txt"].location != NSNotFound)
            {
              info = [[all objectAtIndex: i] objectForKey: WTPWindowNumber];
              WTP_PASS_FIXED([title isEqualToString: @"Informationen zu a.txt"], "S-SHELL-406",
                             "the Info window is titled Informationen zu a.txt (%s)",
                             [title UTF8String]);
            }
        }
      PASS(info != nil, "S-SHELL-406 Get Info opens a window about a.txt (%s)",
           WTPStr([all valueForKey: WTPWindowTitle]))
      if (info != nil)
        {
          [C.app closeWindow: info];
          [C waitUntilIdle: 20.0];
        }
    }

    [C.app closeWindow: win];
    [C waitUntilIdle: 20.0];
    [fm removeItemAtPath: root error: NULL];
  END_SET("German: the questions of operations")

  START_SET("German: Connect to Server")
    NSArray *all;
    NSNumber *panel = nil;
    NSUInteger i;

    C = [WTPClient connectWithTimeout: 3.0];
    if (C == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    Menu(@"Go > Connect to Server...");
    [C waitUntilIdle: 20.0];
    [NSThread sleepForTimeInterval: 1.0];
    all = WTPPlain([C.app windows]);
    for (i = 0; i < [all count]; i++)
      {
        if ([[[all objectAtIndex: i] objectForKey: WTPWindowTitle]
              isEqual: @"Mit Server verbinden"])
          {
            panel = [[all objectAtIndex: i] objectForKey: WTPWindowNumber];
          }
      }
    WTP_PASS_FIXED(panel != nil, "S-SHELL-404",
                   "the Connect to Server window is titled Mit Server verbinden (%s)",
                   WTPStr([all valueForKey: WTPWindowTitle]));
    if (panel != nil)
      {
        WTP_PASS_FIXED([Texts(panel) rangeOfString: @"Verbinden"].location != NSNotFound,
                       "S-SHELL-404",
                       "its button reads Verbinden (%s)", [Texts(panel) UTF8String]);
        [C.app closeWindow: panel];
        [C waitUntilIdle: 20.0];
      }
  END_SET("German: Connect to Server")

  START_SET("German: Preferences")
    NSArray *all;
    NSNumber *prefs = nil;
    NSUInteger i;

    C = [WTPClient connectWithTimeout: 3.0];
    if (C == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    Menu(@"Workspace > Preferences...");
    [C waitUntilIdle: 20.0];
    [NSThread sleepForTimeInterval: 1.0];
    all = WTPPlain([C.app windows]);
    for (i = 0; i < [all count]; i++)
      {
        if ([[[all objectAtIndex: i] objectForKey: WTPWindowTitle]
              isEqual: @"Workspace-Einstellungen"])
          {
            prefs = [[all objectAtIndex: i] objectForKey: WTPWindowNumber];
          }
      }
    WTP_PASS_FIXED(prefs != nil, "S-SHELL-407",
                   "the Preferences window is titled Workspace-Einstellungen (%s)",
                   WTPStr([all valueForKey: WTPWindowTitle]));
    if (prefs != nil)
      {
        [C.app closeWindow: prefs];
        [C waitUntilIdle: 20.0];
      }
  END_SET("German: Preferences")

  START_SET("German: the alerts are the toolkit's alert")
    NSString *root, *app, *texts;
    NSNumber *win, *modal;

    C = [WTPClient connectWithTimeout: 3.0];
    if (C == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    /* Help > Workspace Help: the alert reads German and OK closes it. */
    Menu(@"Help > Workspace Help");
    modal = Modal(5.0);
    PASS(modal != nil, "S-DESK-048 Workspace Help is a modal alert")
    texts = modal != nil ? Texts(modal) : @"";
    WTP_PASS_FIXED([texts rangeOfString: @"Workspace-Hilfe"].location != NSNotFound,
                   "S-SHELL-403", "headed Workspace-Hilfe (%s)", [texts UTF8String]);
    PASS(modal != nil && [WTPClient succeeded: [C.app pressButton: @"OK" inWindow: modal]],
         "S-DESK-048 its OK button is pressed")
    [C waitUntilIdle: 20.0];

    /* S-SHELL-123: an application that crashes at once is told of in the
     * toolkit's alert, headed Programmfehler. */
    root = [[NSTemporaryDirectory() stringByAppendingPathComponent: @"wtp-german-crash"]
             stringByResolvingSymlinksInPath];
    app = [root stringByAppendingPathComponent: @"WtpCrash.app"];
    [fm removeItemAtPath: root error: NULL];
    [fm createDirectoryAtPath: [app stringByAppendingPathComponent: @"Resources"]
  withIntermediateDirectories: YES attributes: nil error: NULL];
    [@"{NSExecutable = WtpCrash;}" writeToFile: [app stringByAppendingPathComponent:
                                                   @"Resources/Info-gnustep.plist"]
                                    atomically: NO encoding: NSUTF8StringEncoding error: NULL];
    [@"#!/bin/sh\necho oops >&2\nkill -SEGV $$\n"
      writeToFile: [app stringByAppendingPathComponent: @"WtpCrash"]
       atomically: NO encoding: NSUTF8StringEncoding error: NULL];
    [fm setAttributes: [NSDictionary dictionaryWithObject: [NSNumber numberWithShort: 0755]
                                                   forKey: NSFilePosixPermissions]
         ofItemAtPath: [app stringByAppendingPathComponent: @"WtpCrash"] error: NULL];
    [C.app openFolder: root newBrowser: YES];
    [C waitUntilIdle: 20.0];
    win = [[C windowForPath: root] objectForKey: WTPWindowNumber];
    [C.app selectItems: [NSArray arrayWithObject: @"WtpCrash.app"] inWindow: win];
    [C waitUntilIdle: 20.0];
    Menu(@"File > Open");
    modal = Modal(10.0);
    PASS(modal != nil, "S-SHELL-123 the crash raises a modal alert")
    texts = modal != nil ? Texts(modal) : @"";
    WTP_PASS_FIXED([texts rangeOfString: @"Programmfehler"].location != NSNotFound
                   && [texts rangeOfString: @"durch Signal 11 beendet"].location != NSNotFound,
                   "S-SHELL-403",
                   "headed Programmfehler, saying how it ended (%s)", [texts UTF8String]);
    PASS(modal != nil && [WTPClient succeeded: [C.app pressButton: @"OK" inWindow: modal]],
         "S-SHELL-124 its OK button closes it")
    [C waitUntilIdle: 20.0];
    {
      NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 5.0];

      while (Modal(0.2) != nil && [deadline timeIntervalSinceNow] > 0)
        {
          [NSThread sleepForTimeInterval: 0.2];
        }
      PASS(Modal(0.2) == nil, "S-SHELL-124 and nothing stays modal")
    }
    if (win != nil)
      {
        [C.app closeWindow: win];
        [C waitUntilIdle: 20.0];
      }
    [fm removeItemAtPath: root error: NULL];
  END_SET("German: the alerts are the toolkit's alert")

  [pool release];
  return 0;
}
