/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* PreferencesPanes.h - reaching a pane of the Preferences window and its
 * controls: panes are chosen by the toolbar (PreferencesWindow.h).  The old
 * application chooses them by a pop-up and does not report its controls
 * (-controlsInWindow:), so its panes cannot be reached or read and the
 * checks of what a pane shows are dashed hopes there. */

#import "PreferencesWindow.h"

/* The shown controls of a window, WTPControl* dictionaries; empty from an
 * application that does not report them. */
static NSArray *PPControls(WTPClient *c, NSDictionary *w)
{
  id controls = nil;

  NS_DURING
    controls = ShPlain([c.app controlsInWindow: [w objectForKey: WTPWindowNumber]]);
  NS_HANDLER
  NS_ENDHANDLER

  return [controls isKindOfClass: [NSArray class]] ? controls : [NSArray array];
}

/* The controls of one kind, in view order. */
static NSArray *PPControlsOfKind(WTPClient *c, NSDictionary *w, NSString *kind)
{
  NSArray *all = PPControls(c, w);
  NSMutableArray *found = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [all count]; i++)
    {
      if ([[[all objectAtIndex: i] objectForKey: WTPControlKind] isEqual: kind])
        {
          [found addObject: [all objectAtIndex: i]];
        }
    }
  return found;
}

/* The first control of a kind with a title, nil when there is none. */
static NSDictionary *PPControlTitled(WTPClient *c, NSDictionary *w, NSString *kind,
                                     NSString *title)
{
  NSArray *all = PPControlsOfKind(c, w, kind);
  NSUInteger i;

  for (i = 0; i < [all count]; i++)
    {
      if ([[[all objectAtIndex: i] objectForKey: WTPControlTitle] isEqual: title])
        {
          return [all objectAtIndex: i];
        }
    }
  return nil;
}

/* The X server's point (from the top left of the screen) of the middle of
 * a control, whose frame is in the window's content view from its top
 * left.  The content view sits at the bottom of the content rectangle,
 * which also holds the toolbar. */
static NSPoint PPXPoint(WTPClient *c, NSDictionary *w, NSDictionary *control)
{
  NSRect content = NSRectFromString([w objectForKey: WTPWindowContentRect]);
  NSArray *all = PPControls(c, w);
  NSRect view = [all count] > 0
    ? NSRectFromString([[all objectAtIndex: 0] objectForKey: WTPControlFrame]) : content;
  NSRect f = NSRectFromString([control objectForKey: WTPControlFrame]);

  return NSMakePoint(NSMinX(content) + NSMidX(f),
                     PWScreenSize().height - (NSMinY(content) + NSHeight(view)) + NSMidY(f));
}

/* A real click in the middle of a control. */
static void PPClickControl(WTPClient *c, NSDictionary *w, NSDictionary *control)
{
  NSPoint p = PPXPoint(c, w, control);

  ShX([NSString stringWithFormat: @"mousemove %d %d click 1", (int)p.x, (int)p.y]);
}

/* Opens the Preferences window, under the menu bar so a tall pane fits. */
static NSDictionary *PPOpen(WTPClient *c)
{
  NSDictionary *w;
  NSRect frame;

  [c.app performMenuItem: @"Workspace > Preferences..."];
  w = PWWaitShown(c, YES, 10.0);
  if (w == nil)
    {
      return nil;
    }
  frame = NSRectFromString([w objectForKey: WTPWindowFrame]);
  frame.origin.x = 20;
  frame.origin.y = PWScreenSize().height - 40 - NSHeight(frame);
  [c.app setFrame: NSStringFromRect(frame) ofWindow: [w objectForKey: WTPWindowNumber]];
  [c waitUntilIdle: 5.0];
  return PWWindow(c);
}
