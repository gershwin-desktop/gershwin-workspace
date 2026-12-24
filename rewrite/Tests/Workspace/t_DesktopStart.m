/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The rules the desktop applies at start-up and to clicks: the folders it
 * needs are made (S-DESK-014), and only a click activates the application
 * (S-DESK-004). */

#import "GWDesktopArea.h"
#import "Testing.h"

int main(void)
{
  @autoreleasepool {
    START_SET("S-DESK-004 only a click activates")
    PASS(GWDesktopEventActivates(NSLeftMouseDown, NO), "a left click on an inactive application");
    PASS(GWDesktopEventActivates(NSRightMouseDown, NO), "a right click on an inactive application");
    PASS(!GWDesktopEventActivates(NSLeftMouseDown, YES), "an active application stays as it is");
    PASS(!GWDesktopEventActivates(NSKeyDown, NO), "a key does not activate");
    PASS(!GWDesktopEventActivates(NSLeftMouseUp, NO), "a release does not activate");
    /* The window manager never sees a click on the desktop, and the
     * toolkit's idea of being active can be stale, so every press tells
     * the window manager, which hands the menu bar to Workspace. */
    PASS(GWDesktopEventReportsFrontmost(NSLeftMouseDown) &&
             GWDesktopEventReportsFrontmost(NSRightMouseDown),
         "every press makes Workspace the frontmost application, active or not");
    PASS(!GWDesktopEventReportsFrontmost(NSLeftMouseUp) &&
             !GWDesktopEventReportsFrontmost(NSKeyDown) &&
             !GWDesktopEventReportsFrontmost(NSMouseMoved),
         "a release, a key or a move does not");
    PASS_EQUAL(GWDesktopActivateApplicationMessage, @"_ACTIVATE_APPLICATION",
               "the window manager's message for it");
    END_SET("S-DESK-004 only a click activates")

    START_SET("S-DESK-014 the desktop's folders are made")
    NSFileManager *files = [NSFileManager defaultManager];
    NSString *home = [NSTemporaryDirectory()
        stringByAppendingPathComponent:[NSString stringWithFormat:@"gw-ds-%d", getpid()]];
    [files createDirectoryAtPath:home withIntermediateDirectories:YES attributes:nil error:NULL];
    NSArray *names = @[ @"Desktop", @".Trash" ];
    PASS(GWDesktopEnsureFolders(home, names) == nil, "nothing fails");
    BOOL folder = NO;
    PASS([files fileExistsAtPath:[home stringByAppendingPathComponent:@"Desktop"]
                     isDirectory:&folder] &&
             folder,
         "the Desktop folder is made");
    PASS([files fileExistsAtPath:[home stringByAppendingPathComponent:@".Trash"]
                     isDirectory:&folder] &&
             folder,
         "the Trash folder is made");
    PASS(GWDesktopEnsureFolders(home, names) == nil, "existing folders are kept");
    NSString *blocked = [home stringByAppendingPathComponent:@"Blocked"];
    [@"x" writeToFile:blocked atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    PASS([GWDesktopEnsureFolders(home, @[ @"Blocked/Desktop" ])
             isEqual:[blocked stringByAppendingPathComponent:@"Desktop"]],
         "a folder that cannot be made is named");
    [files removeItemAtPath:home error:NULL];
    END_SET("S-DESK-014 the desktop's folders are made")
  }
  return 0;
}
