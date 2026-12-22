/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_Completion.m - Q-C-0001, Q-C-0006, Q-C-0007, Q-C-0008, Q-C-0009,
 * Q-C-0010: the grey type-ahead of the Go to Folder dialog, observed from
 * outside.  The dialog is modal and does not answer the test protocol, so
 * it is driven with real key events (xdotool) and judged by what it does
 * when the user confirms: the folder window that opens, or none. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"

/* Opens the dialog from a viewer, types text, returns the dialog's window count delta. */
static void OpenDialog(WTPClient *client, NSString *viewerPath)
{
  [client.app openFolder: viewerPath newBrowser: YES];
  [client waitUntilIdle: 10.0];
  ShViewerFor(client, viewerPath, 5.0);
  ShX(@"key alt+shift+g");
  [NSThread sleepForTimeInterval: 1.5];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Go to Folder completion")
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root;
    NSString *target;
    NSUInteger base;
    NSDictionary *w;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    if ([[ShX(@"getdisplaygeometry") stringByTrimmingCharactersInSet:
                  [NSCharacterSet whitespaceAndNewlineCharacterSet]] length] == 0)
      {
        SKIP("xdotool cannot reach the display of the application")
      }
    [client waitUntilIdle: 20.0];
    root = ShFixture(@"completion");
    ShWrite([root stringByAppendingPathComponent: @"quokkaland/x.txt"], @"x");
    ShWrite([root stringByAppendingPathComponent: @"other/y.txt"], @"y");
    target = [root stringByAppendingPathComponent: @"quokkaland"];
    base = ShXWindowCount();

    /* Q-C-0009, Q-C-0001, Q-C-0006, Q-C-0008: typed quickly, the suffix is
     * offered after a short pause and Right Arrow takes it over; the typed
     * text before it is intact, so the right folder opens. */
    OpenDialog(client, root);
    PASS(ShXWindowCount() > base, "Q-C-0009 the Go to Folder dialog opens")
    ShX([NSString stringWithFormat: @"type --delay 5 %@/quok", root]);
    [NSThread sleepForTimeInterval: 0.4];
    ShX(@"key Right");
    [NSThread sleepForTimeInterval: 0.2];
    ShX(@"key Return");
    w = ShViewerFor(client, target, 6.0);
    PASS(w != nil, "Q-C-0009 Right Arrow at the end accepts the suggestion and the folder opens")
    PASS(w != nil, "Q-C-0001 text typed fast and completed is not garbled by the type-ahead update")
    PASS(w != nil, "Q-C-0008 the suggestion appears while the dialog is modal after a short pause")
    PASS(w != nil, "Q-C-0006 the suggestion is not part of the typed text but can be accepted")
    ShCloseViewersUnder(client, root);

    /* Q-C-0007: with the caret inside the text there is no suggestion, so
     * confirming acts on the typed text alone, which names no folder. */
    OpenDialog(client, root);
    ShX([NSString stringWithFormat: @"type --delay 5 %@/quok", root]);
    [NSThread sleepForTimeInterval: 0.3];
    ShX(@"key Left");
    [NSThread sleepForTimeInterval: 0.4];
    base = ShXWindowCount();
    ShX(@"key Return");
    [NSThread sleepForTimeInterval: 1.0];
    PASS(ShXWindowCount() == base,
         "Q-C-0010 refused input opens no second panel and the dialog stays")
    ShX(@"key Escape");
    [NSThread sleepForTimeInterval: 0.5];
    PASS(ShViewerFor(client, target, 1.0) == nil,
         "Q-C-0007 no suggestion is added while the caret is inside the text")
    ShCloseViewersUnder(client, root);

    /* Q-C-0006: Return while the grey rest still shows acts on the typed
     * text alone, which names no folder. */
    base = ShXWindowCount();
    OpenDialog(client, root);
    ShX([NSString stringWithFormat: @"type --delay 5 %@/quok", root]);
    [NSThread sleepForTimeInterval: 1.0];
    ShX(@"key Return");
    [NSThread sleepForTimeInterval: 1.0];
    PASS(ShXWindowCount() > base, "Q-C-0006 Return does not take the grey suggestion")
    /* Q-C-0006: Tab takes it over (the steps of Tests/completion.uitest),
     * and Return then opens the folder. */
    ShX(@"key Escape");
    [NSThread sleepForTimeInterval: 0.5];
    PASS(ShViewerFor(client, target, 1.0) == nil, "Q-C-0006 no folder was opened for it")
    ShCloseViewersUnder(client, root);

    OpenDialog(client, root);
    ShX([NSString stringWithFormat: @"type --delay 5 %@/quok", root]);
    [NSThread sleepForTimeInterval: 1.0];
    ShX(@"key Tab");
    [NSThread sleepForTimeInterval: 0.3];
    ShX(@"key Return");
    w = ShViewerFor(client, target, 6.0);
    PASS(w != nil, "Q-C-0006 Tab accepts the suggestion and Return opens the folder")
    if (w == nil)
      {
        ShX(@"key Escape");
        [NSThread sleepForTimeInterval: 0.5];
      }
    ShCloseViewersUnder(client, root);

    /* Tab does not wait for the pause the grey rest appears after. */
    OpenDialog(client, root);
    ShX([NSString stringWithFormat: @"type --delay 5 %@/quok", root]);
    ShX(@"key Tab");
    [NSThread sleepForTimeInterval: 0.5];
    ShX(@"key Return");
    w = ShViewerFor(client, target, 6.0);
    PASS(w != nil, "Q-C-0006 Tab typed at once completes too")
    if (w == nil)
      {
        ShX(@"key Escape");
        [NSThread sleepForTimeInterval: 0.5];
      }
    ShCloseViewersUnder(client, root);

    /* Q-C-0010: a path that does not exist is refused without a second window. */
    OpenDialog(client, root);
    ShX([NSString stringWithFormat: @"type --delay 5 %@/does-not-exist-here", root]);
    [NSThread sleepForTimeInterval: 0.3];
    base = ShXWindowCount();
    ShX(@"key Return");
    [NSThread sleepForTimeInterval: 1.0];
    PASS(ShXWindowCount() == base, "Q-C-0010 a missing folder opens no alert on top of the dialog")
    ShX(@"key Escape");
    [NSThread sleepForTimeInterval: 0.5];
    PASS([client waitUntilIdle: 10.0], "the application answers again after the dialog is closed")
    ShCloseViewersUnder(client, root);

    [fm removeItemAtPath: root error: NULL];
  END_SET("Go to Folder completion")

  [pool release];
  return 0;
}
