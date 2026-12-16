/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_LookInside.m - the Look Inside panel follows the selection of the
 * window it was opened from, and arrow keys typed in the panel move that
 * selection (Q-C-0207). */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPClient.h"
#import "ItemsSupport.h"

static NSArray *selectedNames(WTPClient *client, NSNumber *win)
{
  NSArray *items = [NSArray arrayWithArray: [client.app itemsInWindow: win]];
  NSMutableArray *out = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      NSDictionary *d = [NSDictionary dictionaryWithDictionary: [items objectAtIndex: i]];

      if ([[d objectForKey: WTPItemSelected] boolValue])
        {
          [out addObject: [d objectForKey: WTPItemName]];
        }
    }
  return out;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Items: Look Inside")
    NSString *root;
    NSNumber *win, *panel = nil;
    NSArray *before = [NSArray arrayWithArray: [NSArray array]], *after, *known;
    NSDictionary *answer;
    NSUInteger i;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }

    root = ItemsTempRoot(@"lookinside");
    ItemsMakeFiles(root, 4);
    win = ItemsOpen(client, root);
    [client.app selectItems: [NSArray arrayWithObject: @"f001.txt"] inWindow: win];
    [client waitUntilIdle: 20.0];
    known = [NSArray arrayWithArray: [client.app windows]];
    answer = [client.app performMenuItem: @"File > Look Inside"];
    PASS([WTPClient succeeded: answer], "File > Look Inside is performed (%s)", WTPStr([answer objectForKey: WTPKeyError]))
    [client waitUntilIdle: 20.0];
    {
      NSArray *ws = [NSArray arrayWithArray: [client.app windows]];

      for (i = 0; i < [ws count]; i++)
        {
          NSDictionary *d = [NSDictionary dictionaryWithDictionary: [ws objectAtIndex: i]];

          if ([[d objectForKey: WTPWindowKind] isEqual: WTPKindOther] &&
              [[d objectForKey: WTPWindowTitle] isEqual: @"f001.txt"])
            {
              panel = [d objectForKey: WTPWindowNumber];
            }
        }
    }
    (void)known;
    PASS(panel != nil, "the Look Inside panel opens, titled with the selected item")
    if (panel == nil)
      {
        ItemsClose(client, win);
        SKIP("no Look Inside panel to type into")
      }
    before = selectedNames(client, win);
    PASS([before isEqual: [NSArray arrayWithObject: @"f001.txt"]], "the source window selects f001.txt (%s)", WTPStr(before))
    usleep(500000);
    [client.app typeKeys: @"{right}" inWindow: panel];
    [client waitUntilIdle: 20.0];
    after = selectedNames(client, win);
    PASS([after count] == 1 && ![after isEqual: before],
         "Q-C-0207 an arrow key typed in the panel moves the selection of the source window (%s)", WTPStr(after))
    [client.app closeWindow: panel];
    [client waitUntilIdle: 20.0];
    ItemsClose(client, win);
    [[NSFileManager defaultManager] removeItemAtPath: root error: NULL];
  END_SET("Items: Look Inside")

  [pool release];
  return 0;
}
