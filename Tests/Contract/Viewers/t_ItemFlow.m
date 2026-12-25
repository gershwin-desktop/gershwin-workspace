/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_ItemFlow.m - a browsing window in Item Flow view: the carousel and the
 * list below it share one selection, a click turns the carousel, a double
 * click opens the item in front, and the divider between the pane and the
 * list is dragged with the real pointer, held within its limits and kept
 * for the folder's window (S-VIEW-344, S-VIEW-380, S-VIEW-381).
 * Cards: Q-C-0108.  Builds of either application without Item Flow cannot
 * choose the view, and the test then has nothing to check. */

#import "ViewersCommon.h"
#import "DragSupport.h"

/* The scale factor the application was started with; Scale/ sets it. */
#ifndef IF_SCALE
#define IF_SCALE 1.0
#endif

/* Points of the application, pixels of the pointer and the frames. */
#define IF_PX(points) ((points) * IF_SCALE)

static NSRect IFFlow(WTPClient *c, NSNumber *w)
{
  NSString *f = [VWin(c, w) objectForKey: WTPWindowFlowFrame];

  return f != nil ? NSRectFromString(f) : NSZeroRect;
}

static NSString *IFFront(WTPClient *c, NSNumber *w)
{
  return [VWin(c, w) objectForKey: WTPWindowFlowFront];
}

static NSString *IFOnlySelected(WTPClient *c, NSNumber *w)
{
  NSArray *s = [VWin(c, w) objectForKey: WTPWindowSelectedPaths];

  return [s count] == 1 ? [[s objectAtIndex: 0] lastPathComponent] : nil;
}

/* A point of the carousel itself, above the name, kind and scroller the
 * pane shows under it (62 points), at a share of its width. */
static NSPoint IFCarouselPoint(NSRect flow, CGFloat share)
{
  CGFloat strip = IF_PX(62);

  return NSMakePoint(NSMinX(flow) + NSWidth(flow) * share,
                     NSMinY(flow) + strip + (NSHeight(flow) - strip) / 2);
}

static void IFClick(NSPoint p, int clicks)
{
  NSPoint r = DGRootPoint(p);

  DGXdo([NSString stringWithFormat: @"mousemove %d %d sleep 0.3 click --repeat %d --delay 80 1"
                                    " sleep 0.3 mousemove %d %d",
                                   (int)r.x, (int)r.y, clicks, (int)r.x, (int)r.y + 400]);
}

/* Drags the divider, the pane's bottom edge, by dy pixels (down is
 * negative, as screen y grows upwards). */
static void IFDragDivider(WTPClient *c, NSNumber *w, CGFloat dy)
{
  NSRect flow = IFFlow(c, w);
  NSPoint from = NSMakePoint(NSMidX(flow), NSMinY(flow) + IF_PX(2));

  DGPressAndMove(from, NSMakePoint(from.x, from.y + dy));
  DGRelease();
  [c waitUntilIdle: 20.0];
}

/* Turns the path bar and the status bar back on if they were on: the
 * setting is the application's, and the tests after this one expect it. */
static void IFRestoreBars(WTPClient *c, BOOL pathBar, BOOL statusBar)
{
  if (pathBar)
    {
      VMenu(c, @"View > Show Path Bar");
    }
  if (statusBar)
    {
      VMenu(c, @"View > Show Status Bar");
    }
}

static BOOL IFNear(CGFloat a, CGFloat b, CGFloat slack)
{
  return fabs(a - b) <= slack;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Viewers: Item Flow")
    NSString *root, *d;
    NSNumber *w;
    NSArray *names = [NSArray arrayWithObjects: @"alpha.txt", @"beta.txt", @"delta.txt",
                                                @"gamma.txt", @"theta.txt", @"zeta.txt", nil];
    NSArray *order;
    NSDictionary *a;
    NSRect flow, before;
    NSUInteger i, g;
    NSString *frame;
    BOOL pathBar, statusBar;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    if ([DGShell(@"command -v xdotool") length] == 0)
      {
        SKIP("xdotool is not installed")
      }
    [client waitUntilIdle: 20.0];
    root = VTempRoot(@"itemflow");
    d = VMkdir(root, @"d");
    for (i = 0; i < [names count]; i++)
      {
        VTouch(d, [names objectAtIndex: i]);
      }
    VMkdir(d, @"sub");

    w = VOpen(client, d, YES);
    /* Without the path bar and the status bar, and as tall as the screen allows, so that at the Scale suite's 1.5 the
     * pane still has room between its minimum and the list's. */
    pathBar = VMenuState(client, @"View > Show Path Bar") == VStateOn;
    statusBar = VMenuState(client, @"View > Show Status Bar") == VStateOn;
    if (pathBar)
      {
        VMenu(client, @"View > Show Path Bar");
      }
    if (statusBar)
      {
        VMenu(client, @"View > Show Status Bar");
      }
    frame = NSStringFromRect(NSMakeRect(30, 20, 740, 540));
    [client.app setFrame: frame ofWindow: w];
    [client waitUntilIdle: 20.0];
    /* What the screen left of it. */
    frame = NSStringFromRect(VFrame(client, w));
    a = [client.app setViewType: WTPViewTypeFlow ofWindow: w];
    [client waitUntilIdle: 20.0];
    if (![WTPClient succeeded: a])
      {
        IFRestoreBars(client, pathBar, statusBar);
        VClose(client, w);
        VRemove(root);
        SKIP("this build has no Item Flow view")
      }
    VFocus(client, w);
    flow = IFFlow(client, w);
    WTP_PASS_FIXED(!NSIsEmptyRect(flow), "S-VIEW-344",
                   "the window reports its Item Flow pane (%s)", [NSStringFromRect(flow) UTF8String]);
    if (NSIsEmptyRect(flow))
      {
        IFRestoreBars(client, pathBar, statusBar);
        VClose(client, w);
        VRemove(root);
        SKIP("the pane cannot be measured")
      }
    order = [client itemNamesInWindow: w];
    g = [order indexOfObject: @"gamma.txt"];
    PASS(g != NSNotFound && g > 0 && g + 1 < [order count], "the list shows the items (%s)",
         [[order description] UTF8String])

    /* S-VIEW-380: the pane lies over the list, from its left edge. */
    {
      NSRect row = NSRectFromString([[client itemNamed: [order objectAtIndex: 0] inWindow: w]
                                      objectForKey: WTPItemFrame]);

      PASS(NSMaxY(row) <= NSMinY(flow) + 1, "S-VIEW-380 the list lies below the pane")
      PASS(IFNear(NSMinX(row), NSMinX(flow), 1), "S-VIEW-380 the pane starts where the list does")
    }

    /* Q-C-0108: the carousel follows the list's selection. */
    [client.app selectItems: [NSArray arrayWithObject: @"gamma.txt"] inWindow: w];
    [client waitUntilIdle: 20.0];
    PASS(VPOLL(5.0, [[IFFront(client, w) lastPathComponent] isEqualToString: @"gamma.txt"]),
         "Q-C-0108 the item selected in the list is in front of the carousel")
    [client.app typeKeys: @"{down}" inWindow: w];
    [client waitUntilIdle: 20.0];
    PASS(VPOLL(5.0, [[IFFront(client, w) lastPathComponent]
                      isEqualToString: [order objectAtIndex: g + 1]]),
         "Q-C-0108 a key that moves the list's selection turns the carousel")

    /* A click to either side turns the carousel, and the list follows. */
    IFClick(IFCarouselPoint(flow, 0.15), 1);
    [client waitUntilIdle: 20.0];
    PASS(VPOLL(5.0, [IFOnlySelected(client, w) isEqualToString: @"gamma.txt"]),
         "Q-C-0108 a click on the left of the carousel turns it back and selects that item")
    IFClick(IFCarouselPoint(flow, 0.85), 1);
    [client waitUntilIdle: 20.0];
    PASS(VPOLL(5.0, [IFOnlySelected(client, w) isEqualToString: [order objectAtIndex: g + 1]]),
         "Q-C-0108 a click on the right turns it on")
    IFClick(IFCarouselPoint(flow, 0.5), 1);
    [client waitUntilIdle: 20.0];
    PASS([IFOnlySelected(client, w) isEqualToString: [order objectAtIndex: g + 1]],
         "Q-C-0108 a single click on the front item leaves it in front")

    /* S-VIEW-381: the divider, dragged with the real pointer, first to the
     * top, where the pane keeps its minimum. */
    flow = IFFlow(client, w);
    IFDragDivider(client, w, NSHeight(flow));
    before = IFFlow(client, w);
    PASS(IFNear(NSHeight(before), IF_PX(90), IF_PX(2)) && IFNear(NSMaxY(before), NSMaxY(flow), 1),
         "S-VIEW-381 dragged to the top the pane keeps its minimum of 90 points (%g)",
         NSHeight(before))
    IFDragDivider(client, w, -IF_PX(40));
    flow = IFFlow(client, w);
    PASS(IFNear(NSHeight(flow), NSHeight(before) + IF_PX(40), IF_PX(2)) &&
         IFNear(NSMaxY(flow), NSMaxY(before), 1),
         "S-VIEW-381 dragging the divider down makes the pane taller by as much (%g -> %g)",
         NSHeight(before), NSHeight(flow))
    {
      NSRect row = NSRectFromString([[client itemNamed: [order objectAtIndex: 0] inWindow: w]
                                      objectForKey: WTPItemFrame]);

      PASS(NSMaxY(row) <= NSMinY(flow) + 1, "S-VIEW-381 and the list below it moves down")
    }
    IFDragDivider(client, w, -IF_PX(1000));
    flow = IFFlow(client, w);
    {
      NSDictionary *first = [client itemNamed: [order objectAtIndex: 0] inWindow: w];

      PASS(NSHeight(flow) > NSHeight(before) + IF_PX(40)
           && [[first objectForKey: WTPItemVisible] boolValue],
           "S-VIEW-381 dragged to the bottom the list keeps room for its rows (%g)",
           NSHeight(flow))
    }
    {
      CGFloat target = NSHeight(before) + IF_PX(60);

      IFDragDivider(client, w, NSHeight(flow) - target);
      before = IFFlow(client, w);
      PASS(IFNear(NSHeight(before), target, IF_PX(2)),
           "S-VIEW-381 the divider can be dragged back up (%g, wanted %g)", NSHeight(before), target)
    }

    /* S-VIEW-380: the pane keeps its share of the area as the window is
     * resized. */
    {
      NSRect shorter = NSRectFromString(frame);

      shorter.origin.y += IF_PX(40);
      shorter.size.height -= IF_PX(40);
      [client.app setFrame: NSStringFromRect(shorter) ofWindow: w];
    }
    [client waitUntilIdle: 20.0];
    flow = IFFlow(client, w);
    PASS(NSHeight(flow) < NSHeight(before) - IF_PX(40) * 0.2 &&
         NSHeight(flow) > NSHeight(before) - IF_PX(40) * 0.9,
         "S-VIEW-380 a shorter window takes the pane its share of the height (%g -> %g, %s)",
         NSHeight(before), NSHeight(flow), [NSStringFromRect(VFrame(client, w)) UTF8String])
    [client.app setFrame: frame ofWindow: w];
    [client waitUntilIdle: 20.0];
    flow = IFFlow(client, w);
    PASS(IFNear(NSHeight(flow), NSHeight(before), 1),
         "S-VIEW-380 and gives back the height it had at the window's old size")

    /* S-VIEW-381: kept for the folder's window. */
    VClose(client, w);
    w = VOpen(client, d, YES);
    [client.app setFrame: frame ofWindow: w];
    [client waitUntilIdle: 20.0];
    PASS([VProp(client, w, WTPWindowViewType) isEqualToString: WTPViewTypeFlow],
         "the folder opens in Item Flow again")
    flow = IFFlow(client, w);
    PASS(IFNear(NSHeight(flow), NSHeight(before), 1),
         "S-VIEW-381 with the divider where it was left (%g, was %g)", NSHeight(flow),
         NSHeight(before))

    /* Q-C-0108: a double click opens the item in front. */
    VFocus(client, w);
    [client.app selectItems: [NSArray arrayWithObject: @"sub"] inWindow: w];
    [client waitUntilIdle: 20.0];
    PASS(VPOLL(5.0, [[IFFront(client, w) lastPathComponent] isEqualToString: @"sub"]),
         "the folder is in front")
    [NSThread sleepForTimeInterval: 1.0]; /* the carousel has turned */
    IFClick(IFCarouselPoint(flow, 0.5), 2);
    [client waitUntilIdle: 20.0];
    PASS(VPOLL(5.0, [VCanon(VProp(client, w, WTPWindowPath))
                      isEqualToString: VCanon([d stringByAppendingPathComponent: @"sub"])]),
         "Q-C-0108 a double click on the front item opens it, here in the window")

    IFRestoreBars(client, pathBar, statusBar);
    VClose(client, w);
    VCloseAllUnder(client, root);
    VRemove(root);
  END_SET("Viewers: Item Flow")

  [pool release];
  return 0;
}
