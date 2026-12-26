/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_DiskImages.m - disk images and removable volumes, driven with real
 * pointer input (xdotool): a double click on a disc image mounts it
 * (S-PLAT-609), the volume shows on the desktop and in a window, and it
 * goes again by every route the application offers to eject it: Eject in
 * the context menu of its icon, File > Eject, and a drag onto the Trash
 * tile of the Dock, which offers Eject for a volume (S-OPS-407,
 * S-PLAT-606, S-PLAT-608).  The same routes are taken for a writable disk,
 * which the sidebar lists too (S-VIEW-372), as it lists the disc image.
 * The writable disk is offered Format Disk, which asks first with Cancel
 * as the default; the disc image never is (S-ISO-501, S-ISO-502).
 *
 * Mounting is done by the application as the user (FUSE), but the test
 * keeps every mount away from the rest of the system and needs a disk the
 * user may unmount and mount again, which takes root to set up; so it runs
 * only under Tests/run-disk-images.sh, which sets WTP_DISK_IMAGES, and
 * skips everywhere else. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"
#import "DragSupport.h"

static int height;

static NSNumber *DesktopNumber(WTPClient *client)
{
  NSArray *desks = ShWindowsOfKind(client, WTPKindDesktop);

  return [desks count] > 0 ? [[desks objectAtIndex: 0] objectForKey: WTPWindowNumber] : nil;
}

/* The middle of the icon of an item, in X coordinates (y down). */
static NSPoint IconPoint(NSDictionary *item)
{
  NSRect r = NSRectFromString([item objectForKey: WTPItemIconFrame]);

  return NSMakePoint(NSMidX(r), height - NSMidY(r));
}

static NSString *ItemPoint(NSDictionary *item)
{
  NSRect r = NSRectFromString([item objectForKey: WTPItemFrame]);

  return NSStringFromPoint(NSMakePoint(NSMidX(r), NSMidY(r)));
}

static void Shot(NSString *name);

static void DoubleClick(NSDictionary *item)
{
  NSPoint p = IconPoint(item);
  static int n;

  NSLog(@"double click %@ at %@", [item objectForKey: WTPItemName], NSStringFromPoint(p));
  Shot([NSString stringWithFormat: @"dbl-%d", n++]);

  ShX([NSString stringWithFormat: @"mousemove %d %d", (int)p.x, (int)p.y]);
  [NSThread sleepForTimeInterval: 0.3];
  ShX(@"click --repeat 2 --delay 120 1");
}

/* The item named name in window, waiting up to timeout seconds for it to be
 * there (present) or gone. */
static NSDictionary *WaitItem(WTPClient *client, NSNumber *window, NSString *name, BOOL present,
                              NSTimeInterval timeout)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: timeout];
  NSDictionary *item;

  do
    {
      item = ShItemNamed(client, window, name);
      if ((item != nil) == present)
        {
          return item;
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  while ([until timeIntervalSinceNow] > 0);
  return item;
}

/* The line of /proc/self/mounts for the mount point, or nil. */
static NSString *MountLine(NSString *point)
{
  NSString *table = [NSString stringWithContentsOfFile: @"/proc/self/mounts"
                                              encoding: NSUTF8StringEncoding
                                                 error: NULL];
  NSString *escaped = [point stringByReplacingOccurrencesOfString: @" " withString: @"\\040"];
  NSArray *lines = [table componentsSeparatedByString: @"\n"];
  NSUInteger i;

  for (i = 0; i < [lines count]; i++)
    {
      NSArray *fields = [[lines objectAtIndex: i] componentsSeparatedByString: @" "];

      if ([fields count] > 2 && [[fields objectAtIndex: 1] isEqual: escaped])
        {
          return [lines objectAtIndex: i];
        }
    }
  return nil;
}

static BOOL WaitUnmounted(NSString *point, NSTimeInterval timeout)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: timeout];

  while (MountLine(point) != nil && [until timeIntervalSinceNow] > 0)
    {
      [NSThread sleepForTimeInterval: 0.2];
    }
  return MountLine(point) == nil;
}

/* The viewer windows showing point or a folder inside it. */
static NSArray *ViewersOn(WTPClient *client, NSString *point)
{
  NSMutableArray *found = [NSMutableArray array];
  NSArray *viewers = ShWindowsOfKind(client, WTPKindViewer);
  NSUInteger i;

  for (i = 0; i < [viewers count]; i++)
    {
      NSString *path = [[viewers objectAtIndex: i] objectForKey: WTPWindowPath];

      if ([path isEqual: point] || [path hasPrefix: [point stringByAppendingString: @"/"]])
        {
          [found addObject: [viewers objectAtIndex: i]];
        }
    }
  return found;
}

static NSArray *WaitViewersGone(WTPClient *client, NSString *point, NSTimeInterval timeout)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: timeout];
  NSArray *left = ViewersOn(client, point);

  while ([left count] > 0 && [until timeIntervalSinceNow] > 0)
    {
      [NSThread sleepForTimeInterval: 0.2];
      left = ViewersOn(client, point);
    }
  return left;
}

/* Answers every modal panel with OK; YES when there was one. */
static BOOL AnswerAlerts(WTPClient *client, NSTimeInterval timeout)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: timeout];
  BOOL seen = NO;

  do
    {
      NSArray *windows = ShWindows(client);
      NSUInteger i;

      for (i = 0; i < [windows count]; i++)
        {
          if ([[[windows objectAtIndex: i] objectForKey: WTPWindowModal] boolValue])
            {
              seen = YES;
              [client.app pressButton: @"OK"
                             inWindow: [[windows objectAtIndex: i] objectForKey: WTPWindowNumber]];
              [NSThread sleepForTimeInterval: 0.5];
            }
        }
      if (seen)
        {
          return YES;
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  while ([until timeIntervalSinceNow] > 0);
  return NO;
}

/* The logs of the run (run-contract.sh keeps them), else the temporary
 * folder. */
static NSString *Keep(NSString *name)
{
  NSString *keep = [[[NSProcessInfo processInfo] environment] objectForKey: @"CONTRACT_KEEP"];

  return [keep length] > 0 ? [keep stringByAppendingPathComponent: name]
                           : [NSTemporaryDirectory() stringByAppendingPathComponent: name];
}

/* A picture of the screen, kept with the logs, for a failure to be read. */
static void Shot(NSString *name)
{
  ShSh([NSString stringWithFormat: @"import -window root '%@'",
                 Keep([NSString stringWithFormat: @"wtp-%@.png", name])], NULL);
}

/* Drags the desktop icon of item onto the Trash tile with the pointer and
 * releases it there. */
static void DragToTrash(WTPClient *client, NSDictionary *item)
{
  NSRect tile = NSRectFromString([ShTileNamed(client, @"Trash") objectForKey: WTPTileFrame]);
  NSRect icon = NSRectFromString([item objectForKey: WTPItemIconFrame]);
  NSPoint to = NSMakePoint(NSMidX(tile), NSMidY(tile));

  DGPressAndMove(NSMakePoint(NSMidX(icon), NSMidY(icon)), to);
  /* Resting on the tile, as a hand would before letting go. */
  DGMoveTo(to, NSMakePoint(to.x + 2, to.y));
  [NSThread sleepForTimeInterval: 0.6];
  Shot(@"over-trash");
  DGRelease();
  /* Away from the Dock, which magnifies under the pointer. */
  ShX(@"mousemove 400 200");
}

static NSUInteger TrashCount(void)
{
  NSArray *all = [[NSFileManager defaultManager]
      contentsOfDirectoryAtPath: [ShHome() stringByAppendingPathComponent: @".Trash"]
                          error: NULL];
  NSUInteger i, n = 0;

  for (i = 0; i < [all count]; i++)
    {
      if (![[all objectAtIndex: i] hasPrefix: @".DS_Store"])
        {
          n++;
        }
    }
  return n;
}

/* Ejects the volume named name by route, one of "context", "menu",
 * "trash"; answers whether the route was there to take. */
static BOOL Eject(WTPClient *client, NSNumber *dn, NSString *name, NSString *route)
{
  NSDictionary *item = ShItemNamed(client, dn, name);

  if (item == nil)
    {
      return NO;
    }
  if ([route isEqual: @"context"])
    {
      NSArray *titles = [ShPlain([client.app contextMenuItemsAtPoint: ItemPoint(item)
                                                            inWindow: dn]) valueForKey: WTPMenuTitle];

      if (![titles containsObject: @"Eject"])
        {
          return NO;
        }
      return [WTPClient succeeded: [client.app performContextMenuItem: @"Eject"
                                                              atPoint: ItemPoint(item)
                                                             inWindow: dn]];
    }
  if ([route isEqual: @"menu"])
    {
      NSDictionary *answer;

      [client.app selectItems: [NSArray arrayWithObject: name] inWindow: dn];
      [client waitUntilIdle: 10.0];
      answer = [client.app performMenuItem: @"File > Eject"];
      return [WTPClient succeeded: answer] && [[answer objectForKey: WTPKeyEnabled] boolValue];
    }
  DragToTrash(client, item);
  return YES;
}

/* Grabs the sidebar of the window frame (screen coordinates) into file. */
static void GrabSidebar(NSRect frame, NSString *file)
{
  int top = height - (int)NSMaxY(frame);

  ShSh([NSString stringWithFormat: @"import -window root png:- | "
                                   @"convert - -crop 160x%d+%d+%d +repage '%@'",
                 (int)NSHeight(frame) - 100, (int)NSMinX(frame) + 4, top + 60, file], NULL);
}

/* The middle of the eject button in the row of the grab that starts at
 * top (both in the grab's own coordinates): the rightmost ink of the row,
 * clear of its title; -1 when there is none. */
static int EjectButtonX(NSString *grab, int top)
{
  NSString *out = ShSh([NSString stringWithFormat:
      @"convert '%@' -crop 50x16+108+%d +repage -colorspace Gray -threshold 70%% -negate "
      @"-format '%%@' info:", grab, top + 1], NULL);
  NSArray *parts = [out componentsSeparatedByCharactersInSet:
                          [NSCharacterSet characterSetWithCharactersInString: @"x+"]];

  if ([parts count] != 4 || [[parts objectAtIndex: 0] intValue] <= 1)
    {
      return -1;
    }
  return 108 + [[parts objectAtIndex: 2] intValue] + [[parts objectAtIndex: 0] intValue] / 2;
}

/* The top of the first row (in X coordinates) where two grabs of the
 * sidebar differ, or -1 when they are the same. */
static int FirstDifference(NSString *a, NSString *b, NSRect frame)
{
  NSString *out = ShSh([NSString stringWithFormat:
      @"convert '%@' '%@' -compose difference -composite -colorspace Gray -threshold 8%% "
      @"-format '%%@' info:", a, b], NULL);
  NSArray *parts = [out componentsSeparatedByCharactersInSet:
                          [NSCharacterSet characterSetWithCharactersInString: @"x+"]];

  /* "WxH+X+Y"; an empty difference trims to "0x0+0+0" or 1x1. */
  if ([parts count] != 4 || [[parts objectAtIndex: 0] intValue] <= 1)
    {
      return -1;
    }
  return height - (int)NSMaxY(frame) + 60 + [[parts objectAtIndex: 3] intValue];
}

/* How many pixels differ between the icons of two desktop items, as the
 * screen shows them. */
static long IconDifference(NSDictionary *one, NSDictionary *other)
{
  NSString *shot = Keep(@"wtp-icons.png");
  NSRect a = NSRectFromString([one objectForKey: WTPItemIconFrame]);
  NSRect b = NSRectFromString([other objectForKey: WTPItemIconFrame]);
  NSString *out;

  ShSh([NSString stringWithFormat: @"import -window root '%@'", shot], NULL);
  out = ShSh([NSString stringWithFormat:
      @"compare -metric AE -fuzz 15%% '%@[%dx%d+%d+%d]' '%@[%dx%d+%d+%d]' null: 2>&1",
      shot, (int)NSWidth(a), (int)NSHeight(a), (int)NSMinX(a), height - (int)NSMaxY(a),
      shot, (int)NSWidth(a), (int)NSHeight(a), (int)NSMinX(b), height - (int)NSMaxY(b)], NULL);
  return [out length] > 0 ? (long)[out doubleValue] : -1;
}

/* Brings the window to the front (the test protocol makes it key) and
 * lets it draw. */
static void Raise(WTPClient *client, NSNumber *window)
{
  NSRect frame = NSRectFromString([[client windowNumbered: window] objectForKey: WTPWindowFrame]);

  [client.app selectItems: [NSArray array] inWindow: window];
  [client waitUntilIdle: 10.0];
  /* A click on the home folder's row of the sidebar as well, which the
   * window shows already: a sidebar draws its selection differently while
   * it does not have the keyboard, and the grabs compare it. */
  ShX([NSString stringWithFormat: @"mousemove %d %d click 1 mousemove 400 200",
                (int)NSMinX(frame) + 70, height - (int)NSMaxY(frame) + 60 + 52]);
  [client waitUntilIdle: 10.0];
  [NSThread sleepForTimeInterval: 0.5];
}

/* Whether the sidebar of window shows again what it showed in the grab
 * before, within a few seconds. */
static BOOL SidebarBack(WTPClient *client, NSNumber *window, NSRect frame, NSString *before,
                        NSString *grab)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 5.0];

  do
    {
      Raise(client, window);
      GrabSidebar(frame, grab);
      if (FirstDifference(before, grab, frame) < 0)
        {
          return YES;
        }
    }
  while ([until timeIntervalSinceNow] > 0);
  return NO;
}

/* The first row of the screen where the sidebar of window differs from
 * the grab before (a row was added there), within a few seconds; -1 when
 * it stays the same. */
static int SidebarAdded(WTPClient *client, NSNumber *window, NSRect frame, NSString *before,
                        NSString *grab)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 5.0];
  int row;

  do
    {
      Raise(client, window);
      GrabSidebar(frame, grab);
      row = FirstDifference(before, grab, frame);
      if (row >= 0)
        {
          return row;
        }
    }
  while ([until timeIntervalSinceNow] > 0);
  return -1;
}

/* Presses the eject button of the sidebar row of window that starts at
 * the screen row row, as the grab shows it; NO when the row has none. */
static BOOL SidebarEject(WTPClient *client, NSNumber *window, NSRect frame, NSString *grab,
                         int row)
{
  int x = row >= 0 ? EjectButtonX(grab, row - (height - (int)NSMaxY(frame) + 60)) : -1;

  if (x <= 0)
    {
      return NO;
    }
  Raise(client, window);
  ShX([NSString stringWithFormat: @"mousemove %d %d click 1 mousemove 400 200",
                (int)NSMinX(frame) + 4 + x, row + 9]);
  return YES;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSDictionary *env = [[NSProcessInfo processInfo] environment];
  WTPClient *client = nil;
  NSString *desk = [ShHome() stringByAppendingPathComponent: @"Desktop"];
  NSString *iso = [desk stringByAppendingPathComponent: @"wtp.iso"];
  NSString *fat = [desk stringByAppendingPathComponent: @"wtpfat.img"];
  NSNumber *dn = nil;
  BOOL ready = NO;

  if ([env objectForKey: @"WTP_DISK_IMAGES"] != nil)
    {
      client = [WTPClient connectWithTimeout: 3.0];
    }
  if (client != nil)
    {
      NSString *src = ShFixture(@"isosrc");
      NSString *maker = [ShSh(@"command -v genisoimage || command -v mkisofs", NULL)
          stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];

      height = [[[ShX(@"getdisplaygeometry") componentsSeparatedByString: @" "] lastObject] intValue];
      ShWrite([src stringByAppendingPathComponent: @"hello.txt"], @"hello");
      ShWrite([src stringByAppendingPathComponent: @"inner/deep.txt"], @"deep");
      [fm createDirectoryAtPath: [desk stringByAppendingPathComponent: @"wtp-folder"]
          withIntermediateDirectories: YES attributes: nil error: NULL];
      ShSh([NSString stringWithFormat: @"'%@' -quiet -V WTPISO -r -J -o '%@' '%@' && "
                                       @"/sbin/mkfs.vfat -n WTPFAT -C '%@' 1024 || "
                                       @"/usr/sbin/mkfs.vfat -n WTPFAT -C '%@' 1024",
                     maker, iso, src, fat, fat], NULL);
      [fm removeItemAtPath: src error: NULL];
      [client waitUntilIdle: 20.0];
      dn = DesktopNumber(client);
      ready = dn != nil && height > 0 && [fm fileExistsAtPath: iso] && [fm fileExistsAtPath: fat]
              && WaitItem(client, dn, @"wtp.iso", YES, 10.0) != nil
              && WaitItem(client, dn, @"wtp-folder", YES, 10.0) != nil;
    }

  START_SET("a disc image opens with a double click and ejects by every route")
    NSArray *routes = [NSArray arrayWithObjects: @"context", @"menu", @"trash", @"sidebar", nil];
    NSString *before = Keep(@"wtp-iso-side-before.png");
    NSString *after = Keep(@"wtp-iso-side-mounted.png");
    NSString *gone = Keep(@"wtp-iso-side-ejected.png");
    NSDictionary *volume = nil;
    NSString *point = nil;
    NSNumber *side = nil;
    NSRect frame = NSZeroRect;
    NSUInteger r;

    if ([env objectForKey: @"WTP_DISK_IMAGES"] == nil)
      {
        SKIP("needs the mounts of Tests/run-disk-images.sh (WTP_DISK_IMAGES)")
      }
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    PASS(ready, "the desktop shows the disc image made for the test")
    /* A browsing window on the home folder for the whole set, whose
     * sidebar is grabbed without the image, with it and after each eject;
     * it stays clear of the desktop icons and of the Dock. */
    side = [[client.app openFolder: ShHome() newBrowser: YES] objectForKey: WTPKeyWindow];
    [client waitUntilIdle: 10.0];
    [client.app setFrame: @"{{20, 70}, {520, 500}}" ofWindow: side];
    [client waitUntilIdle: 10.0];
    frame = NSRectFromString([[client windowNumbered: side] objectForKey: WTPWindowFrame]);
    Raise(client, side);
    Raise(client, side);
    GrabSidebar(frame, before);
    for (r = 0; r < [routes count]; r++)
      {
        NSString *route = [routes objectAtIndex: r];
        NSDictionary *viewer;
        NSArray *left;
        NSUInteger trashed = TrashCount();
        BOOL taken;
        int row;

        DoubleClick(ShItemNamed(client, dn, @"wtp.iso"));
        volume = WaitItem(client, dn, @"wtp", YES, 20.0);
        point = [volume objectForKey: WTPItemPath];
        PASS(volume != nil && [MountLine(point) rangeOfString: @" fuse.fuseiso "].location != NSNotFound,
             "S-PLAT-609 a double click on a disc image mounts it and the desktop shows the volume "
             "(%s, %s)", WTPStr(point), WTPStr(MountLine(point)))
        viewer = point != nil ? ShViewerFor(client, point, 15.0) : nil;
        PASS(viewer != nil, "S-PLAT-609 a window opens on the mounted volume (windows: %s)",
             WTPStr([ShWindowsOfKind(client, WTPKindViewer) valueForKey: WTPWindowPath]))
        if (volume == nil || viewer == nil)
          {
            break;
          }
        [client waitUntilIdle: 10.0];
        if (r == 0)
          {
            NSArray *menu = [ShPlain([client.app contextMenuItemsAtPoint: ItemPoint(volume)
                                                                inWindow: dn])
                              valueForKey: WTPMenuTitle];

            PASS([menu containsObject: @"Eject"] && ![menu containsObject: @"Format Disk..."],
                 "S-ISO-501 a disc image is never offered Format Disk (%s)", WTPStr(menu))
          }
        {
          long d = IconDifference(ShItemNamed(client, dn, @"wtp"),
                                  ShItemNamed(client, dn, @"wtp-folder"));

          PASS(d > 300, "S-DESK-050 %s: the desktop shows the volume with a disc's picture, not "
                        "a folder's (%ld pixels differ)", [route UTF8String], d)
        }
        PASS(WaitItem(client, [viewer objectForKey: WTPWindowNumber], @"hello.txt", YES, 5.0) != nil
             && ShItemNamed(client, [viewer objectForKey: WTPWindowNumber], @"inner") != nil,
             "the window shows the files of the image (%s)",
             WTPStr([ShItems(client, [viewer objectForKey: WTPWindowNumber]) valueForKey: WTPItemName]))
        PASS([[NSString stringWithContentsOfFile: [point stringByAppendingPathComponent: @"inner/deep.txt"]
                                        encoding: NSUTF8StringEncoding
                                           error: NULL] isEqual: @"deep"],
             "the files of the image read as they were written")
        row = SidebarAdded(client, side, frame, before, after);
        WTP_PASS_FIXED(row >= 0, "S-VIEW-372",
                       "%s: the sidebar lists the mounted disc image", [route UTF8String]);
        if (row >= 0 && r == 0)
          {
            /* The new row is the image's: a click on it shows the image. */
            ShX([NSString stringWithFormat: @"mousemove %d %d click 1 mousemove 400 200",
                          (int)NSMinX(frame) + 70, row + 9]);
            [NSThread sleepForTimeInterval: 1.0];
            [client waitUntilIdle: 10.0];
            PASS([[[client windowNumbered: side] objectForKey: WTPWindowPath] isEqual: point],
                 "S-VIEW-372 the new row of the sidebar is the disc image (%s)",
                 WTPStr([[client windowNumbered: side] objectForKey: WTPWindowPath]))
            [client.app performMenuItem: @"Go > Home"];
            [client waitUntilIdle: 10.0];
          }
        /* The drag starts on the desktop icon, which the window would
         * cover; the other routes eject with the window open. */
        if ([route isEqual: @"trash"])
          {
            [client.app closeWindow: [viewer objectForKey: WTPWindowNumber]];
            [client waitUntilIdle: 10.0];
          }
        if ([route isEqual: @"sidebar"])
          {
            taken = SidebarEject(client, side, frame, after, row);
            WTP_PASS_FIXED(taken, "S-VIEW-372",
                           "the sidebar row of the disc image has an eject button");
            if (!taken)
              {
                taken = Eject(client, dn, @"wtp", @"context");
              }
          }
        else
          {
            taken = Eject(client, dn, @"wtp", route);
          }
        if ([route isEqual: @"menu"])
          {
            WTP_PASS_FIXED(taken, "S-PLAT-607",
                           "File > Eject is there and enabled for a selected volume");
            if (!taken)
              {
                taken = Eject(client, dn, @"wtp", @"context");
              }
          }
        else if (![route isEqual: @"sidebar"])
          {
            PASS(taken, "%s: Eject is offered for the volume", [route UTF8String])
          }
        PASS(WaitUnmounted(point, 15.0), "%s: the image is unmounted (%s)", [route UTF8String],
             WTPStr(MountLine(point)))
        PASS(WaitItem(client, dn, @"wtp", NO, 10.0) == nil,
             "%s: the volume leaves the desktop", [route UTF8String])
        left = WaitViewersGone(client, point, 10.0);
        PASS([left count] == 0, "S-PLAT-608 %s: no window shows the volume any more (%s)",
             [route UTF8String], WTPStr([left valueForKey: WTPWindowPath]))
        if ([route isEqual: @"trash"])
          {
            PASS(TrashCount() == trashed, "the volume is ejected, not put into the Trash")
          }
        PASS(!AnswerAlerts(client, 1.0), "%s: an eject the user asked for raises no alert",
             [route UTF8String])
        PASS(ShItemNamed(client, dn, @"wtp.iso") != nil, "the image file stays on the desktop")
        PASS(SidebarBack(client, side, frame, before, gone),
             "S-VIEW-372 %s: the sidebar no longer lists the disc image", [route UTF8String])
        [client waitUntilIdle: 10.0];
      }
    if (side != nil)
      {
        [client.app closeWindow: side];
        [client waitUntilIdle: 10.0];
      }
  END_SET("a disc image opens with a double click and ejects by every route")

  START_SET("a disc image opened from a folder window, and taken away from outside")
    NSString *folder = [ShHome() stringByAppendingPathComponent: @"wtp-images"];
    NSDictionary *window, *volume;
    NSNumber *wn;
    NSString *point;
    NSArray *left;

    if (!ready)
      {
        SKIP("no application or no disk images (see the first set)")
      }
    /* A folder of its own: a window on the Desktop folder places the icons
     * where the desktop has them, out of its sight. */
    [fm createDirectoryAtPath: folder withIntermediateDirectories: YES attributes: nil error: NULL];
    [fm copyItemAtPath: iso toPath: [folder stringByAppendingPathComponent: @"wtpcopy.iso"]
                 error: NULL];
    window = [client.app openFolder: folder newBrowser: NO];
    wn = [window objectForKey: WTPKeyWindow];
    [client waitUntilIdle: 10.0];
    [client.app setFrame: @"{{40, 160}, {500, 380}}" ofWindow: wn];
    [client.app setViewType: WTPViewTypeIcon ofWindow: wn];
    [client waitUntilIdle: 10.0];
    PASS([[WaitItem(client, wn, @"wtpcopy.iso", YES, 10.0) objectForKey: WTPItemVisible] boolValue],
         "the folder window shows the image")
    DoubleClick(ShItemNamed(client, wn, @"wtpcopy.iso"));
    volume = WaitItem(client, dn, @"wtpcopy", YES, 20.0);
    point = [volume objectForKey: WTPItemPath];
    PASS(volume != nil && MountLine(point) != nil,
         "S-PLAT-609 a double click on the image in a folder window mounts it (%s)", WTPStr(point))
    PASS(point != nil && ShViewerFor(client, point, 15.0) != nil,
         "S-PLAT-609 and a window opens on it (windows: %s)",
         WTPStr([ShWindowsOfKind(client, WTPKindViewer) valueForKey: WTPWindowPath]))
    if (point != nil)
      {
        /* Unmounted by another program: the application only learns of it. */
        ShSh([NSString stringWithFormat: @"fusermount3 -u '%@' || fusermount -u '%@'", point, point],
             NULL);
        PASS(WaitUnmounted(point, 10.0), "the image is unmounted from outside")
        AnswerAlerts(client, 3.0);
        PASS(WaitItem(client, dn, @"wtpcopy", NO, 10.0) == nil,
             "S-PLAT-608 a volume unmounted from outside leaves the desktop")
        left = WaitViewersGone(client, point, 10.0);
        PASS([left count] == 0, "S-PLAT-608 and its windows close (%s)",
             WTPStr([left valueForKey: WTPWindowPath]))
      }
    [client.app closeWindow: wn];
    [client waitUntilIdle: 10.0];
    [fm removeItemAtPath: folder error: NULL];
  END_SET("a disc image opened from a folder window, and taken away from outside")

  START_SET("an image no tool can mount")
    NSString *before;

    if (!ready)
      {
        SKIP("no application or no disk images (see the first set)")
      }
    before = [NSString stringWithContentsOfFile: @"/proc/self/mounts"
                                       encoding: NSUTF8StringEncoding
                                          error: NULL];
    DoubleClick(ShItemNamed(client, dn, @"wtpfat.img"));
    PASS(AnswerAlerts(client, 20.0),
         "S-PLAT-609 an image that cannot be mounted is answered with an alert")
    PASS([[NSString stringWithContentsOfFile: @"/proc/self/mounts"
                                    encoding: NSUTF8StringEncoding
                                       error: NULL] isEqual: before]
         && WaitItem(client, dn, @"wtpfat", NO, 1.0) == nil,
         "and nothing is mounted")
    [client waitUntilIdle: 10.0];
  END_SET("an image no tool can mount")

  START_SET("Format Disk is offered for a writable disk and asks first")
    NSString *disk = [env objectForKey: @"WTP_DISK_VOLUME"];
    NSString *name = [disk lastPathComponent];
    NSDictionary *volume;
    NSArray *titles;
    NSNumber *panel = nil;
    NSUInteger at, eject, info;
    NSDate *until;
    BOOL closed;

    /* The disc image of the first set is not needed here. */
    if (client == nil || DesktopNumber(client) == nil || disk == nil)
      {
        SKIP("no application or no disk (see the first set)")
      }
    volume = WaitItem(client, DesktopNumber(client), name, YES, 10.0);
    titles = volume == nil ? nil
      : [ShPlain([client.app contextMenuItemsAtPoint: ItemPoint(volume) inWindow: dn])
          valueForKey: WTPMenuTitle];
    at = [titles indexOfObject: @"Format Disk..."];
    eject = [titles indexOfObject: @"Eject"];
    info = [titles indexOfObject: @"Get Info"];
    PASS(at != NSNotFound && eject != NSNotFound && info != NSNotFound && eject < at && at < info,
         "S-ISO-501 the context menu of a writable disk offers Format Disk... between Eject and "
         "Get Info (%s, %s)", WTPStr(titles), WTPStr(volume))
    if (at == NSNotFound)
      {
        SKIP("no Format Disk to choose")
      }
    PASS([WTPClient succeeded: [client.app performContextMenuItem: @"Format Disk..."
                                                          atPoint: ItemPoint(volume)
                                                         inWindow: dn]],
         "Format Disk... is chosen")
    until = [NSDate dateWithTimeIntervalSinceNow: 10.0];
    while (panel == nil && [until timeIntervalSinceNow] > 0)
      {
        NSArray *windows = ShWindows(client);
        NSUInteger k;

        for (k = 0; k < [windows count]; k++)
          {
            if ([[[windows objectAtIndex: k] objectForKey: WTPWindowModal] boolValue])
              {
                panel = [[windows objectAtIndex: k] objectForKey: WTPWindowNumber];
              }
          }
        usleep(100000);
      }
    /* The old application gives up without a word on a loop device. */
    WTP_PASS_FIXED(panel != nil, "S-ISO-502", "an alert asks before the disk is erased");
    if (panel != nil)
      {
        NSString *said = ShSh(@"grep -ah 'EauAlertPanel runModal' "
                              @"\"$CONTRACT_KEEP\"/Contract-Shell*app.log | tail -n 1", NULL);

        if ([said length] > 0)
          {
            WTP_PASS_FIXED([said rangeOfString: @"Format"].location != NSNotFound
                           && [said rangeOfString: name].location != NSNotFound,
                           "S-ISO-502", "the question names the disk and its volume (%s)",
                           WTPStr(said));
          }
        /* Return answers with the default button, which keeps the disk. */
        ShX(@"key Return");
        [NSThread sleepForTimeInterval: 1.0];
        [client waitUntilIdle: 10.0];
        closed = [ShWindows(client) indexOfObjectPassingTest:
                    ^BOOL (id w, NSUInteger i, BOOL *stop) {
                      return [[w objectForKey: WTPWindowNumber] isEqual: panel];
                    }] == NSNotFound;
        PASS(closed, "S-ISO-502 Return closes the question")
        if (!closed)
          {
            [client.app pressButton: @"Cancel" inWindow: panel];
            [client waitUntilIdle: 10.0];
          }
      }
    AnswerAlerts(client, 2.0);
    PASS(MountLine(disk) != nil
         && [fm fileExistsAtPath: [disk stringByAppendingPathComponent: @"marker.txt"]],
         "S-ISO-502 Cancel is the default: the disk stays mounted with its files")
  END_SET("Format Disk is offered for a writable disk and asks first")

  START_SET("a writable disk ejects by every route and the sidebar follows it")
    NSString *disk = [env objectForKey: @"WTP_DISK_VOLUME"];
    NSArray *routes = [NSArray arrayWithObjects: @"context", @"menu", @"trash", @"sidebar", nil];
    NSString *name = [disk lastPathComponent];
    NSString *before = Keep(@"wtp-side-before.png");
    NSString *after = Keep(@"wtp-side-mounted.png");
    NSString *gone = Keep(@"wtp-side-ejected.png");
    NSDictionary *volume;
    NSNumber *wn;
    NSRect frame;
    NSUInteger r;
    int row = -1;

    if (!ready || disk == nil)
      {
        SKIP("no application or no disk (see the first set)")
      }
    volume = WaitItem(client, dn, name, YES, 10.0);
    PASS(volume != nil && [[volume objectForKey: WTPItemPath] isEqual: disk],
         "S-DESK-016 the desktop shows the mounted disk (%s)", WTPStr(volume))
    /* One browsing window on the home folder for the whole set, whose
     * sidebar is compared with itself: without the disk (unmounted from
     * outside for the grab), and with it. */
    wn = [[client.app openFolder: ShHome() newBrowser: YES] objectForKey: WTPKeyWindow];
    [client waitUntilIdle: 10.0];
    [client.app setFrame: @"{{20, 70}, {520, 500}}" ofWindow: wn];
    [client waitUntilIdle: 10.0];
    frame = NSRectFromString([[client windowNumbered: wn] objectForKey: WTPWindowFrame]);
    ShSh([NSString stringWithFormat: @"umount '%@'", disk], NULL);
    WaitItem(client, dn, name, NO, 10.0);
    AnswerAlerts(client, 3.0);
    /* The window the alert leaves behind takes the focus late; the grabs
     * are all of the key window, whose selection is drawn as active. */
    [NSThread sleepForTimeInterval: 1.0];
    Raise(client, wn);
    Raise(client, wn);
    GrabSidebar(frame, before);
    for (r = 0; r < [routes count]; r++)
      {
        NSString *route = [routes objectAtIndex: r];
        NSDictionary *viewer;
        NSArray *left;
        NSUInteger trashed = TrashCount();
        BOOL taken;

        ShSh([NSString stringWithFormat: @"mount '%@'", disk], NULL);
        PASS(MountLine(disk) != nil, "%s: the disk is mounted", [route UTF8String])
        PASS(WaitItem(client, dn, name, YES, 15.0) != nil, "S-DESK-016 %s: the desktop shows the disk",
             [route UTF8String])
        Raise(client, wn);
        GrabSidebar(frame, after);
        row = FirstDifference(before, after, frame);
        PASS(row >= 0, "S-VIEW-372 %s: the sidebar lists the mounted disk", [route UTF8String])
        if (row >= 0 && r == 0)
          {
            /* The new row is the disk's: a click on it shows the disk. */
            ShX([NSString stringWithFormat: @"mousemove %d %d click 1",
                          (int)NSMinX(frame) + 70, row + 9]);
            [NSThread sleepForTimeInterval: 1.0];
            [client waitUntilIdle: 10.0];
            PASS([[[client windowNumbered: wn] objectForKey: WTPWindowPath] isEqual: disk],
                 "S-VIEW-372 the new row of the sidebar is the disk (%s)",
                 WTPStr([[client windowNumbered: wn] objectForKey: WTPWindowPath]))
            [client.app performMenuItem: @"Go > Home"];
            [client waitUntilIdle: 10.0];
          }
        [client.app openFolder: disk newBrowser: YES];
        viewer = ShViewerFor(client, disk, 10.0);
        [client waitUntilIdle: 10.0];
        PASS(viewer != nil && WaitItem(client, [viewer objectForKey: WTPWindowNumber], @"marker.txt",
                                       YES, 5.0) != nil,
             "%s: a window shows the files of the disk", [route UTF8String])
        if ([route isEqual: @"trash"] && viewer != nil)
          {
            [client.app closeWindow: [viewer objectForKey: WTPWindowNumber]];
            [client waitUntilIdle: 10.0];
          }
        if ([route isEqual: @"sidebar"])
          {
            /* The eject button at the right end of the disk's row. */
            int x = row >= 0 ? EjectButtonX(after, row - (height - (int)NSMaxY(frame) + 60)) : -1;

            taken = x > 0;
            if (taken)
              {
                Raise(client, wn);
                ShX([NSString stringWithFormat: @"mousemove %d %d click 1",
                              (int)NSMinX(frame) + 4 + x, row + 9]);
              }
          }
        else
          {
            taken = Eject(client, dn, name, route);
          }
        if ([route isEqual: @"menu"])
          {
            WTP_PASS_FIXED(taken, "S-PLAT-607",
                           "File > Eject is there and enabled for a selected disk");
            if (!taken)
              {
                taken = Eject(client, dn, name, @"context");
              }
          }
        else
          {
            PASS(taken, "%s: Eject is offered for the disk", [route UTF8String])
          }
        PASS(WaitUnmounted(disk, 15.0), "%s: the disk is unmounted (%s)", [route UTF8String],
             WTPStr(MountLine(disk)))
        PASS(WaitItem(client, dn, name, NO, 10.0) == nil, "%s: the disk leaves the desktop",
             [route UTF8String])
        left = WaitViewersGone(client, disk, 10.0);
        PASS([left count] == 0, "S-PLAT-608 %s: no window shows the disk any more (%s)",
             [route UTF8String], WTPStr([left valueForKey: WTPWindowPath]))
        if ([route isEqual: @"trash"])
          {
            PASS(TrashCount() == trashed, "the disk is ejected, not put into the Trash")
          }
        PASS(!AnswerAlerts(client, 1.0), "%s: an eject the user asked for raises no alert",
             [route UTF8String])
        PASS(SidebarBack(client, wn, frame, before, gone),
             "S-VIEW-372 %s: the sidebar no longer lists the disk", [route UTF8String])
      }
    [client.app closeWindow: wn];
    [client waitUntilIdle: 10.0];
    /* Mounted again for whoever comes next. */
    if (MountLine(disk) == nil)
      {
        ShSh([NSString stringWithFormat: @"mount '%@'", disk], NULL);
      }
  END_SET("a writable disk ejects by every route and the sidebar follows it")

  if (ready)
    {
      ShCloseViewersUnder(client, @"/");
      [fm removeItemAtPath: iso error: NULL];
      [fm removeItemAtPath: fat error: NULL];
      [fm removeItemAtPath: [desk stringByAppendingPathComponent: @"wtp-folder"] error: NULL];
    }
  [pool release];
  return 0;
}
