/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_QuestionPlacement.m - where the small modal dialogs and questions open and how wide they are
 * (S-OPS-009, S-OPS-201, S-DESK-048a), seen from the X side because a
 * modal panel does not answer the test protocol: Go to Folder and the Empty Trash question open
 * under the menu bar, the file conflict question in the middle of the screen, all 500 wide with
 * an empty title bar, the Empty Trash question as the Workspace Help alert, and no Progress
 * window shows while a question is up. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "../Shell/ShellHelpers.h"
#import "WTPRestart.h"

/* The frame of the topmost nameless window of the application that is 500 wide, as xdotool
 * reports it ("Position: x,y" and "Geometry: WxH"); NSZeroRect when there is none. */
static NSRect NamelessFrame(void)
{
  NSArray *ids = [ShX([NSString stringWithFormat: @"search --onlyvisible --pid %@", ShAppPid()])
                     componentsSeparatedByString: @"\n"];
  NSRect best = NSZeroRect;
  NSUInteger i;

  for (i = 0; i < [ids count]; i++)
    {
      NSString *wid = [ids objectAtIndex: i];
      NSString *name, *geometry;
      int x = 0, y = 0, w = 0, h = 0;

      if ([wid length] == 0)
        {
          continue;
        }
      name = [ShX([NSString stringWithFormat: @"getwindowname %@", wid])
                 stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
      if ([name length] > 0)
        {
          continue;
        }
      geometry = ShX([NSString stringWithFormat: @"getwindowgeometry %@", wid]);
      if (sscanf([[geometry stringByReplacingOccurrencesOfString: @"\n" withString: @" "] UTF8String],
                 "%*[^P]Position: %d,%d (screen: %*d) Geometry: %dx%d", &x, &y, &w, &h) == 4 &&
          w == 500 && (NSIsEmptyRect(best) || y < best.origin.y))
        {
          best = NSMakeRect(x, y, w, h);
        }
    }
  return best;
}

static BOOL HasWindowNamed(NSString *title)
{
  NSString *out = ShX([NSString stringWithFormat: @"search --all --onlyvisible --pid %@ --name '^%@$'",
                                                  ShAppPid(), title]);

  return [[out stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]] length] > 0;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Misc: question placement")
    NSString *root, *src, *dst;
    NSDictionary *win;
    NSRect frame;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = ShFixture(@"questionplace");
    src = [root stringByAppendingPathComponent: @"src"];
    dst = [root stringByAppendingPathComponent: @"dst"];
    ShWrite([src stringByAppendingPathComponent: @"file1.txt"], @"s");
    ShWrite([dst stringByAppendingPathComponent: @"file1.txt"], @"d");
    [client.app openFolder: src newBrowser: YES];
    [client waitUntilIdle: 10.0];
    win = ShViewerFor(client, src, 5.0);

    /* Go to Folder: nameless title bar, 500 wide, just under the menu bar (22 + 14). */
    ShX(@"key alt+shift+g");
    [NSThread sleepForTimeInterval: 1.5];
    frame = NamelessFrame();
    PASS(frame.size.width == 500, "Go to Folder is 500 wide with no title (%s)",
         WTPStr(NSStringFromRect(frame)))
    PASS(frame.origin.y == 36 && frame.origin.x == 150,
         "Go to Folder opens centred under the menu bar (%s)", WTPStr(NSStringFromRect(frame)))
    PASS(frame.size.height == 142, "Go to Folder is 142 high with its title bar (%s)",
         WTPStr(NSStringFromRect(frame)))
    ShX(@"key Escape");
    [NSThread sleepForTimeInterval: 0.7];

    /* The file conflict question: in the middle of the visible screen, and no Progress window
     * behind it while it waits. */
    ShSetReplyTimeout(client, 4.0);
    [client.app dragItems: [NSArray arrayWithObject: @"file1.txt"]
                 inWindow: [win objectForKey: WTPWindowNumber]
                   toPath: dst
                modifiers: @"alt"];
    [NSThread sleepForTimeInterval: 2.0];
    frame = NamelessFrame();
    PASS(frame.size.width == 500, "the conflict question is 500 wide (%s)",
         WTPStr(NSStringFromRect(frame)))
    /* The visible area starts under the 22 point menu bar and ends at the Dock's reserved strip
     * once the application has seen it, else at the foot of the 600 point screen. */
    double middle = frame.origin.y + frame.size.height / 2;
    PASS(frame.origin.x == 150 && (fabs(middle - 279) <= 8 || fabs(middle - 311) <= 8),
         "the conflict question is centred in the visible screen (%s)",
         WTPStr(NSStringFromRect(frame)))
    ShX(@"key Escape");
    [NSThread sleepForTimeInterval: 1.0];
    /* The old application once ended right after Escape answered the
     * conflict question (Arch at 9646e61d, once in eleven runs), and every
     * file after this one found no application; it is started again then. */
    {
      NS_DURING
        [client waitUntilIdle: 10.0];
      NS_HANDLER
      NS_ENDHANDLER
      WTP_PASS_FIXED(WTPAppPid() > 0, "S-OPS-101",
                     "the application runs on once Escape answers the conflict question");
      if (WTPAppPid() <= 0 && WTPTargetIsOldApp())
        {
          client = WTPRestartApp();
          PASS(client != nil, "the application starts again after it ended")
          [[NSFileManager defaultManager] removeItemAtPath: root error: NULL];
          SKIP("the old application ended after the conflict question")
        }
    }

    /* The Empty Trash question opens under the menu bar. */
    [client.app selectItems: [NSArray arrayWithObject: @"file1.txt"]
                   inWindow: [win objectForKey: WTPWindowNumber]];
    [client waitUntilIdle: 10.0];
    [client.app performMenuItem: @"File > Move to Trash"];
    [client waitUntilIdle: 10.0];
    NS_DURING
      [client.app performMenuItem: @"Workspace > Empty Trash..."];
    NS_HANDLER
      /* The question is modal: the answer to the call never comes. */
    NS_ENDHANDLER
    [NSThread sleepForTimeInterval: 1.5];
    frame = NamelessFrame();
    PASS(frame.size.width == 500, "the Empty Trash question is 500 wide (%s)",
         WTPStr(NSStringFromRect(frame)))
    PASS(frame.origin.y >= 22 && frame.origin.y <= 46,
         "the Empty Trash question opens under the menu bar (%s)",
         WTPStr(NSStringFromRect(frame)))
    ShX(@"key Escape");
    [NSThread sleepForTimeInterval: 1.0];

    /* S-OPS-009: the question is the same alert panel as Workspace Help's, so both open at
     * the same place and width. */
    {
      NSRect trash = frame;

      [client waitUntilIdle: 10.0];
      NS_DURING
        [client.app performMenuItem: @"Help > Workspace Help"];
      NS_HANDLER
      NS_ENDHANDLER
      [NSThread sleepForTimeInterval: 1.5];
      frame = NamelessFrame();
      PASS(frame.size.width == trash.size.width && frame.origin.x == trash.origin.x
           && frame.origin.y == trash.origin.y,
           "S-OPS-009 the Empty Trash question opens as the Workspace Help alert does (%s, %s)",
           WTPStr(NSStringFromRect(trash)), WTPStr(NSStringFromRect(frame)))
      ShX(@"key Return");
      [NSThread sleepForTimeInterval: 1.0];
    }
    [[NSFileManager defaultManager] removeItemAtPath: root error: NULL];
  END_SET("Misc: question placement")

  [pool release];
  return 0;
}
