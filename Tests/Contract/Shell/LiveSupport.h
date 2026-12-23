/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* LiveSupport.h - what the live change tests (t_LiveChanges.m,
 * t_LiveVolumes.m) share: changes made by other programs are judged by what
 * the application draws on the screen, not only by what it lists over the
 * test protocol.  A window agrees with its listing when every item it lists
 * in view is drawn (the pixels where it says the item is are not all one
 * color) and every place an item had before that no item covers now is
 * empty.  Times are printed as "LIVE <change> <where> listed=<s> drawn=<s>"
 * lines, -1 for never, so runs of the two applications can be compared.
 * Header only, so each test stays one file. */

#import "ShellHelpers.h"
#import "Testing.h"
#import "WTPExpect.h"
#import <Foundation/Foundation.h>
#import <X11/Xlib.h>
#import <X11/Xutil.h>

static Display *LVDisplay;
static int LVWidth, LVHeight;
static WTPClient *LVClient;
/* Why the screen last disagreed with a listing, printed when a wait for it
 * fails. */
static NSString *LVWhy;

static inline BOOL LVOpenDisplay(void)
{
  LVDisplay = XOpenDisplay([ShDisplay() UTF8String]);
  if (LVDisplay == NULL)
    {
      return NO;
    }
  LVWidth = DisplayWidth(LVDisplay, DefaultScreen(LVDisplay));
  LVHeight = DisplayHeight(LVDisplay, DefaultScreen(LVDisplay));
  return YES;
}

static inline XImage *LVGrab(void)
{
  XSync(LVDisplay, False);
  return XGetImage(LVDisplay, DefaultRootWindow(LVDisplay), 0, 0, LVWidth, LVHeight,
                   AllPlanes, ZPixmap);
}

/* r (screen coordinates, y up) as pixel bounds of the grab. */
static inline BOOL LVBounds(NSRect r, int *x0, int *x1, int *y0, int *y1)
{
  *x0 = MAX(0, (int)NSMinX(r));
  *x1 = MIN(LVWidth, (int)NSMaxX(r));
  *y0 = MAX(0, LVHeight - (int)NSMaxY(r));
  *y1 = MIN(LVHeight, LVHeight - (int)NSMinY(r));
  return *x1 > *x0 && *y1 > *y0;
}

/* Pixels in r that differ clearly from the color most of r has. */
static inline NSUInteger LVInk(XImage *img, NSRect r)
{
  NSCountedSet *seen = [NSCountedSet set];
  NSEnumerator *e;
  NSNumber *c;
  unsigned long ground = 0;
  NSUInteger best = 0, n = 0;
  int x, y, x0, x1, y0, y1;

  if (!LVBounds(r, &x0, &x1, &y0, &y1))
    {
      return 0;
    }
  for (y = y0; y < y1; y += 2)
    {
      for (x = x0; x < x1; x += 2)
        {
          [seen addObject: [NSNumber numberWithUnsignedLong: XGetPixel(img, x, y) & 0xf0f0f0]];
        }
    }
  e = [seen objectEnumerator];
  while ((c = [e nextObject]) != nil)
    {
      if ([seen countForObject: c] > best)
        {
          best = [seen countForObject: c];
          ground = [c unsignedLongValue];
        }
    }
  for (y = y0; y < y1; y++)
    {
      for (x = x0; x < x1; x++)
        {
          unsigned long p = XGetPixel(img, x, y);
          int d = abs((int)((p >> 16) & 0xff) - (int)((ground >> 16) & 0xff))
              + abs((int)((p >> 8) & 0xff) - (int)((ground >> 8) & 0xff))
              + abs((int)(p & 0xff) - (int)(ground & 0xff));

          if (d > 60)
            {
              n++;
            }
        }
    }
  return n;
}

/* A signature of the pixels in r. */
static inline unsigned long LVSig(XImage *img, NSRect r)
{
  unsigned long h = 5381;
  int x, y, x0, x1, y0, y1;

  if (!LVBounds(r, &x0, &x1, &y0, &y1))
    {
      return 0;
    }
  for (y = y0; y < y1; y++)
    {
      for (x = x0; x < x1; x++)
        {
          h = h * 33 + (XGetPixel(img, x, y) & 0xffffff);
        }
    }
  return h;
}

/* Pixels in r that are clearly red, and clearly blue. */
static inline void LVHue(XImage *img, NSRect r, NSUInteger *red, NSUInteger *blue)
{
  int x, y, x0, x1, y0, y1;

  *red = *blue = 0;
  if (!LVBounds(r, &x0, &x1, &y0, &y1))
    {
      return;
    }
  for (y = y0; y < y1; y++)
    {
      for (x = x0; x < x1; x++)
        {
          unsigned long p = XGetPixel(img, x, y);
          int R = (p >> 16) & 0xff, G = (p >> 8) & 0xff, B = p & 0xff;

          if (R > 180 && G < 80 && B < 80)
            {
              (*red)++;
            }
          if (B > 180 && R < 80 && G < 80)
            {
              (*blue)++;
            }
        }
    }
}

static inline NSDictionary *LVWindow(NSNumber *win)
{
  NSArray *w = ShWindows(LVClient);
  NSUInteger i;

  for (i = 0; i < [w count]; i++)
    {
      if ([[[w objectAtIndex: i] objectForKey: WTPWindowNumber] isEqual: win])
        {
          return [w objectAtIndex: i];
        }
    }
  return nil;
}

static inline NSRect LVFrame(NSNumber *win)
{
  NSDictionary *w = LVWindow(win);

  return w != nil ? NSRectFromString([w objectForKey: WTPWindowFrame]) : NSZeroRect;
}

static inline NSNumber *LVDesktop(void)
{
  NSArray *d = ShWindowsOfKind(LVClient, WTPKindDesktop);

  return [d count] > 0 ? [[d objectAtIndex: 0] objectForKey: WTPWindowNumber] : nil;
}

static inline NSArray *LVNames(NSNumber *win)
{
  return [ShItems(LVClient, win) valueForKey: WTPItemName];
}

/* Where an item is drawn: its icon in an icon view, with a little of the
 * ground around it (a picture's thumbnail can fill its icon frame with one
 * color), the start of its row (icon and name) in a list or a column. */
static inline NSRect LVItemRect(NSDictionary *item)
{
  NSRect r = NSRectFromString([item objectForKey: WTPItemIconFrame]);

  if (NSIsEmptyRect(r) || NSHeight(r) < 24)
    {
      r = NSRectFromString([item objectForKey: WTPItemFrame]);
      r.size.width = MIN(NSWidth(r), 120);
      return r;
    }
  return NSInsetRect(r, -4, -4);
}

/* The places of the items a window shows whole, clear of its toolbar,
 * status bar and scrollers: a place half under them is not empty when its
 * item goes.  On the Desktop, which every other window covers, the places
 * under other windows and the Dock are left out too. */
static inline NSDictionary *LVPlaces(NSNumber *win)
{
  NSArray *items = ShItems(LVClient, win);
  NSMutableDictionary *m = [NSMutableDictionary dictionary];
  NSMutableArray *covers = [NSMutableArray array];
  NSRect frame = LVFrame(win);
  NSUInteger i, j;

  if (!NSEqualSizes(frame.size, NSMakeSize(LVWidth, LVHeight)))
    {
      frame.origin.y += 60;
      frame.size.height -= 60;
      frame.size.width -= 20;
    }
  else
    {
      NSArray *all = ShWindows(LVClient);

      for (i = 0; i < [all count]; i++)
        {
          NSDictionary *w = [all objectAtIndex: i];

          if (![[w objectForKey: WTPWindowNumber] isEqual: win]
              && [[w objectForKey: WTPWindowVisible] boolValue])
            {
              [covers addObject: [w objectForKey: WTPWindowFrame]];
            }
        }
    }
  for (i = 0; i < [items count]; i++)
    {
      NSDictionary *it = [items objectAtIndex: i];
      NSRect r = LVItemRect(it);
      BOOL covered = NO;

      for (j = 0; j < [covers count] && !covered; j++)
        {
          covered = NSIntersectsRect(r, NSRectFromString([covers objectAtIndex: j]));
        }
      if (!covered && [[it objectForKey: WTPItemVisible] boolValue] && NSContainsRect(frame, r))
        {
          [m setObject: [NSValue valueWithRect: r] forKey: [it objectForKey: WTPItemName]];
        }
    }
  return m;
}

/* Whether the screen agrees with the listing (see above). */
static inline BOOL LVAgrees(NSDictionary *before, NSDictionary *now, XImage *img)
{
  NSEnumerator *e = [now keyEnumerator];
  NSString *name;

  while ((name = [e nextObject]) != nil)
    {
      NSRect r = [[now objectForKey: name] rectValue];

      if (LVInk(img, r) < 20)
        {
          ASSIGN(LVWhy, ([NSString stringWithFormat: @"%@ is not drawn at %@", name,
                                                     NSStringFromRect(r)]));
          return NO;
        }
    }
  e = [before keyEnumerator];
  while ((name = [e nextObject]) != nil)
    {
      NSRect r = [[before objectForKey: name] rectValue];
      NSEnumerator *f = [now objectEnumerator];
      NSValue *w;
      BOOL covered = NO;

      while (!covered && (w = [f nextObject]) != nil)
        {
          covered = NSIntersectsRect(r, [w rectValue]);
        }
      if (!covered && LVInk(img, r) >= 8)
        {
          ASSIGN(LVWhy, ([NSString stringWithFormat: @"the place %@ of %@ is not empty",
                                                     NSStringFromRect(r), name]));
          return NO;
        }
    }
  return YES;
}

/* Says why a wait failed, and keeps a picture of the screen beside the
 * logs when the runner keeps files. */
static inline void LVReport(NSString *what)
{
  NSString *keep = [[[NSProcessInfo processInfo] environment] objectForKey: @"CONTRACT_KEEP"];
  static int n;

  printf("LIVE-FAIL %s: %s\n", [what UTF8String], [[LVWhy description] UTF8String]);
  fflush(stdout);
  if (keep != nil)
    {
      ShSh([NSString stringWithFormat: @"DISPLAY=%@ import -window root %@/live-%d.png 2>/dev/null",
                                       ShDisplay(), keep, ++n], NULL);
    }
}

/* Waits until win lists name (appears YES) or no longer lists it, and
 * draws what it lists; before are its places from before the change.  The
 * seconds each took go to listed and drawn, -1 when it did not happen
 * within timeout.  YES when both happened. */
static inline BOOL LVAwait(NSNumber *win, NSString *name, BOOL appears, NSDictionary *before,
                           NSTimeInterval timeout, double *listed, double *drawn)
{
  NSDate *t0 = [NSDate date];

  *listed = *drawn = -1;
  ASSIGN(LVWhy, (appears ? @"it is not listed" : @"it is still listed"));
  do
    {
      BOOL there = [LVNames(win) containsObject: name];

      if (there == appears)
        {
          NSDictionary *now = LVPlaces(win);
          XImage *img = LVGrab();
          BOOL agrees = LVAgrees(before, now, img);

          if (agrees && appears && [now objectForKey: name] == nil)
            {
              ASSIGN(LVWhy, @"it is listed but not shown whole");
              agrees = NO;
            }

          if (*listed < 0)
            {
              *listed = -[t0 timeIntervalSinceNow];
            }
          XDestroyImage(img);
          if (agrees)
            {
              *drawn = -[t0 timeIntervalSinceNow];
              return YES;
            }
        }
      [NSThread sleepForTimeInterval: 0.05];
    }
  while ([t0 timeIntervalSinceNow] > -timeout);
  LVReport(name);
  return NO;
}

static inline void LVTime(NSString *change, NSString *where, double listed, double drawn)
{
  printf("LIVE %-28s %-14s listed=%6.2f drawn=%6.2f\n", [change UTF8String], [where UTF8String],
         listed, drawn);
  fflush(stdout);
}

/* Runs a shell command as another program would. */
static inline void LVDo(NSString *format, ...)
{
  va_list ap;
  NSString *command;

  va_start(ap, format);
  command = [[[NSString alloc] initWithFormat: format arguments: ap] autorelease];
  va_end(ap);
  ShSh(command, NULL);
}

/* Opens path in a window of the given view at frame; nil when the
 * application has no such view. */
static inline NSNumber *LVOpen(NSString *path, BOOL browser, NSString *view, NSString *frame)
{
  NSDictionary *a = ShPlain([LVClient.app openFolder: path newBrowser: browser]);
  NSNumber *w = [a objectForKey: WTPKeyWindow];

  [LVClient waitUntilIdle: 20.0];
  if (w == nil)
    {
      return nil;
    }
  if (view != nil && ![WTPClient succeeded: [LVClient.app setViewType: view ofWindow: w]])
    {
      [LVClient.app closeWindow: w];
      [LVClient waitUntilIdle: 20.0];
      return nil;
    }
  if (frame != nil)
    {
      [LVClient.app setFrame: frame ofWindow: w];
    }
  [LVClient waitUntilIdle: 20.0];
  [NSThread sleepForTimeInterval: 0.3];
  return w;
}

static inline void LVClose(NSNumber *win)
{
  if (win != nil && LVWindow(win) != nil)
    {
      [LVClient.app closeWindow: win];
      [LVClient waitUntilIdle: 20.0];
    }
}

/* Closes every folder window showing root or a folder below it. */
static inline void LVCloseUnder(NSString *root)
{
  NSArray *all = ShWindowsOfKind(LVClient, WTPKindViewer);
  NSUInteger i;

  for (i = 0; i < [all count]; i++)
    {
      NSString *p = [[all objectAtIndex: i] objectForKey: WTPWindowPath];

      if ([p isEqual: root] || [p hasPrefix: [root stringByAppendingString: @"/"]])
        {
          [LVClient.app closeWindow: [[all objectAtIndex: i] objectForKey: WTPWindowNumber]];
        }
    }
  [LVClient waitUntilIdle: 20.0];
}

/* Whether the window lists the item at path, asked without fetching all
 * its items: selecting it selects it only when it is there. */
static inline BOOL LVShows(NSNumber *win, NSString *path)
{
  [LVClient.app selectItems: [NSArray arrayWithObject: [path lastPathComponent]] inWindow: win];
  [LVClient waitUntilIdle: 20.0];
  return [[LVWindow(win) objectForKey: WTPWindowSelectedPaths] containsObject: path];
}
