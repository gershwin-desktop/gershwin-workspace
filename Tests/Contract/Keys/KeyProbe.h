/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* KeyProbe.h - shared by the t_KeyProbe*.m measuring tools: they, not a test: it types keys into a
 * window of the application and prints what that did, one "PROBE" line per
 * scenario, so the keyboard behavior of an application can be recorded.
 * The pinned results live in t_KeyBrowsing.m and its siblings. */

#import "ViewersCommon.h"
#import "ShellHelpers.h"

/* Each test uses only some of the helpers below. */
#pragma clang diagnostic ignored "-Wunused-function"

static WTPClient *client;

static NSString *Snap(NSNumber *w)
{
  NSArray *all = WTPPlain([client.app windows]);
  NSArray *items = WTPPlain([client.app itemsInWindow: w]);
  NSDictionary *win = nil;
  NSMutableArray *sel = [NSMutableArray array], *others = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [all count]; i++)
    {
      NSDictionary *o = [all objectAtIndex: i];

      if ([[o objectForKey: WTPWindowNumber] isEqual: w])
        {
          win = o;
        }
      else if (![[o objectForKey: WTPWindowKind] isEqual: WTPKindDock]
               && [[o objectForKey: WTPWindowVisible] boolValue])
        {
          [others addObject: [NSString stringWithFormat: @"%@:%@:%@", [o objectForKey: WTPWindowKind],
                                       [o objectForKey: WTPWindowTitle],
                                       [o objectForKey: WTPWindowKey]]];
        }
    }
  for (i = 0; i < [items count]; i++)
    {
      NSDictionary *it = [items objectAtIndex: i];

      if ([[it objectForKey: WTPItemSelected] boolValue])
        {
          [sel addObject: [it objectForKey: WTPItemName]];
        }
    }
  return [NSString stringWithFormat: @"n=%lu sel=%@ path=%@ view=%@ key=%@ others=%@",
                   (unsigned long)[items count], [sel componentsJoinedByString: @","],
                   [[win objectForKey: WTPWindowPath] lastPathComponent],
                   [win objectForKey: WTPWindowViewType], [win objectForKey: WTPWindowKey],
                   [others componentsJoinedByString: @"|"]];
}

/* The names of the items that are being edited, from the item list. */
static NSString *Editing(NSNumber *w)
{
  NSArray *items = WTPPlain([client.app itemsInWindow: w]);
  NSMutableArray *ed = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      NSDictionary *it = [items objectAtIndex: i];

      if ([[it objectForKey: WTPItemEditing] boolValue])
        {
          [ed addObject: [it objectForKey: WTPItemName]];
        }
    }
  return [ed componentsJoinedByString: @","];
}

static void Do(NSNumber *w, NSString *keys)
{
  [client.app typeKeys: keys inWindow: w];
  [client waitUntilIdle: 20.0];
  [NSThread sleepForTimeInterval: 0.4];
}

static void Probe(NSNumber *w, NSString *label, NSString *keys)
{
  Do(w, keys);
  printf("PROBE %s %s => %s\n", [label UTF8String], [keys UTF8String], [Snap(w) UTF8String]);
  fflush(stdout);
}

static NSString *PointOf(NSNumber *w, NSString *name)
{
  NSDictionary *it = [client itemNamed: name inWindow: w];
  NSString *f = [it objectForKey: WTPItemIconFrame];
  NSRect r;

  if (f == nil || NSIsEmptyRect(NSRectFromString(f)))
    {
      /* a list row: a point on its icon, left of the name */
      f = [it objectForKey: WTPItemLabelFrame];
      if (f == nil || NSIsEmptyRect(NSRectFromString(f)))
        {
          f = [it objectForKey: WTPItemFrame];
        }
      if (f == nil)
        {
          return nil;
        }
      r = NSRectFromString(f);
      return NSStringFromPoint(NSMakePoint(NSMinX(r) + 30, NSMidY(r)));
    }
  r = NSRectFromString(f);
  return NSStringFromPoint(NSMakePoint(NSMidX(r), NSMidY(r)));
}

/* Selects name the way a user does: with a real mouse click (the old
 * application has no mouse action in WTP), so the keyboard cursor of the
 * application follows.  Screen y is flipped: the X screen is 600 high.  Two
 * clicks closer in time than the double-click interval would open the item,
 * so a click waits for the last one to be 0.9 s old. */
static NSDate *LastClick;

static BOOL ClickTwice;
static BOOL ClickAnywhere;

static void Click(NSNumber *w, NSString *name, NSString *mods)
{
  NSString *p = PointOf(w, name);
  NSPoint pt;
  NSString *display = [[[NSProcessInfo processInfo] environment] objectForKey: @"WTP_DISPLAY"];

  if (p == nil)
    {
      printf("PROBE click-failed %s\n", [name UTF8String]);
      return;
    }
  while (LastClick != nil && [LastClick timeIntervalSinceNow] > -0.9)
    {
      [NSThread sleepForTimeInterval: 0.05];
    }
  pt = NSPointFromString(p);
  {
    NSRect win = VFrame(client, w);

    /* below the title bar and toolbar, above the path and status bars */
    if (!ClickAnywhere && (pt.y > NSMaxY(win) - 50 || pt.y < NSMinY(win) + 40))
      {
        printf("PROBE click-offscreen %s at %s in %s\n", [name UTF8String], [p UTF8String], [NSStringFromRect(win) UTF8String]);
        return;
      }
  }
  /* Command is the Alt key of the window manager's keymap here. */
  ShSh([NSString stringWithFormat: @"DISPLAY=%@; export DISPLAY; xdotool mousemove %d %d %@ click %@ 1 %@",
                 display, (int)pt.x, (int)(600 - pt.y),
                 mods != nil ? @"keydown alt" : @"", ClickTwice ? @"--repeat 2 --delay 80" : @"", mods != nil ? @"keyup alt" : @""], NULL);
  [LastClick release];
  LastClick = [[NSDate date] retain];
  [client waitUntilIdle: 20.0];
}

static NSString *SelOf(NSNumber *w)
{
  NSArray *items = WTPPlain([client.app itemsInWindow: w]);
  NSMutableArray *sel = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      if ([[[items objectAtIndex: i] objectForKey: WTPItemSelected] boolValue])
        {
          [sel addObject: [[items objectAtIndex: i] objectForKey: WTPItemName]];
        }
    }
  return [sel componentsJoinedByString: @","];
}

/* Makes name the only selected item, by clicks, and the keyboard cursor with
 * it.  nil clears the selection with Escape.  A click on the sole selected
 * item would start a rename, so another item is clicked first. */
static void Select(NSNumber *w, NSString *name)
{
  NSString *other = [name isEqual: @"apple.txt"] ? @"zeta" : @"apple.txt";

  if (!VFlag(client, w, WTPWindowKey))
    {
      VFocus(client, w);
    }
  if (name == nil)
    {
      other = @"apple.txt";
      if ([SelOf(w) isEqual: other])
        {
          other = @"zeta";
        }
      Click(w, other, nil);
      Do(w, @"{escape}");
      return;
    }
  if ([SelOf(w) rangeOfString: @","].location != NSNotFound)
    {
      /* a click on one of several selected items keeps them all */
      Do(w, @"{escape}");
    }
  if ([SelOf(w) isEqual: name])
    {
      Click(w, other, nil);
    }
  Click(w, name, nil);
  /* wait out a rename that the click may have scheduled, if it was on a
   * selected name */
  [NSThread sleepForTimeInterval: 0.3];
}

static void Layout(NSNumber *w)
{
  NSArray *items = [client.app itemsInWindow: w];
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      NSDictionary *it = [items objectAtIndex: i];

      printf("LAYOUT %s %s\n", [[it objectForKey: WTPItemName] UTF8String],
             [[[it objectForKey: WTPItemFrame] description] UTF8String]);
    }
}

static void Series(NSNumber *w, NSString *start, NSString *label, NSString *keys, int n)
{
  int i;

  Select(w, start);
  printf("PROBE %s start=%s\n", [label UTF8String], start ? [start UTF8String] : "(none)");
  for (i = 0; i < n; i++)
    {
      Probe(w, label, keys);
    }
}


static void Ops(NSNumber *w, NSString *tag)
{
  NSString *t = [tag stringByAppendingString: @" "];

  Select(w, @"fig.txt");
  Probe(w, [t stringByAppendingString: @"cmd+shift+n"], @"{cmd+shift+n}");
  Probe(w, [t stringByAppendingString: @"newfolder-type"], @"Zed");
  Probe(w, [t stringByAppendingString: @"newfolder-return"], @"{return}");
  Select(w, @"fig.txt");
  Probe(w, [t stringByAppendingString: @"cmd+d"], @"{cmd+d}");
  Select(w, @"grape.txt");
  Probe(w, [t stringByAppendingString: @"cmd+c"], @"{cmd+c}");
  Probe(w, [t stringByAppendingString: @"cmd+v"], @"{cmd+v}");
  Select(w, @"fig.txt");
  Probe(w, [t stringByAppendingString: @"rename-start"], @"{return}");
  Probe(w, [t stringByAppendingString: @"rename-type"], @"{cmd+a}fox");
  Probe(w, [t stringByAppendingString: @"rename-commit"], @"{return}");
  Select(w, @"fox");
  Probe(w, [t stringByAppendingString: @"cmd+a"], @"{cmd+a}");
  Select(w, @"n05.txt");
  Probe(w, [t stringByAppendingString: @"cmd+delete"], @"{cmd+delete}");
  Select(w, @"n03.txt");
  Click(w, @"n04.txt", @"cmd");
  Probe(w, [t stringByAppendingString: @"cmd+delete-two"], @"{cmd+delete}");
  Select(w, @"zeta");
  Probe(w, [t stringByAppendingString: @"cmd+i"], @"{cmd+i}");
  Probe(w, [t stringByAppendingString: @"escape-after-info"], @"{escape}");
  Select(w, @"zeta");
  Probe(w, [t stringByAppendingString: @"cmd+down"], @"{cmd+down}");
  Probe(w, [t stringByAppendingString: @"cmd+up"], @"{cmd+up}");
  Probe(w, [t stringByAppendingString: @"cmd+["], @"{cmd+[}");
  Probe(w, [t stringByAppendingString: @"cmd+]"], @"{cmd+]}");
  Select(w, @"sub");
  Probe(w, [t stringByAppendingString: @"cmd+o"], @"{cmd+o}");
  Probe(w, [t stringByAppendingString: @"cmd+["], @"{cmd+[}");
  Select(w, @"sub");
  Probe(w, [t stringByAppendingString: @"return-on-folder"], @"{return}");
  Probe(w, [t stringByAppendingString: @"return-esc"], @"{escape}");
  Select(w, @"sub");
  Probe(w, [t stringByAppendingString: @"cmd+alt+down"], @"{cmd+alt+down}");
  Probe(w, [t stringByAppendingString: @"cmd+alt+up"], @"{cmd+alt+up}");
  Probe(w, [t stringByAppendingString: @"cmd+shift+h"], @"{cmd+shift+h}");
  Probe(w, [t stringByAppendingString: @"cmd+shift+d"], @"{cmd+shift+d}");
  Probe(w, [t stringByAppendingString: @"cmd+shift+a"], @"{cmd+shift+a}");
  Probe(w, [t stringByAppendingString: @"cmd+shift+u"], @"{cmd+shift+u}");
  Probe(w, [t stringByAppendingString: @"cmd+["], @"{cmd+[}");
  Probe(w, [t stringByAppendingString: @"cmd+l"], @"{cmd+l}");
  Probe(w, [t stringByAppendingString: @"cmd+l-escape"], @"{escape}");
  Probe(w, [t stringByAppendingString: @"cmd+j"], @"{cmd+j}");
  Probe(w, [t stringByAppendingString: @"cmd+j-escape"], @"{escape}");
  Probe(w, [t stringByAppendingString: @"cmd+f"], @"{cmd+f}");
  Probe(w, [t stringByAppendingString: @"cmd+f-type"], @"fig");
  Probe(w, [t stringByAppendingString: @"cmd+f-return"], @"{return}");
  Probe(w, [t stringByAppendingString: @"cmd+f-escape"], @"{escape}");
  Probe(w, [t stringByAppendingString: @"cmd+1"], @"{cmd+1}");
  Probe(w, [t stringByAppendingString: @"cmd+2"], @"{cmd+2}");
  Probe(w, [t stringByAppendingString: @"cmd+3"], @"{cmd+3}");
  Probe(w, [t stringByAppendingString: @"cmd+4"], @"{cmd+4}");
  Probe(w, [t stringByAppendingString: @"cmd+1"], @"{cmd+1}");
}

static void MenuLevel(NSString *path)
{
  NSArray *all = WTPPlain([client.app menuItemsUnder: path]);
  NSUInteger i;

  for (i = 0; i < [all count]; i++)
    {
      NSDictionary *m = [all objectAtIndex: i];
      NSString *k = [m objectForKey: WTPMenuKey];
      NSString *title = [m objectForKey: WTPMenuPath];

      if ([k length] > 0)
        {
          printf("MENU %s key=%s(%x) mods=%x en=%d\n", [title UTF8String], [k UTF8String],
                 (unsigned)[k characterAtIndex: 0], (unsigned)[[m objectForKey: WTPMenuModifiers] integerValue],
                 [[m objectForKey: WTPMenuEnabled] boolValue]);
        }
      else if ([path length] == 0 || [path rangeOfString: @" > "].location == NSNotFound)
        {
          if ([[client.app menuItemsUnder: title] count] > 0)
            {
              MenuLevel(title);
            }
        }
    }
}

static void Menus(void)
{
  MenuLevel(@"");
}


static void ProbeE(NSNumber *w, NSString *label, NSString *keys)
{
  Do(w, keys);
  printf("PROBE %s %s => %s edit=%s\n", [label UTF8String], [keys UTF8String],
         [Snap(w) UTF8String], [Editing(w) UTF8String]);
  fflush(stdout);
}

/* The fixture folder of the probes: 20 items, 5 rows of 4 in an icon view. */
static NSString *Fixture(NSString *root)
{
  NSString *d = VMkdir(root, @"d");
  NSArray *names = [NSArray arrayWithObjects: @"apple.txt", @"Banana.txt", @"cherry.txt",
                            @"\u00c9crit.txt", @"eclair.txt", @"fig.txt", @"grape.txt",
                            @"n n.txt", nil];
  NSUInteger i;

  VTouch(VMkdir(d, @"sub"), @"inner.txt");
  VMkdir(d, @"zeta");
  for (i = 0; i < [names count]; i++)
    {
      VTouch(d, [names objectAtIndex: i]);
    }
  for (i = 1; i <= 6; i++)
    {
      VTouch(d, [NSString stringWithFormat: @"n%02d.txt", (int)i]);
    }
  return d;
}

#define PROBE_MAIN(title, ...) \
  int main(void) \
  { \
    NSAutoreleasePool *pool = [NSAutoreleasePool new]; \
    START_SET(title) \
      NSString *root, *d; \
      NSNumber *w; \
      client = [WTPClient connectWithTimeout: 3.0]; \
      if (client == nil) \
        { \
          SKIP("no application answers on WorkspaceTestProtocol (start it with -d)") \
        } \
      [client waitUntilIdle: 20.0]; \
      root = VTempRoot(@"keyprobe"); \
      d = Fixture(root); \
      w = VOpen(client, d, YES); \
      PASS(w != nil, "opened") \
      __VA_ARGS__ \
      VClose(client, w); \
      VCloseAllUnder(client, root); \
      VRemove(root); \
    END_SET(title) \
    [pool release]; \
    return 0; \
  }
