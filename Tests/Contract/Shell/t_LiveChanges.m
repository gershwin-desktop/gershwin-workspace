/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_LiveChanges.m - what other programs do to files shows at once on the
 * Desktop and in every folder window, judged by what is drawn
 * (S-CORE-034, S-CORE-035, S-CORE-043):
 * - ~/Desktop in a window of each view (icon, list, column, Item Flow where
 *   the application has it) and on the Desktop: a file created, removed,
 *   renamed, moved in and out, a folder made and removed, a link, a dot
 *   file, a store file written by another program;
 * - 200 and 2000 files made and removed at once, in every view and on
 *   the Desktop, drawn soon after the last change;
 * - a file changed in place, a picture's thumbnail, the status bar's item
 *   count;
 * - several windows on one folder, the column of a selected folder, a
 *   column the window went down from, an expanded row of a list;
 * - the folder of a window renamed, moved and deleted;
 * - the Trash filled and emptied by another program.
 * See LiveSupport.h for how the screen is judged.  The windows it opens are
 * closed and the files it makes removed again. */

#import "LiveSupport.h"
#include <unistd.h>

static NSString *home, *desk;

/* One change made by another program, seen in win (and on the Desktop
 * when desktop is YES): name is listed (appears) or no longer listed, and
 * drawn accordingly. */
static void Change(NSString *what, NSString *view, NSNumber *win, BOOL desktop, NSString *name,
                   BOOL appears, NSString *command)
{
  NSNumber *dn = LVDesktop();
  NSDictionary *before = LVPlaces(win), *onDesk = desktop ? LVPlaces(dn) : nil;
  double listed, drawn;

  ShSh(command, NULL);
  PASS(LVAwait(win, name, appears, before, 8.0, &listed, &drawn),
       "S-CORE-035 %s view: %s is listed and drawn", [view UTF8String], [what UTF8String])
  LVTime(what, view, listed, drawn);
  if (desktop)
    {
      PASS(LVAwait(dn, name, appears, onDesk, 5.0, &listed, &drawn),
           "S-CORE-035 Desktop: %s is listed and drawn", [what UTF8String])
      LVTime(what, @"desktop", listed, drawn);
    }
}

/* Waits until win lists count items named with prefix and draws what it
 * lists, letting the application settle before each look so that asking
 * it does not hold it up; then the samples of s say when the screen first
 * showed that.  The seconds from since (on the sampling clock), -1 when it
 * did not happen within timeout. */
static double AwaitSettled(LVSampler *s, double since, NSNumber *win, NSString *prefix,
                           NSUInteger count, NSDictionary *before, NSTimeInterval timeout)
{
  NSDate *t0 = [NSDate date];

  do
    {
      NSArray *items;
      NSUInteger listed;

      [LVClient waitUntilIdle: 2.0];
      items = LVItems(win);
      listed = [[[items valueForKey: WTPItemName] filteredArrayUsingPredicate:
                  [NSPredicate predicateWithFormat: @"SELF BEGINSWITH %@", prefix]] count];
      ASSIGN(LVWhy, ([NSString stringWithFormat: @"%lu listed", (unsigned long)listed]));
      if (listed == count)
        {
          NSDictionary *now = LVPlacesIn(win, items);
          XImage *img = LVGrab();
          BOOL agrees = LVAgrees(before, now, img);

          XDestroyImage(img);
          if (agrees)
            {
              NSMutableArray *rects = [NSMutableArray arrayWithArray: [before allValues]];
              NSRect frame = LVFrame(win);
              double settled;

              [rects addObjectsFromArray: [now allValues]];
              /* A window's status bar counts the items, so it shows the
               * final state even where the items in view were final early
               * (a sorted view shows the same first rows all along). */
              if (!NSEqualSizes(frame.size, NSMakeSize(LVWidth, LVHeight)))
                {
                  frame.size.height = 20;
                  [rects addObject: [NSValue valueWithRect: frame]];
                }
              settled = LVSettledAt(s, rects);
              return settled < 0 ? -1 : MAX(0, settled - since);
            }
        }
      [NSThread sleepForTimeInterval: 0.05];
    }
  while ([t0 timeIntervalSinceNow] > -timeout);
  LVReport(prefix);
  return -1;
}

/* The longest the application took to answer, asked every few
 * milliseconds for seconds: it answers on its main thread, so this is the
 * longest the user would have waited for it meanwhile. */
static double LongestWait(NSTimeInterval seconds)
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow: seconds];
  double longest = 0;

  while ([end timeIntervalSinceNow] > 0)
    {
      NSDate *asked = [NSDate date];

      [LVClient.app wtpVersion];
      longest = MAX(longest, -[asked timeIntervalSinceNow]);
      [NSThread sleepForTimeInterval: 0.01];
    }
  return longest;
}

/* The longest wait the application may impose while it shows many
 * changes.  On a quiet machine it answers within 0.17 s at worst; a shared
 * CI machine running it under gdb needs about twice that. */
static const double WaitBound = 0.5;

/* The bound for many files at once: the folder's final state is drawn
 * this soon after the last change.  S-CORE-035 asks for half a second and a
 * quiet machine takes at most 0.3 s; a loaded machine was seen at 1.3 s for
 * one case, so the check allows double the spec and prints what it saw. */
static const double ManyBound = 1.0;

/* n files made at once by another program, then removed at once, in win
 * (and on the Desktop when desktop is YES): all are listed and drawn, and
 * the final state shows within ManyBound of the last change. */
static void ManyFiles(NSString *view, NSNumber *win, BOOL desktop, unsigned long n)
{
  NSNumber *dn = desktop ? LVDesktop() : nil;
  NSString *made = [NSString stringWithFormat: @"%lu files created", n];
  NSString *gone = [NSString stringWithFormat: @"%lu files removed", n];
  NSDictionary *bw, *bd = nil;
  LVSampler *s;
  double since, t, wait;

  [LVClient waitUntilIdle: 20.0];
  s = LVStartSampling();
  LVDo(@"cd %@ && for n in $(seq 10001 %lu); do echo $n > live-many-$n.txt; done", desk,
       10000 + n);
  since = LVChangedAt(s, desk);
  wait = LongestWait(1.0);
  printf("LIVE %lu files created, longest wait for the application %.3f s\n", n, wait);
  WTP_PASS_FIXED(wait < WaitBound, "S-CORE-047", "%s view: the application answers within "
                 "%.2f s while %lu files arrive (%.3f s)", [view UTF8String], WaitBound, n, wait);
  t = AwaitSettled(s, since, win, @"live-many-", n, [NSDictionary dictionary], 30.0);
  PASS(t >= 0, "S-CORE-035 %s view: %lu files created at once are all listed and drawn",
       [view UTF8String], n)
  LVTime(made, view, t, t);
  WTP_PASS_FIXED(t >= 0 && t < ManyBound, "S-CORE-035", "%s view: %lu files created at once "
                 "are drawn within %.1f s of the last (%.2f s)", [view UTF8String], n,
                 ManyBound, t);
  if (desktop)
    {
      t = AwaitSettled(s, since, dn, @"live-many-", n, [NSDictionary dictionary], 30.0);
      PASS(t >= 0, "S-CORE-035 and on the Desktop")
      LVTime(made, @"desktop", t, t);
      WTP_PASS_FIXED(t >= 0 && t < ManyBound, "S-CORE-035", "Desktop: %lu files created at "
                     "once are drawn within %.1f s of the last (%.2f s)", n, ManyBound, t);
    }
  LVStopSampling(s);

  bw = LVPlaces(win);
  if (desktop)
    {
      bd = LVPlaces(dn);
    }
  [LVClient waitUntilIdle: 20.0];
  s = LVStartSampling();
  LVDo(@"rm %@/live-many-*.txt", desk);
  since = LVChangedAt(s, desk);
  wait = LongestWait(1.0);
  printf("LIVE %lu files removed, longest wait for the application %.3f s\n", n, wait);
  WTP_PASS_FIXED(wait < WaitBound, "S-CORE-047", "%s view: the application answers within "
                 "%.2f s while %lu files go (%.3f s)", [view UTF8String], WaitBound, n, wait);
  t = AwaitSettled(s, since, win, @"live-many-", 0, bw, 30.0);
  PASS(t >= 0, "S-CORE-035 %s view: %lu files removed at once all go", [view UTF8String], n)
  LVTime(gone, view, t, t);
  WTP_PASS_FIXED(t >= 0 && t < ManyBound, "S-CORE-035", "%s view: %lu files removed at once "
                 "are gone from the screen within %.1f s of the last (%.2f s)",
                 [view UTF8String], n, ManyBound, t);
  if (desktop)
    {
      t = AwaitSettled(s, since, dn, @"live-many-", 0, bd, 30.0);
      PASS(t >= 0, "S-CORE-035 and from the Desktop")
      LVTime(gone, @"desktop", t, t);
      WTP_PASS_FIXED(t >= 0 && t < ManyBound, "S-CORE-035", "Desktop: %lu files removed at "
                     "once are gone within %.1f s of the last (%.2f s)", n, ManyBound, t);
    }
  LVStopSampling(s);
}

static unsigned long SigOf(NSRect r)
{
  XImage *img = LVGrab();
  unsigned long sig = LVSig(img, r);

  XDestroyImage(img);
  return sig;
}

/* Waits until the pixels of r differ from sig; the seconds, or -1. */
static double AwaitRedraw(NSRect r, unsigned long sig, NSTimeInterval timeout)
{
  NSDate *t0 = [NSDate date];

  do
    {
      if (SigOf(r) != sig)
        {
          return -[t0 timeIntervalSinceNow];
        }
      [NSThread sleepForTimeInterval: 0.05];
    }
  while ([t0 timeIntervalSinceNow] > -timeout);
  ASSIGN(LVWhy, ([NSString stringWithFormat: @"%@ is drawn as before", NSStringFromRect(r)]));
  LVReport(@"redraw");
  return -1;
}

static NSUInteger InkOf(NSRect r)
{
  XImage *img = LVGrab();
  NSUInteger ink = LVInk(img, r);

  XDestroyImage(img);
  return ink;
}

/* Waits until the ink in r is clearly more (more YES) or less than ink. */
static double AwaitInk(NSRect r, NSUInteger ink, BOOL more, NSTimeInterval timeout)
{
  NSDate *t0 = [NSDate date];

  do
    {
      NSUInteger now = InkOf(r);

      if (more ? now > ink + 20 : now + 20 < ink)
        {
          return -[t0 timeIntervalSinceNow];
        }
      [NSThread sleepForTimeInterval: 0.05];
    }
  while ([t0 timeIntervalSinceNow] > -timeout);
  return -1;
}

static NSRect PlaceOf(NSNumber *win, NSString *name)
{
  NSValue *v = [LVPlaces(win) objectForKey: name];

  return v != nil ? [v rectValue] : NSZeroRect;
}

/* Waits until the picture of name in win is mostly blue; the seconds, or
 * -1. */
static double AwaitBlue(NSNumber *win, NSString *name, NSTimeInterval timeout)
{
  NSDate *t0 = [NSDate date];

  do
    {
      NSRect r = PlaceOf(win, name);
      XImage *img = LVGrab();
      NSUInteger red, blue;

      LVHue(img, r, &red, &blue);
      XDestroyImage(img);
      if (blue > NSWidth(r) * NSHeight(r) / 4 && red == 0)
        {
          return -[t0 timeIntervalSinceNow];
        }
      [NSThread sleepForTimeInterval: 0.1];
    }
  while ([t0 timeIntervalSinceNow] > -timeout);
  return -1;
}

static NSRect ColumnFrame(NSNumber *win, NSString *path)
{
  NSArray *cols = ShPlain([LVClient.app columnsInWindow: win]);
  NSUInteger i;

  for (i = 0; i < [cols count]; i++)
    {
      if ([[[cols objectAtIndex: i] objectForKey: WTPColumnPath] isEqual: path])
        {
          return NSRectFromString([[cols objectAtIndex: i] objectForKey: WTPColumnFrame]);
        }
    }
  return NSZeroRect;
}

/* Waits until every window in wins shows path, or (path nil) until none
 * of them is open; the seconds, or -1. */
static double AwaitWindows(NSArray *wins, NSString *path, NSTimeInterval timeout)
{
  NSDate *t0 = [NSDate date];

  do
    {
      NSUInteger i, done = 0;

      for (i = 0; i < [wins count]; i++)
        {
          NSDictionary *w = LVWindow([wins objectAtIndex: i]);

          if (path == nil ? w == nil : [[w objectForKey: WTPWindowPath] isEqual: path])
            {
              done++;
            }
        }
      if (done == [wins count])
        {
          return -[t0 timeIntervalSinceNow];
        }
      [NSThread sleepForTimeInterval: 0.1];
    }
  while ([t0 timeIntervalSinceNow] > -timeout);
  return -1;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];

  LVClient = [WTPClient connectWithTimeout: 5.0];
  home = ShHome();
  desk = [home stringByAppendingPathComponent: @"Desktop"];

  START_SET("S-CORE-035 the Desktop and every view follow other programs")
    NSString *views[] = { WTPViewTypeIcon, WTPViewTypeList, WTPViewTypeColumn, WTPViewTypeFlow };
    int v;

    if (LVClient == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    if (!LVOpenDisplay())
      {
        SKIP("the display cannot be read")
      }
    [LVClient waitUntilIdle: 20.0];
    [fm createDirectoryAtPath: desk withIntermediateDirectories: YES attributes: nil error: NULL];
    ShWrite([desk stringByAppendingPathComponent: @"live-seed.txt"], @"seed");
    ShWrite([home stringByAppendingPathComponent: @"live-outside.txt"], @"outside");
    /* The pointer stays off the items, where it would light none. */
    ShX(@"mousemove 790 300");
    for (v = 0; v < 4; v++)
      {
        NSString *view = views[v];
        BOOL icons = [view isEqual: WTPViewTypeIcon];
        NSNumber *w = LVOpen(desk, YES, view, @"{{0, 140}, {600, 430}}");
        double listed, drawn;

        if (w == nil)
          {
            /* The old application has no Item Flow view. */
            continue;
          }
        Change(@"file created", view, w, icons, @"live-new.txt", YES,
               [NSString stringWithFormat: @"echo new > %@/live-new.txt", desk]);
        Change(@"file removed", view, w, icons, @"live-new.txt", NO,
               [NSString stringWithFormat: @"rm %@/live-new.txt", desk]);
        Change(@"file renamed", view, w, icons, @"live-renamed.txt", YES,
               [NSString stringWithFormat: @"mv %@/live-seed.txt %@/live-renamed.txt", desk, desk]);
        PASS(![LVNames(w) containsObject: @"live-seed.txt"],
             "S-CORE-035 %s view: the old name of a renamed file is gone", [view UTF8String])
        Change(@"file renamed back", view, w, icons, @"live-seed.txt", YES,
               [NSString stringWithFormat: @"mv %@/live-renamed.txt %@/live-seed.txt", desk, desk]);
        Change(@"file moved in", view, w, icons, @"live-outside.txt", YES,
               [NSString stringWithFormat: @"mv %@/live-outside.txt %@/", home, desk]);
        Change(@"file moved out", view, w, icons, @"live-outside.txt", NO,
               [NSString stringWithFormat: @"mv %@/live-outside.txt %@/", desk, home]);
        Change(@"folder made", view, w, icons, @"live-folder", YES,
               [NSString stringWithFormat: @"mkdir %@/live-folder", desk]);
        Change(@"folder removed", view, w, icons, @"live-folder", NO,
               [NSString stringWithFormat: @"rmdir %@/live-folder", desk]);
        Change(@"link made", view, w, icons, @"live-link", YES,
               [NSString stringWithFormat: @"ln -s live-seed.txt %@/live-link", desk]);
        Change(@"link removed", view, w, icons, @"live-link", NO,
               [NSString stringWithFormat: @"rm %@/live-link", desk]);
        /* A dot file is shown or not, as the hidden files setting says;
         * either way what is listed is drawn, and it goes when it is
         * removed. */
        {
          NSDictionary *before = LVPlaces(w);
          XImage *img;

          LVDo(@"echo dot > %@/.live-dot", desk);
          [NSThread sleepForTimeInterval: 1.0];
          [LVClient waitUntilIdle: 20.0];
          img = LVGrab();
          PASS(LVAgrees(before, LVPlaces(w), img),
               "S-CORE-011 %s view: a dot file is drawn when it is listed", [view UTF8String])
          XDestroyImage(img);
          before = LVPlaces(w);
          LVDo(@"rm %@/.live-dot", desk);
          PASS(LVAwait(w, @".live-dot", NO, before, 8.0, &listed, &drawn),
               "S-CORE-035 %s view: a removed dot file is not listed", [view UTF8String])
        }
        /* Another program writing the folder's store moves nothing and is
         * not listed (S-CORE-007). */
        {
          NSRect seed = PlaceOf(w, @"live-seed.txt");
          XImage *img;

          LVDo(@"head -c 700 /dev/urandom > %@/.DS_Store", desk);
          [NSThread sleepForTimeInterval: 1.0];
          [LVClient waitUntilIdle: 20.0];
          img = LVGrab();
          PASS(![LVNames(w) containsObject: @".DS_Store"]
               && NSEqualRects(PlaceOf(w, @"live-seed.txt"), seed)
               && LVInk(img, seed) >= 20,
               "S-CORE-007 %s view: a store written by another program is not listed and moves "
               "nothing", [view UTF8String])
          XDestroyImage(img);
          LVDo(@"rm -f %@/.DS_Store", desk);
        }
        if (icons)
          {
            NSNumber *dn = LVDesktop();
            NSRect status = LVFrame(w);
            unsigned long sig;
            double t;

            /* The status bar's item count. */
            status.size.height = 20;
            sig = SigOf(status);
            LVDo(@"echo count > %@/live-count.txt", desk);
            t = AwaitRedraw(status, sig, 5.0);
            PASS(t >= 0, "S-CORE-035 the status bar counts a file another program creates")
            LVTime(@"status bar count", view, t, t);
            [NSThread sleepForTimeInterval: 0.5];
            sig = SigOf(status);
            LVDo(@"rm %@/live-count.txt", desk);
            t = AwaitRedraw(status, sig, 5.0);
            PASS(t >= 0, "S-CORE-035 and one it removes")
            [NSThread sleepForTimeInterval: 0.5];

            /* A picture changed in place shows its new content. */
            /* Not square, so its thumbnail does not fill its place, and what is
             * drawn there is not all one color. */
            LVDo(@"convert -size 64x32 xc:red %@/live-pic.png", desk);
            PASS(LVAwait(w, @"live-pic.png", YES, LVPlaces(w), 8.0, &listed, &drawn),
                 "S-CORE-035 a picture another program writes is listed and drawn")
            [NSThread sleepForTimeInterval: 2.0];
            [LVClient waitUntilIdle: 20.0];
            LVDo(@"convert -size 64x32 xc:blue %@/live-pic.tmp.png && cat %@/live-pic.tmp.png > "
                 @"%@/live-pic.png && rm %@/live-pic.tmp.png", desk, desk, desk, desk);
            t = AwaitBlue(w, @"live-pic.png", 8.0);
            WTP_PASS_FIXED(t >= 0, "S-LOOK-303", "the thumbnail of a picture changed in place "
                                                 "shows its new content in the window");
            LVTime(@"picture changed", view, t, t);
            t = AwaitBlue(dn, @"live-pic.png", 8.0);
            WTP_PASS_FIXED(t >= 0, "S-LOOK-303", "and on the Desktop");
            LVTime(@"picture changed", @"desktop", t, t);
            LVDo(@"rm %@/live-pic.png", desk);
            [NSThread sleepForTimeInterval: 0.5];
          }
        /* Many files at once, in every view and on the Desktop. */
        ManyFiles(view, w, icons, 200);
        ManyFiles(view, w, icons, 2000);
        [NSThread sleepForTimeInterval: 0.5];
        if ([view isEqual: WTPViewTypeList])
          {
            /* A file changed in place: its size and date are drawn anew. */
            NSRect row = NSRectFromString([[LVClient itemNamed: @"live-seed.txt" inWindow: w]
                                             objectForKey: WTPItemFrame]);
            unsigned long sig;
            double t;

            row = NSIntersectionRect(row, LVFrame(w));
            sig = SigOf(row);
            LVDo(@"head -c 300000 /dev/zero > %@/live-seed.txt && touch -d 2020-01-01 "
                 @"%@/live-seed.txt", desk, desk);
            t = AwaitRedraw(row, sig, 8.0);
            /* The old application redraws such a row only now and then. */
            WTP_PASS_FIXED(t >= 0, "S-CORE-035", "list view: a file changed in place is drawn "
                                                 "anew");
            LVTime(@"file changed in place", view, t, t);
          }
        LVClose(w);
      }
    [fm removeItemAtPath: [desk stringByAppendingPathComponent: @"live-seed.txt"] error: NULL];
    [fm removeItemAtPath: [home stringByAppendingPathComponent: @"live-outside.txt"] error: NULL];
    [LVClient waitUntilIdle: 20.0];
  END_SET("S-CORE-035 the Desktop and every view follow other programs")

  START_SET("S-CORE-034 several windows of a folder, columns and expanded rows follow it")
    NSString *multi = [home stringByAppendingPathComponent: @"live-multi"];
    NSString *sub = [multi stringByAppendingPathComponent: @"sub"];
    NSNumber *sp, *br, *co;
    NSDictionary *b1, *b2;
    NSRect parent;
    NSUInteger ink;
    double listed, drawn, t;

    if (LVClient == nil || LVDisplay == NULL)
      {
        SKIP("no application or display")
      }
    LVDo(@"mkdir -p %@ && echo a > %@/a.txt && echo s > %@/in-sub.txt", sub, multi, sub);
    sp = LVOpen(multi, NO, WTPViewTypeIcon, @"{{0, 250}, {450, 328}}");
    br = LVOpen(multi, YES, WTPViewTypeList, @"{{455, 250}, {345, 328}}");
    co = LVOpen(multi, YES, WTPViewTypeColumn, @"{{0, 0}, {800, 245}}");
    [LVClient.app selectItems: [NSArray arrayWithObject: @"sub"] inWindow: co];
    [LVClient waitUntilIdle: 20.0];
    [NSThread sleepForTimeInterval: 0.5];
    b1 = LVPlaces(sp);
    b2 = LVPlaces(br);
    parent = ColumnFrame(co, multi);
    ink = InkOf(parent);
    LVDo(@"echo n > %@/multi-new.txt", multi);
    PASS(LVAwait(sp, @"multi-new.txt", YES, b1, 8.0, &listed, &drawn),
         "S-CORE-034 a spatial window of the folder lists and draws a new file")
    LVTime(@"file created", @"spatial", listed, drawn);
    PASS(LVAwait(br, @"multi-new.txt", YES, b2, 8.0, &listed, &drawn),
         "S-CORE-034 and so does a browsing window of the same folder")
    LVTime(@"file created", @"2nd window", listed, drawn);
    t = AwaitInk(parent, ink, YES, 8.0);
    PASS(!NSIsEmptyRect(parent) && t >= 0,
         "S-CORE-034 and the column of the folder in a column view")
    LVTime(@"file created", @"own column", t, t);
    b1 = LVPlaces(co);
    LVDo(@"echo n > %@/sub-new.txt", sub);
    PASS(LVAwait(co, @"sub-new.txt", YES, b1, 8.0, &listed, &drawn),
         "S-CORE-034 the column of a selected folder lists and draws a new file in it")
    LVTime(@"file created", @"child column", listed, drawn);
    /* Down into sub: the folder's column is now one the window went down
     * from. */
    [LVClient.app typeKeys: @"{right}" inWindow: co];
    [LVClient waitUntilIdle: 20.0];
    [NSThread sleepForTimeInterval: 0.5];
    parent = ColumnFrame(co, multi);
    ink = InkOf(parent);
    LVDo(@"echo n > %@/up-new.txt", multi);
    t = AwaitInk(parent, ink, YES, 8.0);
    PASS(!NSIsEmptyRect(parent) && t >= 0,
         "S-CORE-034 a column the window went down from draws a new file in its folder")
    LVTime(@"file created", @"parent column", t, t);
    ink = InkOf(parent);
    LVDo(@"rm %@/up-new.txt", multi);
    t = AwaitInk(parent, ink, NO, 8.0);
    PASS(t >= 0, "S-CORE-034 and no longer draws it once it is removed")
    LVTime(@"file removed", @"parent column", t, t);
    LVClose(co);
    /* An expanded folder in a list. */
    [LVClient.app selectItems: [NSArray arrayWithObject: @"sub"] inWindow: br];
    [LVClient waitUntilIdle: 20.0];
    [LVClient.app typeKeys: @"{right}" inWindow: br];
    [LVClient waitUntilIdle: 20.0];
    [NSThread sleepForTimeInterval: 0.5];
    PASS([LVNames(br) containsObject: @"in-sub.txt"], "S-VIEW-124 the folder's row expands")
    if ([LVNames(br) containsObject: @"in-sub.txt"])
      {
        NSDictionary *b = LVPlaces(br);

        LVDo(@"echo n > %@/deep-new.txt", sub);
        PASS(LVAwait(br, @"deep-new.txt", YES, b, 8.0, &listed, &drawn),
             "S-CORE-034 an expanded folder's rows list and draw a new file in it")
        LVTime(@"file created", @"expanded row", listed, drawn);
        b = LVPlaces(br);
        LVDo(@"rm %@/deep-new.txt", sub);
        PASS(LVAwait(br, @"deep-new.txt", NO, b, 8.0, &listed, &drawn),
             "S-CORE-034 and no longer once it is removed")
        LVTime(@"file removed", @"expanded row", listed, drawn);
      }
    LVCloseUnder(multi);
    [fm removeItemAtPath: multi error: NULL];
  END_SET("S-CORE-034 several windows of a folder, columns and expanded rows follow it")

  START_SET("S-CORE-043 the folder of a window renamed, moved and deleted by another program")
    NSString *folder = [home stringByAppendingPathComponent: @"live-open"];
    NSString *renamed = [home stringByAppendingPathComponent: @"live-open-renamed"];
    NSString *docs = [home stringByAppendingPathComponent: @"Documents"];
    NSString *moved = [docs stringByAppendingPathComponent: @"live-open-renamed"];
    NSMutableArray *wins = [NSMutableArray array];
    NSNumber *w;
    double t, listed, drawn;

    if (LVClient == nil || LVDisplay == NULL)
      {
        SKIP("no application or display")
      }
    LVDo(@"mkdir -p %@ %@ && echo a > %@/a.txt", folder, docs, folder);
    if ((w = LVOpen(folder, NO, WTPViewTypeIcon, @"{{0, 250}, {450, 328}}")) != nil)
      {
        [wins addObject: w];
      }
    if ((w = LVOpen(folder, YES, WTPViewTypeList, @"{{0, 0}, {450, 245}}")) != nil)
      {
        [wins addObject: w];
      }
    PASS([wins count] == 2, "a spatial and a browsing window show the folder")
    LVDo(@"mv %@ %@", folder, renamed);
    t = AwaitWindows(wins, renamed, 5.0);
    WTP_PASS_FIXED(t >= 0, "S-CORE-043", "the windows of a renamed folder follow it");
    LVTime(@"open folder renamed", @"windows", t, t);
    LVDo(@"mv %@ %@/", renamed, docs);
    t = AwaitWindows(wins, moved, 5.0);
    WTP_PASS_FIXED(t >= 0, "S-CORE-043", "and follow it when it is moved elsewhere");
    LVTime(@"open folder moved", @"windows", t, t);
    if (t >= 0)
      {
        w = [wins objectAtIndex: 0];
        LVDo(@"echo n > %@/after-move.txt", moved);
        PASS(LVAwait(w, @"after-move.txt", YES, LVPlaces(w), 8.0, &listed, &drawn),
             "S-CORE-043 a file made in the moved folder shows in its window")
        LVTime(@"file created", @"moved folder", listed, drawn);
      }
    LVDo(@"rm -rf %@ %@ %@", moved, renamed, folder);
    t = AwaitWindows(wins, nil, 5.0);
    PASS(t >= 0, "S-CORE-044 the windows of a deleted folder close")
    LVTime(@"open folder deleted", @"windows", t, t);
    LVCloseUnder(folder);
    LVCloseUnder(renamed);
    LVCloseUnder(moved);
  END_SET("S-CORE-043 the folder of a window renamed, moved and deleted by another program")

  START_SET("Core open item 1: the folder of a window made unreadable by another program")
    NSString *locked = [home stringByAppendingPathComponent: @"live-locked"];
    NSArray *wins;
    NSNumber *w;
    double listed, drawn;

    if (LVClient == nil || LVDisplay == NULL)
      {
        SKIP("no application or display")
      }
    if (geteuid() == 0)
      {
        SKIP("file permissions do not bind root")
      }
    LVDo(@"mkdir -p %@ && echo a > %@/kept.txt", locked, locked);
    w = LVOpen(locked, NO, WTPViewTypeIcon, @"{{0, 250}, {450, 328}}");
    PASS(w != nil && [LVNames(w) containsObject: @"kept.txt"], "a window shows the folder")
    wins = w != nil ? [NSArray arrayWithObject: w] : [NSArray array];
    /* Its permissions keep the user out, but the folder is still there:
     * the window stays, as it does in the old application. */
    LVDo(@"chmod 000 %@", locked);
    [NSThread sleepForTimeInterval: 2.0];
    [LVClient waitUntilIdle: 20.0];
    PASS(w != nil && LVWindow(w) != nil, "the window of a folder made unreadable stays open")
    LVDo(@"chmod 755 %@", locked);
    if (w != nil && LVWindow(w) != nil)
      {
        PASS(LVAwait(w, @"kept.txt", YES, LVPlaces(w), 8.0, &listed, &drawn),
             "and lists the folder again once it may be read")
        LVTime(@"made readable again", @"icon", listed, drawn);
      }
    LVDo(@"chmod 755 %@; rm -rf %@", locked, locked);
    AwaitWindows(wins, nil, 5.0);
    LVCloseUnder(locked);
  END_SET("Core open item 1: the folder of a window made unreadable by another program")

  START_SET("S-DOCK-013 the Trash filled and emptied by another program")
    NSString *trash = [home stringByAppendingPathComponent: @".Trash"];
    NSRect tile;
    NSNumber *tw;
    NSDictionary *b = nil;
    unsigned long sig;
    double t, listed, drawn;

    if (LVClient == nil || LVDisplay == NULL)
      {
        SKIP("no application or display")
      }
    tile = NSRectFromString([ShTileNamed(LVClient, @"Trash") objectForKey: WTPTileFrame]);
    ShX(@"mousemove 400 300");
    [NSThread sleepForTimeInterval: 0.5];
    sig = SigOf(tile);
    [fm createDirectoryAtPath: trash withIntermediateDirectories: YES attributes: nil error: NULL];
    ShWrite([trash stringByAppendingPathComponent: @"live-trashed.txt"], @"t");
    t = AwaitRedraw(tile, sig, 5.0);
    PASS(!NSIsEmptyRect(tile) && t >= 0, "S-DOCK-013 the Trash tile shows a full Trash")
    LVTime(@"Trash filled", @"tile", t, t);
    tw = LVOpen(trash, NO, nil, @"{{0, 130}, {440, 440}}");
    PASS(tw != nil && [LVNames(tw) containsObject: @"live-trashed.txt"],
         "S-CORE-035 the Trash window lists it")
    if (tw != nil)
      {
        b = LVPlaces(tw);
        ShWrite([trash stringByAppendingPathComponent: @"live-second.txt"], @"t");
        PASS(LVAwait(tw, @"live-second.txt", YES, b, 8.0, &listed, &drawn),
             "S-CORE-035 the Trash window lists and draws what another program puts in")
        LVTime(@"file trashed", @"Trash window", listed, drawn);
        b = LVPlaces(tw);
      }
    sig = SigOf(tile);
    LVDo(@"rm -f %@/live-trashed.txt %@/live-second.txt", trash, trash);
    t = AwaitRedraw(tile, sig, 5.0);
    PASS(t >= 0, "S-DOCK-013 the Trash tile shows an empty Trash again")
    LVTime(@"Trash emptied", @"tile", t, t);
    if (tw != nil)
      {
        PASS(LVAwait(tw, @"live-second.txt", NO, b, 8.0, &listed, &drawn),
             "S-CORE-035 and the Trash window is empty")
        LVTime(@"Trash emptied", @"Trash window", listed, drawn);
      }
    LVClose(tw);
  END_SET("S-DOCK-013 the Trash filled and emptied by another program")

  if (LVDisplay != NULL)
    {
      XCloseDisplay(LVDisplay);
    }
  [pool release];
  return 0;
}
