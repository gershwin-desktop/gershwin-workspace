/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_Opening.m - Q-B-0243: a document package that no application claims
 * is shown as a folder instead of bouncing back to Workspace; Q-B-0197:
 * dropping on the Dock's Trash ends the drag and leaves nothing open. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("opening")
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root;
    NSString *pkg;
    NSDictionary *w;
    NSNumber *n;
    NSUInteger viewersBefore;
    NSString *trash = [ShHome() stringByAppendingPathComponent: @".Trash"];
    NSString *dropped;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = ShFixture(@"opening");
    pkg = [root stringByAppendingPathComponent: @"thing.wtpunclaimed"];
    ShWrite([pkg stringByAppendingPathComponent: @"Contents/data.txt"], @"x");
    ShWrite([root stringByAppendingPathComponent: @"drop-me.txt"], @"drop");

    [client.app openFolder: root newBrowser: YES];
    [client waitUntilIdle: 10.0];
    w = ShViewerFor(client, root, 5.0);
    n = [w objectForKey: WTPWindowNumber];
    viewersBefore = [ShWindowsOfKind(client, WTPKindViewer) count];

    /* Q-B-0243 */
    [client.app selectItems: [NSArray arrayWithObject: @"thing.wtpunclaimed"] inWindow: n];
    [client waitUntilIdle: 10.0];
    ShSetReplyTimeout(client, 8.0);
    NS_DURING
      [client.app performMenuItem: @"File > Open"];
    NS_HANDLER
      /* a reply that never comes means the answer was an alert: caught by the check below */
    NS_ENDHANDLER
    [NSThread sleepForTimeInterval: 1.0];
    ShSetReplyTimeout(client, 60.0);
    PASS(ShViewerFor(client, pkg, 5.0) != nil,
         "Q-B-0243 opening a package nobody claims shows it as a folder")

    /* Q-B-0197 */
    dropped = [root stringByAppendingPathComponent: @"drop-me.txt"];
    {
      NSDictionary *tile = ShTileNamed(client, @"Trash");
      NSDictionary *a;

      [client.app selectItems: [NSArray arrayWithObject: @"drop-me.txt"] inWindow: n];
      [client waitUntilIdle: 10.0];
      a = ShPlain([client.app dragItems: [NSArray arrayWithObject: @"drop-me.txt"] inWindow: n
                                 toPath: [tile objectForKey: WTPTilePath] modifiers: @""]);
      [client waitUntilIdle: 20.0];
      PASS([WTPClient succeeded: a] && ![fm fileExistsAtPath: dropped]
               && [[fm contentsOfDirectoryAtPath: trash error: NULL] containsObject: @"drop-me.txt"],
           "Q-B-0197 an item dropped on the Trash tile is trashed")
      PASS([ShWindowsOfKind(client, WTPKindViewer) count] == viewersBefore + 1
               && [client waitUntilIdle: 10.0],
           "Q-B-0197 after the drop nothing extra is left open and the application is idle")
      ShSh([NSString stringWithFormat: @"rm -rf '%@/drop-me.txt'", trash], NULL);
    }

    ShCloseViewersUnder(client, root);
    [fm removeItemAtPath: root error: NULL];
  END_SET("opening")

  [pool release];
  return 0;
}
