/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_KeyFocus.m - a window the window manager gives the keyboard becomes
 * the key window, without a click (S-SHELL-340).  Another program, a
 * plain X11 clock, has the focus first; then the window manager focuses a
 * viewer as it does on its own: on a request to activate the window, on a
 * request addressed to the window's frame (as a pager sends it), and by
 * setting the focus on the window without a focus request.  The viewer
 * must then be key, so that File > Open and typing reach it: seen on
 * Debian, where File > Open did nothing after the window manager had
 * brought a viewer forward. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"

static NSString *Trim(NSString *s)
{
  return [s stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

/* The window the window manager names active, as a decimal id. */
static NSString *Active(void)
{
  return Trim(ShX(@"getactivewindow"));
}

/* The parent of window as a decimal id, "" when it sits on the root. */
static NSString *ParentOf(NSString *window)
{
  NSString *out = ShSh([NSString stringWithFormat:
                                   @"DISPLAY=%@ xwininfo -tree -id %@ | sed -n 's/.*Parent window id: \\(0x[0-9a-f]*\\).*/\\1/p'",
                                 ShDisplay(), window], NULL);
  NSString *root = ShSh([NSString stringWithFormat:
                                    @"DISPLAY=%@ xwininfo -root | sed -n 's/.*Window id: \\(0x[0-9a-f]*\\).*/\\1/p'",
                                  ShDisplay()], NULL);
  unsigned parent = 0, rootId = 0;

  [[NSScanner scannerWithString: Trim(out)] scanHexInt: &parent];
  [[NSScanner scannerWithString: Trim(root)] scanHexInt: &rootId];
  return parent != 0 && parent != rootId ? [NSString stringWithFormat: @"%u", parent] : @"";
}

/* The client window among the windows a search found: the window manager
 * may give the frame it puts around a window the same name and process,
 * and the frame comes first. */
static NSString *Client(NSString *found)
{
  NSArray *lines = [Trim(found) componentsSeparatedByString: @"\n"];
  NSUInteger i;

  for (i = 0; i < [lines count]; i++)
    {
      NSString *window = Trim([lines objectAtIndex: i]);

      if ([window length] > 0 && [ParentOf(window) length] > 0)
        {
          return window;
        }
    }
  return Trim([lines objectAtIndex: 0]);
}

static BOOL IsKey(WTPClient *client, NSString *root)
{
  return [[ShViewerFor(client, root, 0.5) objectForKey: WTPWindowKey] boolValue];
}

static BOOL WaitKey(WTPClient *client, NSString *root, BOOL wanted, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  while (IsKey(client, root) != wanted && [deadline timeIntervalSinceNow] > 0)
    {
      [NSThread sleepForTimeInterval: 0.2];
    }
  return IsKey(client, root) == wanted;
}

/* Gives the clock the focus, so that the viewer is not key: the window
 * manager may take a moment, so the request is made again. */
static BOOL FocusClock(WTPClient *client, NSString *root, NSString *clock)
{
  int round;

  for (round = 0; round < 4 && ![Active() isEqualToString: clock]; round++)
    {
      ShX([NSString stringWithFormat: @"windowactivate %@", clock]);
      [NSThread sleepForTimeInterval: 1.0];
    }
  return [Active() isEqualToString: clock] && WaitKey(client, root, NO, 5.0);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Shell: a window the window manager focuses becomes key")
    NSString *root, *viewer = @"", *clock = @"", *frame;
    NSDate *deadline;
    int clockPid;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    if ([ShSh(@"command -v xclock", NULL) length] == 0)
      {
        SKIP("no xclock to stand in for another program")
      }
    [client waitUntilIdle: 20.0];
    root = ShFixture(@"keyfocus");
    ShWrite([root stringByAppendingPathComponent: @"note.txt"], @"note");
    [client.app openFolder: root newBrowser: YES];
    [client waitUntilIdle: 10.0];
    deadline = [NSDate dateWithTimeIntervalSinceNow: 10.0];
    while ([viewer length] == 0 && [deadline timeIntervalSinceNow] > 0)
      {
        [NSThread sleepForTimeInterval: 0.3];
        viewer = Client(ShX([NSString stringWithFormat: @"search --onlyvisible --pid %@ --name '^%@$'",
                                                         ShAppPid(), [root lastPathComponent]]));
      }
    if ([viewer length] == 0)
      {
        SKIP("the viewer shows no X window")
      }

    clockPid = [ShSh([NSString stringWithFormat:
                                 @"DISPLAY=%@ xclock -name wtpkeyclock >/dev/null 2>&1 & echo $!",
                               ShDisplay()], NULL) intValue];
    deadline = [NSDate dateWithTimeIntervalSinceNow: 15.0];
    while ([clock length] == 0 && [deadline timeIntervalSinceNow] > 0)
      {
        [NSThread sleepForTimeInterval: 0.3];
        clock = Client(ShX([NSString stringWithFormat: @"search --onlyvisible --pid %d", clockPid]));
      }
    if ([clock length] == 0)
      {
        ShSh([NSString stringWithFormat: @"kill %d", clockPid], NULL);
        SKIP("the clock shows no window")
      }

    /* The request to activate the window: the window manager focuses it
     * and asks it to take the focus. */
    PASS(FocusClock(client, root, clock), "the clock takes the focus from the viewer (%s, %s, %d)",
         [Active() UTF8String], [clock UTF8String], IsKey(client, root));
    ShX([NSString stringWithFormat: @"windowactivate %@", viewer]);
    PASS(WaitKey(client, root, YES, 5.0),
         "S-SHELL-340 a viewer the window manager activates on request becomes key")

    /* The request addressed to the frame, as a pager resolves the window
     * by its name: the window manager focuses the frame. */
    frame = ParentOf(viewer);
    PASS(FocusClock(client, root, clock), "the clock takes the focus again");
    ShX([NSString stringWithFormat: @"windowactivate %@",
                                    [frame length] > 0 ? frame : viewer]);
    WTP_PASS_FIXED(WaitKey(client, root, YES, 5.0), "S-SHELL-340",
                   "a viewer whose frame the window manager activates becomes key (frame %s)",
                   [frame UTF8String]);

    /* The focus set on the window without a request to take it. */
    PASS(FocusClock(client, root, clock), "the clock takes the focus once more");
    ShX([NSString stringWithFormat: @"windowfocus %@", viewer]);
    WTP_PASS_FIXED(WaitKey(client, root, YES, 5.0), "S-SHELL-340",
                   "a viewer that gets the keyboard without a request becomes key");

    ShSh([NSString stringWithFormat: @"kill %d", clockPid], NULL);
    ShCloseViewersUnder(client, root);
    [[NSFileManager defaultManager] removeItemAtPath: root error: NULL];
  END_SET("Shell: a window the window manager focuses becomes key")

  [pool release];
  return 0;
}
