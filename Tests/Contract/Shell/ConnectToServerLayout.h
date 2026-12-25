/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* ConnectToServerLayout.h - Go > Connect to Server... opens a window of its
 * own laid out by the metrics of the classic dialogs (S-NET-207): the
 * "Server Address:" label and field with the "+" and recent servers buttons
 * beside it, the "Favorite Servers:" list below, and Remove at the left,
 * Browse and Connect (the default) at the right of the bottom.  Every frame
 * is checked to the point (1 point of slack for rounding).  Shared by
 * Shell/t_ConnectToServer.m and Scale/t_ScaledConnectToServer.m, which runs
 * it at a scale factor: the metrics are in points, so they are the same.
 * The old application shows a modal panel that does not answer the test
 * protocol: its checks are dashed hopes there. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "ShellHelpers.h"
#import "WTPExpect.h"

/* The metrics of the classic dialogs, in points (AppearanceMetrics). */
#define CSWindowMinWidth 500
#define CSTopMargin 15
#define CSSideMargin 24
#define CSBottomMargin 20
#define CSButtonHeight 20
#define CSButtonMinWidth 100
#define CSButtonSpacing 12
#define CSFieldHeight 22
#define CSLabelHeight 17
#define CSLabelGap 8
#define CSControlGap 16
#define CSGroupGap 20

/* The visible window titled title, nil when none. */
static NSDictionary *CSWindowTitled(WTPClient *client, NSString *title)
{
  NSArray *all = ShWindows(client);
  NSUInteger i;

  for (i = 0; i < [all count]; i++)
    {
      NSDictionary *w = [all objectAtIndex: i];

      if ([[w objectForKey: WTPWindowVisible] boolValue]
          && [[w objectForKey: WTPWindowTitle] isEqual: title])
        {
          return w;
        }
    }
  return nil;
}

/* The first control of kind titled title (any title when nil). */
static NSDictionary *CSControl(NSArray *controls, NSString *kind, NSString *title)
{
  NSUInteger i;

  for (i = 0; i < [controls count]; i++)
    {
      NSDictionary *c = [controls objectAtIndex: i];

      if ([[c objectForKey: WTPControlKind] isEqual: kind]
          && (title == nil || [[c objectForKey: WTPControlTitle] isEqual: title]))
        {
          return c;
        }
    }
  return nil;
}

static NSRect CSFrame(NSDictionary *control)
{
  return control != nil ? NSRectFromString([control objectForKey: WTPControlFrame]) : NSZeroRect;
}

static BOOL CSNear(CGFloat a, CGFloat b)
{
  return fabs(a - b) <= 1.0;
}

static void CSRun(WTPClient *client, const char *tag)
{
  NSDictionary *window = nil;
  NSArray *controls = nil;
  int tries;

  /* The old application does not answer while its modal panel is up. */
  ShSetReplyTimeout(client, 3.0);
  NS_DURING
    {
      [client.app performMenuItem: @"Go > Connect to Server..."];
      for (tries = 0; tries < 30 && window == nil; tries++)
        {
          [NSThread sleepForTimeInterval: 0.2];
          window = CSWindowTitled(client, @"Connect to Server");
        }
      if (window != nil)
        {
          controls = WTPPlain([client.app controlsInWindow:
                                            [window objectForKey: WTPWindowNumber]]);
        }
    }
  NS_HANDLER
    {
    }
  NS_ENDHANDLER
  ShSetReplyTimeout(client, 30.0);

  WTP_PASS_FIXED(window != nil && ![[window objectForKey: WTPWindowModal] boolValue],
                 "S-NET-207", "%s: Connect to Server opens a window of its own, not a modal panel",
                 tag);
  {
    NSRect content = CSFrame(CSControl(controls, @"content", nil));
    NSRect label = CSFrame(CSControl(controls, @"label", @"Server Address:"));
    NSRect field = CSFrame(CSControl(controls, @"textField", nil));
    NSRect plus = CSFrame(CSControl(controls, @"button", @"+"));
    NSRect recent = CSFrame(CSControl(controls, @"popUpButton", nil));
    NSRect favorites = CSFrame(CSControl(controls, @"label", @"Favorite Servers:"));
    NSRect list = CSFrame(CSControl(controls, @"table", nil));
    NSDictionary *removeButton = CSControl(controls, @"button", @"Remove");
    NSDictionary *browseButton = CSControl(controls, @"button", @"Browse");
    NSDictionary *connectButton = CSControl(controls, @"button", @"Connect");
    NSRect removeFrame = CSFrame(removeButton);
    NSRect browse = CSFrame(browseButton);
    NSRect connect = CSFrame(connectButton);
    CGFloat width = NSWidth(content);
    CGFloat height = NSHeight(content);

    WTP_PASS_FIXED(width >= CSWindowMinWidth - 1, "S-NET-207",
                   "%s: the window is at least %d wide (%g)", tag, CSWindowMinWidth, width);
    WTP_PASS_FIXED(!NSIsEmptyRect(label) && CSNear(NSMinX(label), CSSideMargin)
                   && CSNear(NSMinY(label), CSTopMargin) && CSNear(NSHeight(label), CSLabelHeight),
                   "S-NET-207", "%s: \"Server Address:\" is at the top left margins (%s)", tag,
                   WTPStr(NSStringFromRect(label)));
    WTP_PASS_FIXED(!NSIsEmptyRect(field) && CSNear(NSMinX(field), CSSideMargin)
                   && CSNear(NSMinY(field), NSMaxY(label) + CSLabelGap)
                   && CSNear(NSHeight(field), CSFieldHeight),
                   "S-NET-207", "%s: the address field is under its label, %d high (%s)", tag,
                   CSFieldHeight, WTPStr(NSStringFromRect(field)));
    WTP_PASS_FIXED(!NSIsEmptyRect(plus) && !NSIsEmptyRect(recent)
                   && CSNear(NSMinX(plus), NSMaxX(field) + CSButtonSpacing)
                   && CSNear(NSMinX(recent), NSMaxX(plus) + CSLabelGap)
                   && CSNear(NSMaxX(recent), width - CSSideMargin)
                   && CSNear(NSMinY(plus), NSMinY(field)) && CSNear(NSMinY(recent), NSMinY(field))
                   && CSNear(NSHeight(plus), CSFieldHeight)
                   && CSNear(NSHeight(recent), CSFieldHeight),
                   "S-NET-207", "%s: + and the recent servers sit beside the field, up to the "
                   "right margin (%s, %s)", tag, WTPStr(NSStringFromRect(plus)),
                   WTPStr(NSStringFromRect(recent)));
    WTP_PASS_FIXED(!NSIsEmptyRect(favorites) && CSNear(NSMinX(favorites), CSSideMargin)
                   && CSNear(NSMinY(favorites), NSMaxY(field) + CSControlGap),
                   "S-NET-207", "%s: \"Favorite Servers:\" follows a control gap below (%s)", tag,
                   WTPStr(NSStringFromRect(favorites)));
    WTP_PASS_FIXED(!NSIsEmptyRect(list) && CSNear(NSMinX(list), CSSideMargin)
                   && CSNear(NSMaxX(list), width - CSSideMargin)
                   && CSNear(NSMinY(list), NSMaxY(favorites) + CSLabelGap),
                   "S-NET-207", "%s: the favorites list spans the margins under its label (%s)",
                   tag, WTPStr(NSStringFromRect(list)));
    WTP_PASS_FIXED(removeButton != nil && browseButton != nil && connectButton != nil
                   && CSNear(NSHeight(removeFrame), CSButtonHeight)
                   && CSNear(NSHeight(browse), CSButtonHeight)
                   && CSNear(NSHeight(connect), CSButtonHeight)
                   && NSWidth(removeFrame) >= CSButtonMinWidth - 1
                   && NSWidth(browse) >= CSButtonMinWidth - 1
                   && NSWidth(connect) >= CSButtonMinWidth - 1,
                   "S-NET-207", "%s: the buttons are %d high and at least %d wide", tag,
                   CSButtonHeight, CSButtonMinWidth);
    WTP_PASS_FIXED(connectButton != nil && CSNear(NSMaxX(connect), width - CSSideMargin)
                   && CSNear(NSMaxY(connect), height - CSBottomMargin)
                   && [[connectButton objectForKey: WTPControlDefault] boolValue],
                   "S-NET-207", "%s: Connect is the default button, at the bottom right (%s)", tag,
                   WTPStr(NSStringFromRect(connect)));
    WTP_PASS_FIXED(browseButton != nil && CSNear(NSMaxX(browse) + CSButtonSpacing, NSMinX(connect))
                   && CSNear(NSMinY(browse), NSMinY(connect)),
                   "S-NET-207", "%s: Browse is left of Connect, a button spacing apart (%s)", tag,
                   WTPStr(NSStringFromRect(browse)));
    WTP_PASS_FIXED(removeButton != nil && CSNear(NSMinX(removeFrame), CSSideMargin)
                   && CSNear(NSMinY(removeFrame), NSMinY(connect))
                   && ![[removeButton objectForKey: WTPControlEnabled] boolValue],
                   "S-NET-207", "%s: Remove is at the bottom left, off with no favorite chosen (%s)",
                   tag, WTPStr(NSStringFromRect(removeFrame)));
    WTP_PASS_FIXED(!NSIsEmptyRect(list) && CSNear(NSMinY(connect), NSMaxY(list) + CSGroupGap),
                   "S-NET-207", "%s: a group gap parts the list from the buttons", tag);
  }

  /* Escape closes it, as Cancel would. */
  ShX(@"key Escape");
  [NSThread sleepForTimeInterval: 1.0];
  [client waitUntilIdle: 10.0];
  WTP_PASS_FIXED(window != nil && CSWindowTitled(client, @"Connect to Server") == nil,
                 "S-NET-207", "%s: Escape closes the window", tag);
}
