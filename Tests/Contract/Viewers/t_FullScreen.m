/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_FullScreen.m - full screen and revealing a window asked for from
 * outside (S-VIEW-335, S-VIEW-336).  Cards: Q-C-0139. */

#import "ViewersCommon.h"
#import "../DragSupport.h"

static NSSize ScreenSize(void)
{
  NSArray *size = [DGShell(@"xdotool getdisplaygeometry") componentsSeparatedByString: @" "];

  if ([size count] != 2)
    {
      return NSZeroSize;
    }
  return NSMakeSize([[size objectAtIndex: 0] intValue], [[size objectAtIndex: 1] intValue]);
}

/* Whether the frame of window n covers the whole screen. */
static BOOL CoversScreen(WTPClient *c, NSNumber *n)
{
  NSSize screen = ScreenSize();
  NSRect f = VFrame(c, n);

  return screen.width > 0 && NSWidth(f) >= screen.width - 1 && NSHeight(f) >= screen.height - 1;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("S-VIEW-335 full screen")
    NSString *root, *pa;
    NSNumber *wa;
    NSRect before, after;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = VTempRoot(@"full");
    pa = VMkdir(root, @"A");
    VTouch(pa, @"a.txt");
    wa = VOpen(client, pa, YES);
    [client.app setFrame: NSStringFromRect(NSMakeRect(120, 120, 520, 380)) ofWindow: wa];
    [client waitUntilIdle: 20.0];
    PASS(VFocus(client, wa), "the window is key")
    before = VFrame(client, wa);
    PASS(VMenu(client, @"View > Enter Full Screen"), "S-VIEW-335 View > Enter Full Screen is performed")
    PASS(VPOLL(5.0, CoversScreen(client, wa)),
         "S-VIEW-335 the window then covers the screen (%s)",
         [NSStringFromRect(VFrame(client, wa)) UTF8String])
    /* The same item, whatever it is titled now, leaves full screen. */
    if (![WTPClient succeeded: [client.app performMenuItem: @"View > Exit Full Screen"]])
      {
        VMenu(client, @"View > Enter Full Screen");
      }
    [client waitUntilIdle: 20.0];
    PASS(VPOLL(5.0, !CoversScreen(client, wa)), "S-VIEW-335 leaving gives the screen back")
    after = VFrame(client, wa);
    PASS(fabs(NSMinX(after) - NSMinX(before)) <= 2 && fabs(NSMinY(after) - NSMinY(before)) <= 2
           && fabs(NSWidth(after) - NSWidth(before)) <= 2
           && fabs(NSHeight(after) - NSHeight(before)) <= 2,
         "S-VIEW-335 and the earlier frame comes back (%s, was %s)",
         [NSStringFromRect(after) UTF8String], [NSStringFromRect(before) UTF8String])
    VClose(client, wa);
    VRemove(root);
  END_SET("S-VIEW-335 full screen")

  START_SET("S-VIEW-336 a folder asked for again brings its window")
    NSString *root, *pa, *pb;
    NSNumber *wa, *wb, *again;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = VTempRoot(@"reveal");
    pa = VMkdir(root, @"A");
    pb = VMkdir(root, @"B");
    VTouch(pa, @"a.txt");
    VTouch(pb, @"b.txt");
    wa = VOpen(client, pa, YES);
    wb = VOpen(client, pb, YES);
    PASS(VFocus(client, wb), "B is the key window")
    again = VOpen(client, pa, NO);
    PASS([again isEqual: wa], "Q-C-0139 the window of A is reused (%s, A is %s)",
         [[again description] UTF8String], [[wa description] UTF8String])
    PASS(VPOLL(5.0, VFlag(client, wa, WTPWindowKey)), "Q-C-0139 and becomes the key window")

    /* A minimized window comes back. */
    PASS(VMenu(client, @"Window > Minimize"), "the window of A is minimized")
    PASS(VPOLL(5.0, !VFlag(client, wa, WTPWindowVisible)), "and is no longer shown")
    /* The window manager finishes minimizing a moment after the
     * application counts the window hidden. */
    [NSThread sleepForTimeInterval: 1.5];
    again = VOpen(client, pa, NO);
    PASS(VPOLL(5.0, VFlag(client, wa, WTPWindowVisible) && VFlag(client, wa, WTPWindowKey)),
         "Q-C-0139 asking for A again shows its window and makes it key (window %s of %s, "
         "visible %d, key %d)", [[again description] UTF8String], [[wa description] UTF8String],
         VFlag(client, wa, WTPWindowVisible), VFlag(client, wa, WTPWindowKey))
    VClose(client, wa);
    VClose(client, wb);
    VRemove(root);
  END_SET("S-VIEW-336 a folder asked for again brings its window")

  [pool release];
  return 0;
}
