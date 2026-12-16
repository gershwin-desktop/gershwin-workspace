/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_WTPSmoke.m - the first contract test: opens a folder in the running
 * application and checks what a user sees (Documentation/rewrite/PLAN.md,
 * section 4.2).  It talks to whichever application answers on
 * WTPConnectionName, so the same file runs against the current Workspace
 * and the rewrite.  With no application running it skips, so a normal test
 * run stays green. */

#import <Foundation/Foundation.h>
#import <unistd.h>
#import "Testing.h"
#import "WTPClient.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  WTPClient *client;

  START_SET("WTP smoke")
    NSString *tmp = NSTemporaryDirectory();
    NSString *root = [[tmp stringByAppendingPathComponent:
                             [NSString stringWithFormat: @"wtp-smoke-%d", (int)getpid()]]
                         stringByResolvingSymlinksInPath];
    NSNumber *win;
    NSDictionary *w;
    NSDictionary *item;
    NSDictionary *answer;
    NSArray *names;
    NSArray *expected = [NSArray arrayWithObjects: @"a.txt", @"b.txt", @"c.txt", nil];
    NSUInteger i;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }

    PASS([client.app wtpVersion] == 1, "the protocol version is 1")
    PASS([client waitUntilIdle: 20.0], "the application reaches idle")

    [fm removeItemAtPath: root error: NULL];
    [fm createDirectoryAtPath: root withIntermediateDirectories: YES attributes: nil error: NULL];
    for (i = 0; i < [expected count]; i++)
      {
        [fm createFileAtPath: [root stringByAppendingPathComponent: [expected objectAtIndex: i]]
                    contents: [@"x" dataUsingEncoding: NSUTF8StringEncoding]
                  attributes: nil];
      }

    answer = [client.app openFolder: root newBrowser: YES];
    PASS([WTPClient succeeded: answer], "the fixture folder opens (%s)",
         WTPStr([answer objectForKey: WTPKeyError]))
    [client waitUntilIdle: 20.0];

    w = [client windowForPath: root];
    PASS(w != nil, "a viewer window shows the fixture folder")
    win = [w objectForKey: WTPWindowNumber];

    names = [[client itemNamesInWindow: win] sortedArrayUsingSelector: @selector(compare:)];
    PASS([names isEqual: expected], "the three items are listed (%s)", WTPStr(names))

    answer = [client.app selectItems: [NSArray arrayWithObject: @"b.txt"] inWindow: win];
    PASS([WTPClient succeeded: answer], "selecting b.txt is accepted")
    [client waitUntilIdle: 20.0];
    item = [client itemNamed: @"b.txt" inWindow: win];
    PASS([[item objectForKey: WTPItemSelected] boolValue], "b.txt is selected")
    PASS(![[[client itemNamed: @"a.txt" inWindow: win] objectForKey: WTPItemSelected] boolValue],
         "a.txt is not selected")

    answer = [client.app performMenuItem: @"View > as List"];
    PASS([WTPClient succeeded: answer], "View > as List is performed (%s)",
         WTPStr([answer objectForKey: WTPKeyError]))
    [client waitUntilIdle: 20.0];
    w = [client windowNumbered: win];
    PASS([[w objectForKey: WTPWindowViewType] isEqual: WTPViewTypeList],
         "the window shows a list (%s)", WTPStr([w objectForKey: WTPWindowViewType]))

    /* The list view must keep the selection. */
    answer = [client.app selectItems: [NSArray arrayWithObject: @"b.txt"] inWindow: win];
    [client waitUntilIdle: 20.0];
    answer = [client.app performMenuItem: @"Edit > Cut"];
    PASS([WTPClient succeeded: answer], "Edit > Cut is performed (%s)",
         WTPStr([answer objectForKey: WTPKeyError]))
    [client waitUntilIdle: 20.0];
    item = [client itemNamed: @"b.txt" inWindow: win];
    PASS([[item objectForKey: WTPItemDimmed] boolValue], "b.txt is dimmed after Cut")

    answer = [client.app typeKeys: @"{escape}" inWindow: win];
    PASS([WTPClient succeeded: answer], "Escape is typed")
    [client waitUntilIdle: 20.0];
    item = [client itemNamed: @"b.txt" inWindow: win];
    PASS(![[item objectForKey: WTPItemDimmed] boolValue], "Escape undims b.txt")

    item = [client menuItem: @"View > Enter Full Screen"];
    PASS(item != nil && [[item objectForKey: WTPMenuEnabled] boolValue],
         "View > Enter Full Screen is enabled for a viewer")

    /* A drop on a place that cannot take it is answered with an error; it
     * must not leave the application waiting. */
    answer = [client.app dragItems: [NSArray arrayWithObject: @"a.txt"]
                          inWindow: win
                            toPath: [root stringByAppendingPathComponent: @"no-such-folder"]
                         modifiers: @""];
    PASS(![WTPClient succeeded: answer] && [answer objectForKey: WTPKeyError] != nil,
         "a drag to a path that does not exist is refused (%s)", WTPStr([answer objectForKey: WTPKeyError]))
    answer = [client.app dragItems: [NSArray arrayWithObject: @"a.txt"]
                          inWindow: win
                            toPath: [root stringByAppendingPathComponent: @"c.txt"]
                         modifiers: @""];
    PASS(![WTPClient succeeded: answer] && [answer objectForKey: WTPKeyError] != nil,
         "a drag onto a plain file is refused (%s)", WTPStr([answer objectForKey: WTPKeyError]))
    PASS([client waitUntilIdle: 20.0], "the application is still responsive after the refused drags")
    PASS([fm fileExistsAtPath: [root stringByAppendingPathComponent: @"a.txt"]],
         "the refused drags left the file alone")

    answer = [client.app closeWindow: win];
    PASS([WTPClient succeeded: answer], "the window is closed")
    [client waitUntilIdle: 20.0];
    PASS([client windowNumbered: win] == nil, "the closed window is gone from -windows")

    [fm removeItemAtPath: root error: NULL];
  END_SET("WTP smoke")

  [pool release];
  return 0;
}
