/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* SearchBarLayout.h - the search bar of a folder window at several window
 * widths (S-SRCH-017): the "Search:" label, the scope and match controls,
 * the count, Stop, Save and the add button never overlap one another or
 * the list below, sit in the classic order and share one centre line.  A
 * narrow window first loses the count, then clips the bar at its right
 * edge.  Shared by Viewers/t_SearchBarLayout.m and
 * Scale/t_ScaledSearchBarLayout.m, which runs it at a scale factor: frames
 * are in points, the centre line is checked to the device pixel.
 * The old application does not report its controls (-controlsInWindow:)
 * and its buttons overlap the scope control in a narrow window, so the
 * checks are dashed hopes there. */

#import "ViewersCommon.h"

/* The control of kind whose title is title (any title when nil). */
static NSDictionary *SBControl(NSArray *controls, NSString *kind, NSString *title)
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

static NSRect SBFrame(NSDictionary *control)
{
  return control != nil ? NSRectFromString([control objectForKey: WTPControlFrame]) : NSZeroRect;
}

static BOOL SBOverlap(NSRect a, NSRect b)
{
  return NSMinX(a) < NSMaxX(b) && NSMinX(b) < NSMaxX(a)
    && NSMinY(a) < NSMaxY(b) && NSMinY(b) < NSMaxY(a);
}

/* The widgets of the bar's scope line, left to right: the label, the two
 * segmented controls, the count when shown, Stop, Save and the add button.
 * Those on the label's line, right of its left edge. */
static NSArray *SBLine(NSArray *controls)
{
  NSDictionary *label = SBControl(controls, @"label", @"Search:");
  NSRect l = SBFrame(label);
  NSMutableArray *line = [NSMutableArray array];
  NSUInteger i;

  if (label == nil)
    {
      return line;
    }
  for (i = 0; i < [controls count]; i++)
    {
      NSDictionary *c = [controls objectAtIndex: i];
      NSString *kind = [c objectForKey: WTPControlKind];
      NSRect f = SBFrame(c);

      if (([kind isEqual: @"label"] || [kind isEqual: @"button"]
           || [kind isEqual: @"segmentedControl"])
          && NSMinX(f) >= NSMinX(l) && fabs(NSMidY(f) - NSMidY(l)) < NSHeight(l))
        {
          [line addObject: c];
        }
    }
  [line sortUsingComparator: ^NSComparisonResult(id a, id b) {
    CGFloat xa = NSMinX(SBFrame(a)), xb = NSMinX(SBFrame(b));
    return xa < xb ? NSOrderedAscending : xa > xb ? NSOrderedDescending : NSOrderedSame;
  }];
  return line;
}

/* The group at the right keeps to the right edge while it fits; then it
 * stays one group gap after the match control and the edge clips it,
 * after the count has given way. */
static BOOL SBRightGroupPlaced(NSArray *line, NSRect content)
{
  NSRect add, stop, match;

  if ([line count] < 6)
    {
      return NO;
    }
  add = SBFrame([line lastObject]);
  stop = SBFrame([line objectAtIndex: [line count] - 3]);
  match = SBFrame([line objectAtIndex: 2]);
  return fabs(NSWidth(content) - NSMaxX(add) - 8) <= 1
    || (fabs(NSMinX(stop) - NSMaxX(match) - 16) <= 1 && [line count] == 6);
}

/* The top of the list's first row, in points from the top of the content
 * view, which is height points tall and sits at the window's bottom under
 * the toolbar.  Item frames are on the screen, y up, in pixels. */
static CGFloat SBFirstRowTop(WTPClient *c, NSNumber *w, CGFloat height, CGFloat scale)
{
  NSArray *items = [c.app itemsInWindow: w];
  NSRect window = VContent(c, w);
  CGFloat top = -1;
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      NSRect f = NSRectFromString([[items objectAtIndex: i] objectForKey: WTPItemFrame]);
      CGFloat y = (NSMinY(window) + height * scale - NSMaxY(f)) / scale;

      top = top < 0 ? y : MIN(top, y);
    }
  return top;
}

/* Sets the window's width and answers the bar's scope line once it is
 * laid out for it; the content view's frame comes back in content. */
static NSArray *SBResize(WTPClient *c, NSNumber *w, CGFloat width, NSRect *content)
{
  NSArray *controls = nil;
  NSArray *line;
  NSRect frame = VFrame(c, w);
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 5.0];

  frame.size.width = width;
  [c.app setFrame: NSStringFromRect(frame) ofWindow: w];
  [c waitUntilIdle: 20.0];
  /* The window lays itself out when the window manager confirms the new
   * size, a moment after the frame is set. */
  do
    {
      [NSThread sleepForTimeInterval: 0.2];
      NS_DURING
        controls = WTPPlain([c.app controlsInWindow: w]);
      NS_HANDLER
      NS_ENDHANDLER
      line = SBLine(controls);
      *content = SBFrame([controls count] > 0 ? [controls objectAtIndex: 0] : nil);
    }
  while (!SBRightGroupPlaced(line, *content) && [deadline timeIntervalSinceNow] > 0);
  return line;
}

/* What a widget of the line is called in the checks. */
static NSString *SBName(NSDictionary *control)
{
  NSString *kind = [control objectForKey: WTPControlKind];
  NSString *title = [control objectForKey: WTPControlTitle];

  if ([kind isEqual: @"label"] && ![title isEqual: @"Search:"])
    {
      return @"count";
    }
  return title;
}

static void SBCheckWidth(WTPClient *c, NSNumber *w, CGFloat width)
{
  NSRect content = NSZeroRect;
  NSArray *line = SBResize(c, w, width, &content);
  NSMutableArray *titles = [NSMutableArray array];
  NSString *order;
  CGFloat scale, lineBottom = 0, rowTop;
  BOOL apart = YES, centred = YES;
  NSUInteger i, j;

  /* Device pixels per point: the window's width on screen over the
   * content's width in points. */
  scale = NSWidth(content) > 0 ? round(2 * NSWidth(VFrame(c, w)) / NSWidth(content)) / 2 : 1;
  for (i = 0; i < [line count]; i++)
    {
      NSDictionary *a = [line objectAtIndex: i];

      [titles addObject: [[a objectForKey: WTPControlKind] isEqual: @"segmentedControl"]
                         ? @"segments" : SBName(a)];
      lineBottom = MAX(lineBottom, NSMaxY(SBFrame(a)));
      for (j = i + 1; j < [line count]; j++)
        {
          if (SBOverlap(SBFrame(a), SBFrame([line objectAtIndex: j])))
            {
              apart = NO;
            }
        }
      if (fabs(NSMidY(SBFrame(a)) - NSMidY(SBFrame([line objectAtIndex: 0]))) * scale > 1.0)
        {
          centred = NO;
        }
    }
  rowTop = SBFirstRowTop(c, w, NSHeight(content), scale);
  order = [titles componentsJoinedByString: @","];
  WTP_PASS_FIXED([order isEqual: @"Search:,segments,segments,count,Stop,Save,+"]
                 || [order isEqual: @"Search:,segments,segments,Stop,Save,+"],
                 "S-SRCH-017", "at %g px the bar holds the label, scope, match, count, Stop, Save "
                 "and add, in that order (%s)", width, [order UTF8String]);
  WTP_PASS_FIXED([line count] >= 6 && apart, "S-SRCH-017",
                 "at %g px no two widgets of the bar overlap (%s)", width, WTPStr(line));
  WTP_PASS_FIXED([line count] >= 6 && centred, "S-SRCH-017",
                 "at %g px the widgets share one centre line within a pixel at scale %g",
                 width, scale);
  /* The column header, a line of at least 16 points, lies between. */
  WTP_PASS_FIXED([line count] >= 6 && rowTop >= lineBottom + 16, "S-SRCH-017",
                 "at %g px the list's header and rows start under the bar (first row at %g, "
                 "bar to %g)", width, rowTop, lineBottom);
  WTP_PASS_FIXED(SBRightGroupPlaced(line, content), "S-SRCH-017",
                 "at %g px Stop, Save and add end one margin from the right edge, or follow "
                 "the match control without the count (%s in %s)", width, WTPStr(line),
                 [NSStringFromRect(content) UTF8String]);
}

/* Narrows the window step by step, as a drag does: no widget moves right
 * or comes back after it went, and the count goes at most once. */
static void SBStepped(WTPClient *c, NSNumber *w, CGFloat from, CGFloat to)
{
  NSMutableDictionary *was = [NSMutableDictionary dictionary];
  NSMutableSet *gone = [NSMutableSet set];
  BOOL steady = YES, stays = YES, seen = NO;
  int step;

  for (step = 0; step <= 16; step++)
    {
      NSRect content;
      NSArray *line = SBResize(c, w, round(from + (to - from) * step / 16), &content);
      NSMutableSet *names = [NSMutableSet set];
      NSUInteger i;

      seen = seen || [line count] >= 6;
      for (i = 0; i < [line count]; i++)
        {
          NSDictionary *a = [line objectAtIndex: i];
          NSString *name = SBName(a);
          NSNumber *before = [was objectForKey: name];

          [names addObject: name];
          if ([gone containsObject: name])
            {
              stays = NO;
            }
          if (before != nil && NSMinX(SBFrame(a)) > [before doubleValue] + 0.01)
            {
              steady = NO;
            }
          [was setObject: [NSNumber numberWithDouble: NSMinX(SBFrame(a))] forKey: name];
        }
      for (NSString *name in [was allKeys])
        {
          if (![names containsObject: name])
            {
              [gone addObject: name];
            }
        }
    }
  WTP_PASS_FIXED(seen && steady, "S-SRCH-017",
                 "narrowing the window step by step never moves a widget of the bar right");
  WTP_PASS_FIXED(seen && stays && ([gone count] == 0 || [gone isEqual: [NSSet setWithObject: @"count"]]),
                 "S-SRCH-017", "narrowing it hides only the count, once (gone: %s)",
                 WTPStr([gone allObjects]));
}

static void SBRun(const char *suite)
{
  WTPClient *client;

  START_SET(suite)
    NSString *root;
    NSNumber *w;
    CGFloat widths[4];
    int i;

    client = [WTPClient connectWithTimeout: 30.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    /* A short name leaves room for the count in an 800 pixel screen. */
    root = VTempRoot(@"D");
    VTouch(root, @"craft-a.txt");
    VTouch(root, @"craft-b.txt");
    VTouch(root, @"other.txt");
    w = VOpen(client, root, YES);
    VFocus(client, w);
    [client.app typeIntoSearchField: @"craft" inWindow: w];
    [client waitUntilIdle: 20.0];
    PASS(VPOLL(10.0, [[client itemNamesInWindow: w] count] == 2),
         "the search finds the two items (%s)", WTPStr([client itemNamesInWindow: w]))
    widths[0] = 800 - NSMinX(VFrame(client, w));
    widths[1] = widths[0] * 0.8;
    widths[2] = widths[0] * 0.65;
    widths[3] = widths[0] * 0.5;
    for (i = 0; i < 4; i++)
      {
        SBCheckWidth(client, w, widths[i]);
      }
    SBStepped(client, w, widths[0], widths[3]);
    VCloseAllUnder(client, root);
    VRemove(root);
  END_SET(suite)
}
