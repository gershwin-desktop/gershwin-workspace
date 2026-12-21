/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_OpenWith.m - S-PREF-401: File > Open With lists the applications that
 * open the selected document and ends with Other...; the context menu of
 * a document offers Open With; Other... asks for an application in a
 * modal panel, and Cancel there opens nothing. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"

static NSString *OWCenter(NSDictionary *item, NSString *key)
{
  NSRect r = NSRectFromString([item objectForKey: key]);

  return NSStringFromPoint(NSMakePoint(NSMidX(r), NSMidY(r)));
}

static NSDictionary *OWModalWindow(WTPClient *c)
{
  NSArray *all = ShWindows(c);
  NSUInteger i;

  for (i = 0; i < [all count]; i++)
    {
      if ([[[all objectAtIndex: i] objectForKey: WTPWindowModal] boolValue])
        {
          return [all objectAtIndex: i];
        }
    }
  return nil;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Open With")
    NSString *root;
    NSNumber *n;
    NSArray *menu;
    NSArray *context;
    NSDictionary *last;
    NSDictionary *modal;
    NSUInteger i, apps = 0;
    BOOL hasOpenWith = NO;
    NSDate *deadline;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = ShFixture(@"openwith");
    ShWrite([root stringByAppendingPathComponent: @"doc.txt"], @"text");
    [client.app openFolder: root newBrowser: NO];
    [client waitUntilIdle: 10.0];
    n = [ShViewerFor(client, root, 5.0) objectForKey: WTPWindowNumber];
    [client.app setViewType: WTPViewTypeIcon ofWindow: n];
    [client.app selectItems: [NSArray arrayWithObject: @"doc.txt"] inWindow: n];
    [client waitUntilIdle: 10.0];

    menu = ShPlain([client.app menuItemsUnder: @"File > Open With"]);
    last = [menu lastObject];
    for (i = 0; i + 1 < [menu count]; i++)
      {
        if ([[[menu objectAtIndex: i] objectForKey: WTPMenuEnabled] boolValue])
          {
            apps++;
          }
      }
    PASS(apps > 0, "File > Open With lists the applications that open a text file (%s)",
         WTPStr(menu))
    {
      BOOL plain = YES;

      for (i = 0; i + 1 < [menu count]; i++)
        {
          NSString *title = [[menu objectAtIndex: i] objectForKey: WTPMenuTitle];

          plain = plain && ![title hasSuffix: @".app"] && [title rangeOfString: @"(default)"].location == NSNotFound;
        }
      PASS(plain, "the applications are named without .app and without a default mark (%s)",
           WTPStr(menu))
    }
    PASS([[last objectForKey: WTPMenuTitle] isEqual: @"Other..."]
           && [[last objectForKey: WTPMenuEnabled] boolValue],
         "the submenu ends with Other..., enabled")

    context = ShPlain([client.app contextMenuItemsAtPoint:
                                    OWCenter([client itemNamed: @"doc.txt" inWindow: n],
                                             WTPItemIconFrame)
                                                 inWindow: n]);
    for (i = 0; i < [context count]; i++)
      {
        hasOpenWith = hasOpenWith
          || [[[context objectAtIndex: i] objectForKey: WTPMenuTitle] isEqual: @"Open With"];
      }
    PASS(hasOpenWith, "the context menu of a document offers Open With")

    /* Other... runs a modal panel; an application that runs it inside the
     * request answers late, which the short timeout absorbs. */
    [client.app selectItems: [NSArray arrayWithObject: @"doc.txt"] inWindow: n];
    [client waitUntilIdle: 10.0];
    ShSetReplyTimeout(client, 4.0);
    NS_DURING
      [client.app performMenuItem: @"File > Open With > Other..."];
    NS_HANDLER
    NS_ENDHANDLER
    ShSetReplyTimeout(client, 60.0);
    deadline = [NSDate dateWithTimeIntervalSinceNow: 5.0];
    while ((modal = OWModalWindow(client)) == nil && [deadline timeIntervalSinceNow] > 0)
      {
        [NSThread sleepForTimeInterval: 0.2];
      }
    PASS(modal != nil, "Other... asks for the application in a modal panel")
    if (modal != nil)
      {
        PASS([WTPClient succeeded: [client.app pressButton: @"Cancel"
                                                 inWindow: [modal objectForKey: WTPWindowNumber]]],
             "the panel can be cancelled")
        deadline = [NSDate dateWithTimeIntervalSinceNow: 5.0];
        while (OWModalWindow(client) != nil && [deadline timeIntervalSinceNow] > 0)
          {
            [NSThread sleepForTimeInterval: 0.2];
          }
        PASS(OWModalWindow(client) == nil, "after Cancel no modal panel is left")
      }
    ShCloseViewersUnder(client, root);
    [[NSFileManager defaultManager] removeItemAtPath: root error: NULL];
  END_SET("Open With")

  [pool release];
  return 0;
}
