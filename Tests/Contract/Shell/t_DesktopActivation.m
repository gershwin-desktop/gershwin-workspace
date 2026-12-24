/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_DesktopActivation.m - a click on the desktop makes Workspace the
 * frontmost application every time, while another application was in front
 * (S-DESK-004).  The menu bar shows the menus of the application the window
 * manager names frontmost (_ACTIVE_APPLICATION on the root window), and the
 * window manager never sees a click on the desktop itself, so the click has
 * to reach it from the application.  The clicks are real X events sent with
 * xdotool; the other application is the text editor. */

#import "ShellHelpers.h"
#import "Testing.h"
#import "WTPExpect.h"
#import <Foundation/Foundation.h>

#define EDITOR @"/System/Applications/TextEdit.app/TextEdit"

static int screenHeight;

/* The process the window manager names frontmost, 0 for none. */
static int Frontmost(void)
{
  NSString *out = ShSh([NSString stringWithFormat: @"DISPLAY=%@ xprop -root _ACTIVE_APPLICATION",
                                                   ShDisplay()], NULL);
  NSRange equals = [out rangeOfString: @"= "];

  return equals.location == NSNotFound ? 0 : [[out substringFromIndex: NSMaxRange(equals)] intValue];
}

/* Waits up to timeout seconds for pid to be frontmost. */
static BOOL AwaitFrontmost(int pid, NSTimeInterval timeout)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: timeout];

  while (Frontmost() != pid && [until timeIntervalSinceNow] > 0)
    {
      [NSThread sleepForTimeInterval: 0.1];
    }
  return Frontmost() == pid;
}

/* Makes the editor the frontmost application, as the user does by
 * clicking into its window.  The window manager is asked to activate the
 * window instead of a click: under load the window manager at times
 * ignores a click into the editor right after Workspace took the front
 * from it, and that is not what this test measures. */
static BOOL BringForward(NSString *window, int pid)
{
  ShX([NSString stringWithFormat: @"windowactivate --sync %@", window]);
  return AwaitFrontmost(pid, 5.0);
}

/* Clicks at the screen point (y up). */
static void ClickAt(NSPoint p)
{
  ShX([NSString stringWithFormat: @"mousemove %d %d click 1", (int)p.x, screenHeight - (int)p.y]);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-DESK-004 a click on the desktop makes Workspace frontmost")
    WTPClient *client = [WTPClient connectWithTimeout: 5.0];
    /* The process of the Desktop window: another instance of the application
     * may run for the same user. */
    int app = [ShX(@"search --onlyvisible --name '^Desktop$' getwindowpid") intValue];
    int editor = 0, i, emptyCount = 0, iconCount = 0;
    const int rounds = 5;
    NSString *editorWindow = nil;
    NSPoint empty, icon;
    NSNumber *dn;
    NSDictionary *root;
    NSDate *until;

    if (client == nil || app <= 0)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    if (![[NSFileManager defaultManager] isExecutableFileAtPath: EDITOR])
      {
        SKIP("no text editor to stand in for another application")
      }
    [client waitUntilIdle: 20.0];
    screenHeight = [[[ShSh(@"xdotool getdisplaygeometry", NULL)
        componentsSeparatedByString: @" "] lastObject] intValue];
    dn = [[ShWindowsOfKind(client, WTPKindDesktop) lastObject] objectForKey: WTPWindowNumber];
    root = ShItemNamed(client, dn, @"System Disk");
    if (dn == nil || root == nil || screenHeight <= 0)
      {
        SKIP("the desktop or its System Disk is not listed")
      }
    icon = NSMakePoint(NSMidX(NSRectFromString([root objectForKey: WTPItemIconFrame])),
                       NSMidY(NSRectFromString([root objectForKey: WTPItemIconFrame])));
    editor = [ShSh([NSString stringWithFormat: @"DISPLAY=%@ %@ >/dev/null 2>&1 & echo $!",
                                               ShDisplay(), EDITOR], NULL) intValue];
    until = [NSDate dateWithTimeIntervalSinceNow: 20.0];
    while ([editorWindow length] == 0 && [until timeIntervalSinceNow] > 0)
      {
        [NSThread sleepForTimeInterval: 0.3];
        editorWindow = [[[ShX([NSString stringWithFormat: @"search --onlyvisible --pid %d", editor])
            componentsSeparatedByString: @"\n"] objectAtIndex: 0]
            stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
      }
    if ([editorWindow length] == 0)
      {
        ShSh([NSString stringWithFormat: @"kill %d", editor], NULL);
        SKIP("the text editor shows no window")
      }
    /* The editor's window on the left, so the right half of the desktop and
     * its System Disk stay uncovered. */
    ShX([NSString stringWithFormat: @"windowsize %@ 300 300 windowmove %@ 40 80",
                                    editorWindow, editorWindow]);
    [NSThread sleepForTimeInterval: 1.0];
    empty = NSMakePoint(600, screenHeight / 2);
    for (i = 0; i < rounds; i++)
      {
        if (!BringForward(editorWindow, editor))
          {
            continue;
          }
        ClickAt(empty);
        emptyCount += AwaitFrontmost(app, 3.0) ? 1 : 0;
        if (!BringForward(editorWindow, editor))
          {
            continue;
          }
        ClickAt(icon);
        iconCount += AwaitFrontmost(app, 3.0) ? 1 : 0;
      }
    PASS(emptyCount == rounds,
         "a click on the empty desktop makes Workspace frontmost every time (%d of %d, "
         "Workspace %d, frontmost %d)", emptyCount, rounds, app, Frontmost())
    PASS(iconCount == rounds,
         "a click on a desktop icon makes Workspace frontmost every time (%d of %d)",
         iconCount, rounds)
    ShSh([NSString stringWithFormat: @"kill %d", editor], NULL);
    [NSThread sleepForTimeInterval: 1.0];
    ShSh([NSString stringWithFormat: @"kill -9 %d 2>/dev/null", editor], NULL);
  END_SET("S-DESK-004 a click on the desktop makes Workspace frontmost")

  [pool release];
  return 0;
}
