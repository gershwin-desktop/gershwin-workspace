/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_DockScreenShrink.m - when the root window becomes smaller than the
 * screen it was (xrandr --fb, as a virtual machine's window or a smaller
 * mode does, also while the output still shows the old size), the Dock
 * and the desktop move into what is left of the root, so the Dock is not
 * lost below the bottom edge (S-DOCK-002, S-DESK-001).  The old
 * application does so.  The root is put back to its size afterwards. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "ShellHelpers.h"

/* The frame of the visible top-level window named name, in root
 * coordinates; NSZeroRect when there is none. */
static NSRect WindowNamed(NSString *name)
{
  NSString *script = [NSString stringWithFormat:
    @"for w in $(DISPLAY=%@ xdotool search --onlyvisible --name '^%@$'); do "
    @"DISPLAY=%@ xwininfo -id $w | awk '/Absolute upper-left X/ {x=$4} "
    @"/Absolute upper-left Y/ {y=$4} /Width:/ {w=$2} /Height:/ {h=$2} "
    @"END {print x, y, w, h}'; break; done", ShDisplay(), name, ShDisplay()];
  NSArray *v = [[ShSh(script, NULL) stringByTrimmingCharactersInSet:
    [NSCharacterSet whitespaceAndNewlineCharacterSet]] componentsSeparatedByString: @" "];

  if ([v count] != 4)
    {
      return NSZeroRect;
    }
  return NSMakeRect([[v objectAtIndex: 0] doubleValue], [[v objectAtIndex: 1] doubleValue],
                    [[v objectAtIndex: 2] doubleValue], [[v objectAtIndex: 3] doubleValue]);
}

/* The root window's size, "WxH". */
static NSString *RootSize(void)
{
  return [ShSh([NSString stringWithFormat:
    @"DISPLAY=%@ xwininfo -root | awk '/Width:/ {w=$2} /Height:/ {h=$2} END {print w \"x\" h}'",
    ShDisplay()], NULL) stringByTrimmingCharactersInSet:
      [NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static BOOL Inside(NSRect r, NSSize root)
{
  return !NSIsEmptyRect(r) && NSMinX(r) >= 0 && NSMinY(r) >= 0
    && NSMaxX(r) <= root.width && NSMaxY(r) <= root.height;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client = [WTPClient connectWithTimeout: 5.0];
  NSString *before = nil;
  NSString *output = nil;
  NSSize small = NSMakeSize(640, 480);

  START_SET("S-DOCK-002 the Dock stays on a root that became smaller")
    NSRect dock = NSZeroRect, desktop = NSZeroRect;
    NSDate *deadline;
    int status = 1;

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    ShSh(@"command -v xrandr && command -v xwininfo && command -v xdotool", &status);
    if (status != 0)
      {
        SKIP("xrandr, xwininfo or xdotool is missing")
      }
    [client waitUntilIdle: 20.0];
    before = [RootSize() retain];
    output = [[ShSh([NSString stringWithFormat:
      @"DISPLAY=%@ xrandr --current | awk '$2 == \"connected\" {print $1; exit}'", ShDisplay()],
      NULL) stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]]
      retain];
    ShSh([NSString stringWithFormat: @"DISPLAY=%@ xrandr --fb %dx%d",
                   ShDisplay(), (int)small.width, (int)small.height], NULL);
    if (![RootSize() isEqual: [NSString stringWithFormat: @"%dx%d",
                                        (int)small.width, (int)small.height]])
      {
        SKIP("the X server does not let the root window shrink")
      }
    /* The desktop waits for the screen to settle before it follows. */
    deadline = [NSDate dateWithTimeIntervalSinceNow: 8.0];
    do
      {
        [NSThread sleepForTimeInterval: 0.25];
        dock = WindowNamed(@"Dock");
        desktop = WindowNamed(@"Desktop");
      }
    while ((!Inside(dock, small) || !Inside(desktop, small))
           && [deadline timeIntervalSinceNow] > 0);
    PASS(Inside(dock, small),
         "the Dock moves into the smaller root (%s on %dx%d)",
         [NSStringFromRect(dock) UTF8String], (int)small.width, (int)small.height);
    PASS(NSMaxY(dock) == small.height,
         "and sits on its bottom edge (%s)", [NSStringFromRect(dock) UTF8String]);
    PASS(Inside(desktop, small) && NSWidth(desktop) == small.width
         && NSHeight(desktop) == small.height,
         "the desktop covers the smaller root (%s)", [NSStringFromRect(desktop) UTF8String]);
  END_SET("S-DOCK-002 the Dock stays on a root that became smaller")

  if (before != nil && [before length] > 0)
    {
      ShSh([NSString stringWithFormat: @"DISPLAY=%@ xrandr --fb %@", ShDisplay(), before], NULL);
      if ([output length] > 0)
        {
          ShSh([NSString stringWithFormat: @"DISPLAY=%@ xrandr --output %@ --mode %@",
                         ShDisplay(), output, before], NULL);
        }
      [NSThread sleepForTimeInterval: 1.0];
    }
  [before release];
  [output release];
  [pool release];
  return 0;
}
