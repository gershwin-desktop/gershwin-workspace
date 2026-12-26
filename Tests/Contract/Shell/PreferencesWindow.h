/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* PreferencesWindow.h - the Preferences window as a user meets it: it
 * opens from Workspace > Preferences..., chooses its pane by a toolbar
 * whose items are the panes (S-PREF-002), and Command-W closes it
 * (S-PREF-001).  Shared by Shell/t_PreferencesWindow.m and
 * Scale/t_ScaledPreferencesWindow.m, which runs it at a scale factor.
 * Clicks are real ones, sent by xdotool. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "ShellHelpers.h"
#import "WTPExpect.h"

static NSString *const PWTitle = @"Workspace Preferences";

/* The Preferences window's description, nil while it is not shown. */
static NSDictionary *PWWindow(WTPClient *c)
{
  NSArray *windows = ShWindows(c);
  NSUInteger i;

  for (i = 0; i < [windows count]; i++)
    {
      NSDictionary *w = [windows objectAtIndex: i];

      if ([[w objectForKey: WTPWindowTitle] isEqual: PWTitle]
          && [[w objectForKey: WTPWindowVisible] boolValue])
        {
          return w;
        }
    }
  return nil;
}

/* Polls for up to timeout seconds until the window is shown (or gone). */
static NSDictionary *PWWaitShown(WTPClient *c, BOOL shown, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];
  NSDictionary *w;

  do
    {
      [c waitUntilIdle: 5.0];
      w = PWWindow(c);
      if ((w != nil) == shown)
        {
          return w;
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  /* The window grows or shrinks to the pane in an animation that goes on
   * after the application is idle; the frame is read once it settles. */
  deadline = [NSDate dateWithTimeIntervalSinceNow: 5.0];
  while (w != nil && [deadline timeIntervalSinceNow] > 0)
    {
      NSDictionary *later;

      [NSThread sleepForTimeInterval: 0.3];
      later = PWWindow(c);
      if (later == nil || [[later objectForKey: WTPWindowFrame]
                            isEqual: [w objectForKey: WTPWindowFrame]])
        {
          break;
        }
      w = later;
    }
  return w;
}

/* The toolbar items of the window; empty when it has none or the
 * application cannot tell. */
static NSArray *PWItems(WTPClient *c, NSDictionary *w)
{
  id items = ShPlain([c.app toolbarItemsInWindow: [w objectForKey: WTPWindowNumber]]);

  return [items isKindOfClass: [NSArray class]] ? items : [NSArray array];
}

static NSDictionary *PWItemLabelled(NSArray *items, NSString *label)
{
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      if ([[[items objectAtIndex: i] objectForKey: WTPToolbarLabel] isEqual: label])
        {
          return [items objectAtIndex: i];
        }
    }
  return nil;
}

/* The label of the one selected item, nil unless exactly one is. */
static NSString *PWSelected(NSArray *items)
{
  NSString *found = nil;
  NSUInteger i;
  int count = 0;

  for (i = 0; i < [items count]; i++)
    {
      if ([[[items objectAtIndex: i] objectForKey: WTPToolbarSelected] boolValue])
        {
          found = [[items objectAtIndex: i] objectForKey: WTPToolbarLabel];
          count++;
        }
    }
  return count == 1 ? found : nil;
}

/* The screen in pixels, as the X server tells it. */
static NSSize PWScreenSize(void)
{
  NSArray *size = [[ShX(@"getdisplaygeometry") stringByTrimmingCharactersInSet:
                      [NSCharacterSet whitespaceAndNewlineCharacterSet]]
                    componentsSeparatedByString: @" "];

  return NSMakeSize([[size objectAtIndex: 0] doubleValue], [[size lastObject] doubleValue]);
}

/* A real click in the middle of a screen rectangle; the screen's origin is
 * at its bottom left, the X server's at its top left. */
static void PWClick(NSRect rect)
{
  ShX([NSString stringWithFormat: @"mousemove %d %d click 1", (int)NSMidX(rect),
                (int)(PWScreenSize().height - NSMidY(rect))]);
}

/* Clicks the item labelled label and polls until it is the selected one;
 * answers the window as it then is. */
static NSDictionary *PWChoose(WTPClient *c, NSDictionary *w, NSString *label)
{
  NSDictionary *item = PWItemLabelled(PWItems(c, w), label);
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 10.0];

  if (item == nil)
    {
      return w;
    }
  PWClick(NSRectFromString([item objectForKey: WTPToolbarFrame]));
  do
    {
      [c waitUntilIdle: 5.0];
      w = PWWindow(c);
      if (w != nil && [PWSelected(PWItems(c, w)) isEqual: label])
        {
          break;
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  /* The window grows or shrinks to the pane in an animation that goes on
   * after the application is idle; the frame is read once it settles. */
  deadline = [NSDate dateWithTimeIntervalSinceNow: 5.0];
  while (w != nil && [deadline timeIntervalSinceNow] > 0)
    {
      NSDictionary *later;

      [NSThread sleepForTimeInterval: 0.3];
      later = PWWindow(c);
      if (later == nil || [[later objectForKey: WTPWindowFrame]
                            isEqual: [w objectForKey: WTPWindowFrame]])
        {
          break;
        }
      w = later;
    }
  return w;
}

static void PWRun(WTPClient *client, const char *where)
{
  NSArray *panes = [NSArray arrayWithObjects: @"Editor", @"Terminal", @"Sorting Order",
                            @"Icons", @"Spring-loading", @"Hidden Files", @"Desktop",
                            @"File Operations", @"History", nil];
  NSMutableArray *labels = [NSMutableArray array];
  NSDictionary *w;
  NSArray *items;
  NSRect frame, before;
  BOOL inside = YES;
  NSUInteger i;

  [client.app performMenuItem: @"Workspace > Preferences..."];
  w = PWWaitShown(client, YES, 10.0);
  PASS(w != nil, "S-PREF-001 %s: Workspace > Preferences... opens the Preferences window", where)
  if (w == nil)
    {
      return;
    }
  frame = NSRectFromString([w objectForKey: WTPWindowFrame]);
  items = PWItems(client, w);
  for (i = 0; i < [items count]; i++)
    {
      NSDictionary *item = [items objectAtIndex: i];
      NSRect r = NSRectFromString([item objectForKey: WTPToolbarFrame]);

      [labels addObject: [item objectForKey: WTPToolbarLabel]];
      inside = inside && NSWidth(r) > 0 && NSContainsRect(NSInsetRect(frame, -1, -1), r);
    }
  WTP_PASS_FIXED([labels isEqual: panes], "Q-C-0238",
                 "S-PREF-002 %s: the window chooses its pane by a toolbar of the panes, in "
                 "order (%s)", where, WTPStr([labels description]));
  /* A screen too narrow for all of them takes the window's whole width. */
  WTP_PASS_FIXED([items count] > 0 && (inside || NSWidth(frame) >= PWScreenSize().width - 1),
                 "Q-C-0238",
                 "S-PREF-002 %s: every item shows inside the window, none in the overflow menu, "
                 "unless the window is as wide as the screen (%s)", where,
                 WTPStr(NSStringFromRect(frame)));
  WTP_PASS_FIXED(PWSelected(items) != nil, "Q-C-0238",
                 "S-PREF-002 %s: the item of the pane shown is selected", where);

  if ([items count] > 0)
    {
      /* The window starts under the menu bar (22 points, 33 pixels at 1.5),
       * so a taller pane has room to grow down from its top edge. */
      frame = NSRectFromString([w objectForKey: WTPWindowFrame]);
      frame.origin.y = PWScreenSize().height - 40 - NSHeight(frame);
      [client.app setFrame: NSStringFromRect(frame) ofWindow: [w objectForKey: WTPWindowNumber]];
      [client waitUntilIdle: 5.0];
      /* Two panes whose items show even on the narrowest screen. */
      w = PWChoose(client, w, @"Editor");
      before = NSRectFromString([w objectForKey: WTPWindowFrame]);
      w = PWChoose(client, w, @"Hidden Files");
      frame = NSRectFromString([w objectForKey: WTPWindowFrame]);
      PASS([PWSelected(PWItems(client, w)) isEqual: @"Hidden Files"],
           "S-PREF-002 %s: a click on an item shows its pane and selects it", where)
      PASS(fabs(NSMaxY(frame) - NSMaxY(before)) <= 1 && NSHeight(frame) > NSHeight(before),
           "S-PREF-001 %s: the window takes the pane's height and keeps its top edge (%s, "
           "then %s)", where, WTPStr(NSStringFromRect(before)),
           WTPStr(NSStringFromRect(frame)))
    }

  /* Command-W closes it as any window, and the menu brings it back. */
  ShX(@"key alt+w");
  PASS(PWWaitShown(client, NO, 10.0) == nil, "S-PREF-001 %s: Command-W closes the window", where)
  [client.app performMenuItem: @"Workspace > Preferences..."];
  w = PWWaitShown(client, YES, 10.0);
  PASS(w != nil && [[w objectForKey: WTPWindowKey] boolValue],
       "S-PREF-001 %s: Workspace > Preferences... opens it again, key", where)
  if (w != nil && [items count] > 0)
    {
      PASS([PWSelected(PWItems(client, w)) isEqual: @"Hidden Files"],
           "S-PREF-002 %s: it opens on the pane shown last", where)
    }
  if (w != nil)
    {
      [client.app closeWindow: [w objectForKey: WTPWindowNumber]];
    }
}
