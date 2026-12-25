/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_LookInsideFrame.m - the Look Inside window covers most of the screen
 * (S-LOOK-009): its content is 80 percent of the usable area, centered
 * across the screen, whatever it shows, even a tiny picture; it comes back
 * at the size it had, so opening it again never makes it smaller; and a size
 * the user gave it comes back, centered again.
 *
 * As measured on the old application on the 800 by 600 screen of the
 * suites: a frame 640 wide at 80 for any item, the content 411 high below
 * the menu bar and above the Dock (80 percent of 514); at a scale factor of
 * 1.5 the same 640 device pixels wide; a size set by resizing is kept and
 * the window centered again.  The frames are device pixels at any scale
 * factor, so the same numbers hold with Scale/t_ScaledLookInsideFrame.m. */

#import "ViewersCommon.h"
#import <AppKit/AppKit.h>
#import <X11/Xlib.h>

static int RootWidth, RootHeight;

/* A picture of w by h pixels of one colour. */
static NSData *Picture(int w, int h)
{
  NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                                                   pixelsWide: w
                                                                   pixelsHigh: h
                                                                bitsPerSample: 8
                                                              samplesPerPixel: 3
                                                                     hasAlpha: NO
                                                                     isPlanar: NO
                                                               colorSpaceName: NSDeviceRGBColorSpace
                                                                  bytesPerRow: w * 3
                                                                 bitsPerPixel: 24]
                            autorelease];
  unsigned char *p = [rep bitmapData];
  int i;

  for (i = 0; i < w * h; i++)
    {
      p[i * 3] = 40;
      p[i * 3 + 1] = 120;
      p[i * 3 + 2] = 200;
    }
  return [rep representationUsingType: NSPNGFileType properties: [NSDictionary dictionary]];
}

/* The shown window titled title, or nil. */
static NSNumber *FPanel(WTPClient *c, NSString *title)
{
  NSArray *all = [c.app windows];
  NSUInteger i;

  for (i = 0; i < [all count]; i++)
    {
      NSDictionary *w = [all objectAtIndex: i];

      if ([[w objectForKey: WTPWindowKind] isEqual: WTPKindOther]
          && [[w objectForKey: WTPWindowVisible] boolValue]
          && [[w objectForKey: WTPWindowTitle] isEqual: title])
        {
          return [w objectForKey: WTPWindowNumber];
        }
    }
  return nil;
}

/* Selects name in w, presses Space and answers the Look Inside window once
 * its frame has settled. */
static NSNumber *FLook(WTPClient *c, NSNumber *w, NSString *name)
{
  NSNumber *panel = nil;
  NSRect last = NSZeroRect, now;
  int tries;

  [c.app selectItems: [NSArray arrayWithObject: name] inWindow: w];
  [c waitUntilIdle: 20.0];
  [c.app typeKeys: @" " inWindow: w];
  [c waitUntilIdle: 20.0];
  for (tries = 0; tries < 50 && panel == nil; tries++)
    {
      panel = FPanel(c, name);
      if (panel == nil)
        {
          [NSThread sleepForTimeInterval: 0.1];
        }
    }
  /* The window manager may still place it. */
  for (tries = 0; tries < 20 && panel != nil; tries++)
    {
      [NSThread sleepForTimeInterval: 0.15];
      now = VFrame(c, panel);
      if (NSEqualRects(now, last))
        {
          break;
        }
      last = now;
    }
  return panel;
}

static void FUnlook(WTPClient *c, NSNumber *panel, NSString *name)
{
  if (panel != nil)
    {
      [c.app typeKeys: @" " inWindow: panel];
      [c waitUntilIdle: 20.0];
    }
  VPOLL(3.0, FPanel(c, name) == nil);
  [NSThread sleepForTimeInterval: 0.3];
}

static BOOL Near(CGFloat a, CGFloat b)
{
  return fabs(a - b) <= 1.5;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("S-LOOK-009 Look Inside covers most of the screen")
    NSString *root, *d;
    NSNumber *w, *panel;
    NSRect first, f, small;
    Display *x;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    x = XOpenDisplay(getenv("WTP_DISPLAY"));
    if (x == NULL)
      {
        SKIP("the X server of the application cannot be reached")
      }
    RootWidth = DisplayWidth(x, DefaultScreen(x));
    RootHeight = DisplayHeight(x, DefaultScreen(x));
    XCloseDisplay(x);
    [client waitUntilIdle: 20.0];
    root = VTempRoot(@"lookframe");
    d = VMkdir(root, @"d");
    [Picture(320, 240) writeToFile: [d stringByAppendingPathComponent: @"picture.png"]
                        atomically: NO];
    [Picture(8, 8) writeToFile: [d stringByAppendingPathComponent: @"tiny.png"] atomically: NO];
    VTouch(d, @"notes.txt");
    w = VOpen(client, d, YES);
    VFocus(client, w);

    panel = FLook(client, w, @"picture.png");
    PASS(panel != nil, "Space opens Look Inside on a picture")
    first = VFrame(client, panel);
    PASS(Near(NSWidth(first), floor(RootWidth * 0.8)) && Near(NSMidX(first), RootWidth / 2.0),
         "it is 80 percent of the screen wide, centered across it (%s on %dx%d)",
         WTPStr(NSStringFromRect(first)), RootWidth, RootHeight)
    /* Below the menu bar and above the Dock, which take less than a
     * quarter of the height between them. */
    PASS(NSHeight(first) >= RootHeight * 0.8 * 0.75 && NSMinY(first) >= 0
         && NSMaxY(first) <= RootHeight,
         "and most of the screen high, on the screen (%s)", WTPStr(NSStringFromRect(first)))
    FUnlook(client, panel, @"picture.png");

    panel = FLook(client, w, @"notes.txt");
    f = VFrame(client, panel);
    PASS(panel != nil && Near(NSWidth(f), NSWidth(first)) && Near(NSHeight(f), NSHeight(first)),
         "opened again, on another item, it is as large as before (%s, before %s)",
         WTPStr(NSStringFromRect(f)), WTPStr(NSStringFromRect(first)))
    FUnlook(client, panel, @"notes.txt");

    panel = FLook(client, w, @"tiny.png");
    f = VFrame(client, panel);
    PASS(panel != nil && Near(NSWidth(f), NSWidth(first)) && Near(NSHeight(f), NSHeight(first)),
         "a tiny picture does not make it smaller (%s)", WTPStr(NSStringFromRect(f)))

    /* A size the user gives it comes back, centered again. */
    /* Narrower only: at 1.5 the opening height is within a few pixels of
     * the smallest the window allows. */
    small = NSMakeRect(NSMinX(f) + 5, NSMinY(f), NSWidth(f) - 10, NSHeight(f));
    [client.app setFrame: NSStringFromRect(small) ofWindow: panel];
    [client waitUntilIdle: 20.0];
    [NSThread sleepForTimeInterval: 0.5];
    small = VFrame(client, panel);
    PASS(NSWidth(small) < NSWidth(f), "the window can be made smaller (%s)",
         WTPStr(NSStringFromRect(small)))
    FUnlook(client, panel, @"tiny.png");
    panel = FLook(client, w, @"picture.png");
    f = VFrame(client, panel);
    PASS(panel != nil && Near(NSWidth(f), NSWidth(small)) && Near(NSHeight(f), NSHeight(small))
         && Near(NSMidX(f), RootWidth / 2.0),
         "it comes back at the size the user gave it, centered (%s, given %s)",
         WTPStr(NSStringFromRect(f)), WTPStr(NSStringFromRect(small)))
    /* Back to the size it opened at, for the tests after this one. */
    [client.app setFrame: NSStringFromRect(first) ofWindow: panel];
    [client waitUntilIdle: 20.0];
    [NSThread sleepForTimeInterval: 0.3];
    FUnlook(client, panel, @"picture.png");

    VCloseAllUnder(client, root);
    VRemove(root);
  END_SET("S-LOOK-009 Look Inside covers most of the screen")

  [pool release];
  return 0;
}
