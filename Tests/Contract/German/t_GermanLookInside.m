/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_GermanLookInside.m - with NSLanguages (German) the Look Inside panel
 * counts the items it steps through in German, "1 von 3" (S-LOOK-007).
 * The old application lists no controls (-controlsInWindow:), so the
 * check is dashed there. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPClient.h"
#import "WTPExpect.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];

  START_SET("German: the Look Inside counter")
    WTPClient *c;
    NSString *root;
    NSArray *names = [NSArray arrayWithObjects: @"a.txt", @"b.txt", @"c.txt", nil];
    NSArray *all, *controls = nil;
    NSNumber *win, *panel = nil;
    NSMutableArray *texts = [NSMutableArray array];
    NSUInteger i;

    c = [WTPClient connectWithTimeout: 3.0];
    if (c == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [c waitUntilIdle: 20.0];
    root = [[NSTemporaryDirectory() stringByAppendingPathComponent: @"wtp-german-look"]
             stringByResolvingSymlinksInPath];
    [fm removeItemAtPath: root error: NULL];
    [fm createDirectoryAtPath: root withIntermediateDirectories: YES attributes: nil error: NULL];
    for (i = 0; i < [names count]; i++)
      {
        [fm createFileAtPath: [root stringByAppendingPathComponent: [names objectAtIndex: i]]
                    contents: [@"text" dataUsingEncoding: NSUTF8StringEncoding]
                  attributes: nil];
      }
    [c.app openFolder: root newBrowser: YES];
    [c waitUntilIdle: 20.0];
    win = [[c windowForPath: root] objectForKey: WTPWindowNumber];
    PASS(win != nil, "a viewer window opens")
    [c.app selectItems: names inWindow: win];
    [c waitUntilIdle: 20.0];
    [c.app performMenuItem: @"File > Look Inside"];
    [c waitUntilIdle: 20.0];
    [NSThread sleepForTimeInterval: 1.0];
    all = WTPPlain([c.app windows]);
    for (i = 0; i < [all count]; i++)
      {
        NSDictionary *d = [all objectAtIndex: i];

        if ([[d objectForKey: WTPWindowKind] isEqual: WTPKindOther]
            && [names containsObject: [d objectForKey: WTPWindowTitle]])
          {
            panel = [d objectForKey: WTPWindowNumber];
          }
      }
    PASS(panel != nil, "S-LOOK-007 the Look Inside panel opens on the selection (%s)",
         WTPStr([all valueForKey: WTPWindowTitle]))
    if (panel != nil)
      {
        NS_DURING
          controls = WTPPlain([c.app controlsInWindow: panel]);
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
        WTP_PASS_FIXED([texts containsObject: @"1 von 3"], "S-LOOK-007",
                       "the panel counts the items in German, 1 von 3 (%s)", WTPStr(texts));
        [c.app closeWindow: panel];
        [c waitUntilIdle: 20.0];
      }
    [c.app closeWindow: win];
    [c waitUntilIdle: 20.0];
    [fm removeItemAtPath: root error: NULL];
  END_SET("German: the Look Inside counter")
  [pool release];
  return 0;
}
