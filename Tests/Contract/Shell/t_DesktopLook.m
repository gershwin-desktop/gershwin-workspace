/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_DesktopLook.m - how names and the selection look, judged by the pixels on
 * the screen after real pointer clicks (S-CORE-054, S-DESK-025, S-VIEW-024),
 * the context menus of an empty folder and of a disk (S-DESK-034), and a drop
 * on a folder that rested too briefly to spring it open (S-CORE-093). */

#import "ShellHelpers.h"
#import "Testing.h"
#import "WTPExpect.h"
#import <Foundation/Foundation.h>

static int screenHeight;

typedef struct {
  NSUInteger total, plate, grey, white, dark;
} Counts;

/* The screen pixels inside rect (screen coordinates, y up).  plate counts the
 * two colours an active selection is drawn in (the theme's blue, or black
 * without one), grey the inactive one, dark the pixels well below the
 * brightness of the pixel left of the rect. */
static Counts Sample(NSRect rect)
{
  Counts c = {0, 0, 0, 0, 0};
  NSString *out = ShSh(
      [NSString stringWithFormat:@"DISPLAY=%@ import -window root -depth 8 png:- | "
                                 @"convert png:- -crop %dx%d+%d+%d +repage -depth 8 txt:-",
                                 ShDisplay(), (int)NSWidth(rect) + 1, (int)NSHeight(rect),
                                 (int)NSMinX(rect) - 1, screenHeight - (int)NSMaxY(rect)],
      NULL);
  int ground = -1;

  for (NSString *line in [out componentsSeparatedByString:@"\n"]) {
    int x, y, r, g, b;

    if (sscanf([line UTF8String], "%d,%d: (%d,%d,%d", &x, &y, &r, &g, &b) != 5) {
      continue;
    }
    if (x == 0) {
      ground = r + g + b;
      continue;
    }
    c.total++;
    if ((abs(r - 56) < 4 && abs(g - 117) < 4 && abs(b - 215) < 4) || r + g + b < 6) {
      c.plate++;
    }
    if (abs(r - 212) < 4 && abs(g - 212) < 4 && abs(b - 212) < 4) {
      c.grey++;
    }
    if (r > 235 && g > 235 && b > 235) {
      c.white++;
    }
    if (ground >= 0 && r + g + b < ground - 60) {
      c.dark++;
    }
  }
  return c;
}

static NSRect Frame(WTPClient *c, NSNumber *window, NSString *name, NSString *key)
{
  return NSRectFromString([ShItemNamed(c, window, name) objectForKey:key]);
}

static void Point(NSRect r)
{
  ShX([NSString stringWithFormat:@"mousemove %d %d", (int)NSMidX(r),
                                 screenHeight - (int)NSMidY(r)]);
}

static void Settle(WTPClient *c)
{
  [NSThread sleepForTimeInterval:0.8];
  [c waitUntilIdle:10.0];
}

static void Click(WTPClient *c, NSNumber *window, NSString *name)
{
  Point(Frame(c, window, name, WTPItemIconFrame));
  ShX(@"click 1");
  Settle(c);
}

/* The start of a list or column row, which draws no icon rect; a list row
 * reaches past the right edge of a narrow window. */
static NSRect RowStart(WTPClient *c, NSNumber *window, NSString *name)
{
  NSRect r = Frame(c, window, name, WTPItemFrame);

  r.size.width = MIN(NSWidth(r), 100);
  return r;
}

static void ClickRow(WTPClient *c, NSNumber *window, NSString *name)
{
  Point(RowStart(c, window, name));
  ShX(@"click 1");
  Settle(c);
}

/* Enabled state of a context menu item of the named desktop item, -1 when the
 * menu lacks it. */
static int ContextEnabled(WTPClient *c, NSNumber *dn, NSString *name, NSString *title)
{
  NSRect r = Frame(c, dn, name, WTPItemIconFrame);
  NSArray *menu = ShPlain([c.app
      contextMenuItemsAtPoint:NSStringFromPoint(NSMakePoint(NSMidX(r), NSMidY(r)))
                     inWindow:dn]);

  for (NSDictionary *item in menu) {
    if ([[item objectForKey:WTPMenuTitle] isEqual:title]) {
      return [[[item objectForKey:WTPMenuEnabled] description] boolValue] ? 1 : 0;
    }
  }
  return -1;
}

static NSUInteger Viewers(WTPClient *c)
{
  return [ShWindowsOfKind(c, WTPKindViewer) count];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("desktop looks")
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *desk = [ShHome() stringByAppendingPathComponent:@"Desktop"];
  NSString *longName = @"a very long file name that keeps going on for quite a while indeed.txt";
  NSString *file = [desk stringByAppendingPathComponent:@"wtp-look.txt"];
  NSString *empty = [desk stringByAppendingPathComponent:@"wtp-empty"];
  NSString *dir = [ShHome() stringByAppendingPathComponent:@"wtp-lookdir"];
  NSString *geometry;
  NSNumber *dn, *vn;
  NSRect label, icon;
  Counts n;

  client = [WTPClient connectWithTimeout:3.0];
  if (client == nil) {
    SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
  }
  geometry = [ShX(@"getdisplaygeometry")
      stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  if ([geometry length] == 0) {
    SKIP("xdotool cannot reach the display of the application")
  }
  screenHeight = [[[geometry componentsSeparatedByString:@" "] lastObject] intValue];
  [client waitUntilIdle:20.0];
  ShWrite(file, @"x");
  ShWrite([desk stringByAppendingPathComponent:longName], @"x");
  /* One file per view: a click on a selected name would start a rename. */
  ShWrite([dir stringByAppendingPathComponent:@"inside.txt"], @"x");
  ShWrite([dir stringByAppendingPathComponent:@"list.txt"], @"x");
  ShWrite([dir stringByAppendingPathComponent:@"other.txt"], @"x");
  [fm createDirectoryAtPath:empty withIntermediateDirectories:YES attributes:nil error:NULL];
  [NSThread sleepForTimeInterval:1.5];
  [client waitUntilIdle:10.0];
  dn = [[ShWindowsOfKind(client, WTPKindDesktop) objectAtIndex:0] objectForKey:WTPWindowNumber];
  for (NSDictionary *panel in ShWindowsOfKind(client, WTPKindPanel)) {
    [client.app pressButton:@"OK" inWindow:[panel objectForKey:WTPWindowNumber]];
  }
  Settle(client);

  label = Frame(client, dn, longName, WTPItemLabelFrame);
  icon = Frame(client, dn, longName, WTPItemIconFrame);
  NSLog(@"long name label %@ icon %@", NSStringFromRect(label), NSStringFromRect(icon));
  NSLog(@"short name label %@", NSStringFromRect(Frame(client, dn, @"wtp-look.txt",
                                                        WTPItemLabelFrame)));
  PASS(NSWidth(label) > 60 && NSWidth(label) <= 126 && NSMaxX(label) <= 800 &&
           fabs(NSMidX(label) - NSMidX(icon)) <= 2,
       "S-VIEW-024 a long desktop name stays under its icon, one column wide (%s)",
       WTPStr(NSStringFromRect(label)))
  PASS(NSHeight(label) >= 26 && NSHeight(label) <= 34, "S-VIEW-024 and takes two lines (%s)",
       WTPStr(NSStringFromRect(label)))

  label = Frame(client, dn, @"wtp-look.txt", WTPItemLabelFrame);
  n = Sample(label);
  PASS(n.white > 10 && n.dark > 10,
       "S-DESK-025 a desktop name is light with a dark shadow (%lu light, %lu dark)",
       (unsigned long)n.white, (unsigned long)n.dark)

  Click(client, dn, @"wtp-look.txt");
  /* On a busy machine the selection can be drawn a moment after the click
   * is answered (Arch at 175b3f44): the screen is read again for a while. */
  for (int tries = 0; tries < 15; tries++) {
    n = Sample(label);
    if (n.plate * 3 > n.total && n.white > 10 && n.grey == 0) {
      break;
    }
    [NSThread sleepForTimeInterval:0.2];
  }
  PASS(n.plate * 3 > n.total && n.white > 10 && n.grey == 0,
       "S-CORE-054 a clicked desktop icon is selected in the active colour with white text "
       "(%lu of %lu, %lu white)",
       (unsigned long)n.plate, (unsigned long)n.total, (unsigned long)n.white)

  /* A folder window takes the key: the desktop's selection turns light grey. */
  vn = [[client.app openFolder:dir newBrowser:NO] objectForKey:WTPKeyWindow];
  Settle(client);
  [client.app setFrame:NSStringFromRect(NSMakeRect(10, 100, 420, 340)) ofWindow:vn];
  Settle(client);
  Click(client, vn, @"inside.txt");
  n = Sample(Frame(client, vn, @"inside.txt", WTPItemLabelFrame));
  PASS(n.plate * 3 > n.total && n.white > 10 && n.grey == 0,
       "S-CORE-054 so is a clicked icon of a folder window (%lu of %lu)",
       (unsigned long)n.plate, (unsigned long)n.total)
  n = Sample(Frame(client, dn, @"wtp-look.txt", WTPItemLabelFrame));
  PASS(n.grey * 3 > n.total && n.plate * 4 < n.total,
       "S-CORE-054 and the desktop's selection is now light grey (%lu of %lu)",
       (unsigned long)n.grey, (unsigned long)n.total)

  [client.app setViewType:WTPViewTypeList ofWindow:vn];
  Settle(client);
  ClickRow(client, vn, @"list.txt");
  n = Sample(RowStart(client, vn, @"list.txt"));
  PASS(n.plate * 2 > n.total,
       "S-CORE-054 a clicked list row is selected in the active colour (%lu of %lu)",
       (unsigned long)n.plate, (unsigned long)n.total)
  [client.app setViewType:WTPViewTypeColumn ofWindow:vn];
  Settle(client);
  [client.app setFrame:NSStringFromRect(NSMakeRect(10, 80, 780, 440)) ofWindow:vn];
  Settle(client);
  ClickRow(client, vn, @"other.txt");
  for (int tries = 0; tries < 15; tries++) {
    n = Sample(RowStart(client, vn, @"other.txt"));
    if (n.plate * 2 > n.total) {
      break;
    }
    [NSThread sleepForTimeInterval:0.2];
  }
  PASS(n.plate * 2 > n.total, "S-CORE-054 and a clicked column row (%lu of %lu)",
       (unsigned long)n.plate, (unsigned long)n.total)
  [client.app setViewType:WTPViewTypeIcon ofWindow:vn];
  Settle(client);
  ShCloseViewersUnder(client, NSHomeDirectory());
  Settle(client);

  PASS(ContextEnabled(client, dn, @"wtp-empty", @"Look Inside") == 1,
       "S-DESK-034 Look Inside is on offer for an empty folder")
  PASS(ContextEnabled(client, dn, @"System Disk", @"Look Inside") == 1,
       "S-DESK-034 and for a disk")

  /* The pointer rests on the folder for less than the spring delay.  The
   * whole drag is one xdotool run: a run per step costs a process start
   * each, which under load stretched the rest past the delay and the
   * flash, and the folder then rightly sprang open. */
  [client.app selectItems:[NSArray array] inWindow:dn];
  Settle(client);
  {
    NSUInteger before = Viewers(client);
    NSRect from = Frame(client, dn, @"wtp-look.txt", WTPItemIconFrame);
    NSRect to = Frame(client, dn, @"wtp-empty", WTPItemIconFrame);
    NSMutableString *drag = [NSMutableString
        stringWithFormat:@"mousemove %d %d mousedown 1 sleep 0.3", (int)NSMidX(from),
                         screenHeight - (int)NSMidY(from)];
    int k;

    for (k = 1; k <= 6; k++) {
      NSRect step = NSOffsetRect(from, (NSMinX(to) - NSMinX(from)) * k / 6,
                                 (NSMinY(to) - NSMinY(from)) * k / 6);

      [drag appendFormat:@" mousemove %d %d sleep 0.03", (int)NSMidX(step),
                         screenHeight - (int)NSMidY(step)];
    }
    [drag appendString:@" sleep 0.1 mouseup 1"];
    ShX(drag);
    [NSThread sleepForTimeInterval:2.5];
    [client waitUntilIdle:10.0];
    PASS([fm fileExistsAtPath:[empty stringByAppendingPathComponent:@"wtp-look.txt"]],
         "S-CORE-093 a drop on a desktop folder moves the file into it")
    PASS(Viewers(client) == before, "S-CORE-093 and opens no window (%lu before, %lu after)",
         (unsigned long)before, (unsigned long)Viewers(client))
  }

  ShCloseViewersUnder(client, NSHomeDirectory());
  [fm removeItemAtPath:file error:NULL];
  [fm removeItemAtPath:[desk stringByAppendingPathComponent:longName] error:NULL];
  [fm removeItemAtPath:empty error:NULL];
  [fm removeItemAtPath:dir error:NULL];
  END_SET("desktop looks")

  [pool release];
  return 0;
}
