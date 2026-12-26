/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_PrintPanel.m - File > Print (S-OPS-908) shows the toolkit's standard
 * Print panel for the selected file; Cancel closes it, and Print hands the
 * job to the printing system.  Where no printer is set up the toolkit
 * prints to its stand-in printer; where that cannot take the job (the CI
 * systems), the toolkit tells so with one alert of its own and the
 * application adds none, as in the old application.  The panel is modal
 * and the old application does not answer the protocol while it is up, so
 * it is watched from the X side. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "ShellHelpers.h"

/* The X window of the Print panel on screen, nil while there is none: the
 * toolkit keeps the panel's window, unmapped, once it has closed. */
static NSString *printPanel(void)
{
  NSString *ids = ShSh([NSString stringWithFormat:
                                   @"DISPLAY=%@; export DISPLAY; "
                                   @"for w in $(xwininfo -root -tree | "
                                   @"sed -n 's/^ *\\(0x[0-9a-f]*\\) \"Print\": (.*/\\1/p'); do "
                                   @"xwininfo -id $w | grep -q IsViewable && echo $w; done | head -n 1",
                                 ShDisplay()], NULL);

  ids = [ids stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
  return [ids length] > 0 ? ids : nil;
}

static NSString *waitForPanel(BOOL present, NSTimeInterval timeout)
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow: timeout];
  NSString *panel = printPanel();

  while ((panel != nil) != present && [end timeIntervalSinceNow] > 0)
    {
      [NSThread sleepForTimeInterval: 0.2];
      panel = printPanel();
    }
  return panel;
}

/* How many alerts the application has run so far. */
static int alertCount(void)
{
  return [ShSh(@"grep -ac 'EauAlertPanel runModal' \"$CONTRACT_KEEP\"/Contract-Shell-app.log", NULL)
           intValue];
}

/* Chooses File > Print without waiting for the modal panel to end. */
static NSString *choosePrint(WTPClient *client)
{
  ShSetReplyTimeout(client, 4.0);
  NS_DURING
    [client.app performMenuItem: @"File > Print"];
  NS_HANDLER
  NS_ENDHANDLER
  return waitForPanel(YES, 10.0);
}

/* Types key into the panel until it goes, giving it the keyboard first. */
static BOOL dismiss(NSString *panel, NSString *key)
{
  int tries;

  for (tries = 0; tries < 5 && printPanel() != nil; tries++)
    {
      ShX([NSString stringWithFormat: @"windowfocus %@", panel]);
      [NSThread sleepForTimeInterval: 0.3];
      ShX([NSString stringWithFormat: @"key %@", key]);
      waitForPanel(NO, 3.0);
    }
  return printPanel() == nil;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Shell: File > Print")
    NSString *root, *panel;
    int alertsBefore, tries;
    NSDictionary *viewer;
    BOOL answers = NO;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    root = [NSTemporaryDirectory() stringByAppendingPathComponent:
                                     [NSString stringWithFormat: @"wtp-print-%d", (int)getpid()]];
    [[NSFileManager defaultManager] createDirectoryAtPath: root withIntermediateDirectories: YES
                                               attributes: nil error: NULL];
    ShWrite([root stringByAppendingPathComponent: @"a.txt"], @"a line to print\n");
    [client.app openFolder: root newBrowser: NO];
    viewer = ShViewerFor(client, root, 10.0);
    PASS(viewer != nil, "the folder opens")
    [client.app selectItems: [NSArray arrayWithObject: @"a.txt"]
                   inWindow: [viewer objectForKey: WTPWindowNumber]];
    [client waitUntilIdle: 10.0];
    alertsBefore = alertCount();

    panel = choosePrint(client);
    PASS(panel != nil, "S-OPS-908 File > Print shows the standard Print panel")
    PASS(panel == nil || dismiss(panel, @"Escape"), "S-OPS-908 Cancel closes it")

    panel = choosePrint(client);
    PASS(panel != nil, "S-OPS-908 the panel comes again")
    PASS(panel == nil || dismiss(panel, @"Return"), "S-OPS-908 Print closes it")
    [NSThread sleepForTimeInterval: 3.0];
    PASS(alertCount() - alertsBefore <= 1,
         "S-OPS-908 a job the stand-in printer cannot take is told once, by the printing system (%s)",
         [ShLastAlertText() UTF8String])

    /* The printing system's alert, where it came, is answered. */
    for (tries = 0; tries < 5 && !answers; tries++)
      {
        ShSetReplyTimeout(client, 3.0);
        NS_DURING
          answers = [client.app wtpVersion] == WTPProtocolVersion;
        NS_HANDLER
          answers = NO;
        NS_ENDHANDLER
        if (!answers)
          {
            ShX(@"key Return");
            [NSThread sleepForTimeInterval: 1.0];
          }
      }
    ShSetReplyTimeout(client, 60.0);
    NS_DURING
      [client waitUntilIdle: 10.0];
      answers = [client.app wtpVersion] == WTPProtocolVersion;
    NS_HANDLER
      answers = NO;
    NS_ENDHANDLER
    PASS(answers, "the application answers again")
    ShCloseViewersUnder(client, root);
    [[NSFileManager defaultManager] removeItemAtPath: root error: NULL];
  END_SET("Shell: File > Print")

  [pool release];
  return 0;
}
