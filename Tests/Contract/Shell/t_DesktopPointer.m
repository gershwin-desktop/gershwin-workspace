/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_DesktopPointer.m - over the desktop the pointer is the arrow and the
 * icons take the clicks; only the name field of a rename shows the I-beam
 * (S-DESK-052).  A text field left over an icon after its rename, a window
 * of the application that is mapped but not seen, or a minimized window of
 * another program that still takes the pointer would show the I-beam over
 * the icons and swallow the clicks meant for them.  The pointer is moved
 * with xdotool and judged from the X side: the top-level window under it
 * and the picture of the cursor. */

#import "ShellHelpers.h"
#import "Testing.h"
#import "WTPExpect.h"
#import <Foundation/Foundation.h>
#include <stdlib.h>
#include <string.h>
#include <X11/Xlib.h>
#include <X11/extensions/Xfixes.h>

#define EDITOR @"/System/Applications/TextEdit.app/TextEdit"

static Display *Dpy;
static int Width;
static int Height;

static NSString *Trim(NSString *s)
{
  return [s stringByTrimmingCharactersInSet:
              [NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

/* A number telling the pointer's picture apart from another. */
static unsigned long CursorPicture(void)
{
  unsigned long sum = 5381;
  XFixesCursorImage *c = XFixesGetCursorImage(Dpy);
  int i;

  if (c != NULL)
    {
      for (i = 0; i < c->width * c->height; i++)
        {
          sum = sum * 33 + (c->pixels[i] & 0xffffffffUL);
        }
      XFree(c);
    }
  return sum;
}

/* The top-level window that takes the pointer where it is now: the window
 * whose input region holds it, as the X server decides. */
static Window TopUnderPointer(void)
{
  Window root, child = None;
  int rx, ry, wx, wy;
  unsigned int mask;

  XQueryPointer(Dpy, DefaultRootWindow(Dpy), &root, &child, &rx, &ry, &wx, &wy, &mask);
  return child;
}

/* Moves the pointer to x, y (y down) from a pixel away, so the application
 * under it sees it arrive and sets the cursor its views ask for. */
static void PointerTo(int x, int y)
{
  ShX([NSString stringWithFormat: @"mousemove %d %d", x + 3, y + 2]);
  [NSThread sleepForTimeInterval: 0.1];
  ShX([NSString stringWithFormat: @"mousemove %d %d", x, y]);
  [NSThread sleepForTimeInterval: 0.4];
  XSync(Dpy, False);
}

/* The centre of a frame the protocol gives (screen, y up) with y down. */
static NSPoint Centre(NSDictionary *item, NSString *key)
{
  NSRect r = NSRectFromString([item objectForKey: key]);

  return NSMakePoint((int)NSMidX(r), Height - (int)NSMidY(r));
}

/* What is wrong at the point: empty when the desktop takes the pointer and
 * shows the arrow there. */
static NSString *Wrong(int x, int y, Window desk, unsigned long arrow)
{
  Window top;
  unsigned long picture;

  PointerTo(x, y);
  top = TopUnderPointer();
  picture = CursorPicture();
  if (top == desk && picture == arrow)
    {
      return @"";
    }
  return [NSString stringWithFormat: @" %d,%d:%s%s", x, y,
                   top == desk ? "" : [[NSString stringWithFormat: @" window 0x%lx", top] UTF8String],
                   picture == arrow ? "" : " not the arrow"];
}

static BOOL Editing(WTPClient *c, NSNumber *dn, NSString *name)
{
  return [[ShItemNamed(c, dn, name) objectForKey: WTPItemEditing] boolValue];
}

static BOOL WaitEditing(WTPClient *c, NSNumber *dn, NSString *name, BOOL want)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 4.0];

  do
    {
      if (Editing(c, dn, name) == want)
        {
          return YES;
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return NO;
}

/* A real double click on the folder's icon opens it; the window goes again. */
static BOOL OpensOnDoubleClick(WTPClient *c, NSNumber *dn, NSString *name, NSString *path)
{
  NSDictionary *item = ShItemNamed(c, dn, name);
  NSDictionary *viewer;
  NSPoint p;

  if (item == nil)
    {
      return NO;
    }
  p = Centre(item, WTPItemIconFrame);
  PointerTo((int)p.x, (int)p.y);
  ShX(@"click --repeat 2 --delay 120 1");
  viewer = ShViewerFor(c, path, 8.0);
  if (viewer != nil)
    {
      [c.app closeWindow: [viewer objectForKey: WTPWindowNumber]];
      [c waitUntilIdle: 10.0];
    }
  return viewer != nil;
}

/* The state the window manager gives the window: "Normal", "Iconic" or "". */
static NSString *WMState(NSString *window)
{
  NSString *out = ShSh([NSString stringWithFormat: @"DISPLAY=%@ xprop -id %@ WM_STATE",
                                                   ShDisplay(), window], NULL);

  if ([out rangeOfString: @"Iconic"].location != NSNotFound)
    {
      return @"Iconic";
    }
  if ([out rangeOfString: @"Normal"].location != NSNotFound)
    {
      return @"Normal";
    }
  return @"";
}

static BOOL WaitWMState(NSString *window, NSString *state)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 8.0];

  do
    {
      if ([WMState(window) isEqualToString: state])
        {
          return YES;
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return NO;
}

/* Asks the window manager to minimize the window through _NET_WM_STATE, as
 * a pager or a dock does. */
static void HideByNetState(NSString *window)
{
  XEvent e;

  memset(&e, 0, sizeof e);
  e.xclient.type = ClientMessage;
  e.xclient.window = strtoul([window UTF8String], NULL, 0);
  e.xclient.message_type = XInternAtom(Dpy, "_NET_WM_STATE", False);
  e.xclient.format = 32;
  e.xclient.data.l[0] = 1;
  e.xclient.data.l[1] = XInternAtom(Dpy, "_NET_WM_STATE_HIDDEN", False);
  e.xclient.data.l[3] = 2;
  XSendEvent(Dpy, DefaultRootWindow(Dpy), False,
             SubstructureRedirectMask | SubstructureNotifyMask, &e);
  XSync(Dpy, False);
}

/* The size of an X window as xdotool reports it. */
static NSSize SizeOf(NSString *window)
{
  NSString *out = ShX([NSString stringWithFormat: @"getwindowgeometry --shell %@", window]);
  NSArray *lines = [out componentsSeparatedByString: @"\n"];
  NSSize size = NSZeroSize;
  NSUInteger i;

  for (i = 0; i < [lines count]; i++)
    {
      NSString *line = [lines objectAtIndex: i];

      if ([line hasPrefix: @"WIDTH="])
        {
          size.width = [[line substringFromIndex: 6] intValue];
        }
      else if ([line hasPrefix: @"HEIGHT="])
        {
          size.height = [[line substringFromIndex: 7] intValue];
        }
    }
  return size;
}

/* The window of the program of class cls, waiting for it to show: the
 * largest one, which is its document window and not its menu or a panel.
 * The class leaves out the frame the window manager puts around it. */
static NSString *WindowOf(NSString *cls)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 30.0];

  do
    {
      NSString *out = Trim(ShX([NSString stringWithFormat: @"search --onlyvisible --classname '^%@$'",
                                                           cls]));
      NSArray *ids = [out length] > 0 ? [out componentsSeparatedByString: @"\n"] : [NSArray array];
      NSString *best = nil;
      CGFloat bestArea = 100 * 100;
      NSUInteger i;

      for (i = 0; i < [ids count]; i++)
        {
          NSSize size = SizeOf([ids objectAtIndex: i]);

          if (size.width * size.height > bestArea)
            {
              best = [ids objectAtIndex: i];
              bestArea = size.width * size.height;
            }
        }
      if (best != nil)
        {
          return best;
        }
      [NSThread sleepForTimeInterval: 0.3];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return nil;
}

/* The window of program is laid over the icons and minimized each way the
 * keys give; where it lay, the desktop must take the pointer, show the arrow
 * and open the folder on a double click. */
static void CheckMinimized(WTPClient *c, NSNumber *dn, Window desk, unsigned long arrow,
                           NSString *program, NSString *cls, NSArray *argv, NSArray *routes,
                           NSRect cover, NSString *fileName, NSString *dirName, NSString *dir)
{
  int pid;
  NSString *window;
  NSUInteger r;
  NSPoint file = Centre(ShItemNamed(c, dn, fileName), WTPItemIconFrame);

  ShStopProgram(program, 10.0);
  pid = ShSpawn(argv);
  window = pid > 0 ? WindowOf(cls) : nil;
  PASS(window != nil, "%s shows a window", [program UTF8String])
  if (window == nil)
    {
      ShStopProgram(program, 10.0);
      return;
    }
  [NSThread sleepForTimeInterval: 1.0];
  ShX([NSString stringWithFormat: @"windowmove --sync %@ %d %d", window,
                (int)NSMinX(cover), (int)NSMinY(cover)]);
  ShX([NSString stringWithFormat: @"windowsize --sync %@ %d %d", window,
                (int)NSWidth(cover), (int)NSHeight(cover)]);
  [NSThread sleepForTimeInterval: 1.0];
  PointerTo((int)file.x, (int)file.y);
  PASS(TopUnderPointer() != desk, "the window of %s lies over the desktop icons",
       [program UTF8String])

  for (r = 0; r < [routes count]; r++)
    {
      NSString *route = [routes objectAtIndex: r];
      NSMutableString *wrong = [NSMutableString string];
      int x, y;

      ShX([NSString stringWithFormat: @"windowactivate --sync %@", window]);
      [NSThread sleepForTimeInterval: 0.5];
      if ([route isEqualToString: @"WM_CHANGE_STATE"])
        {
          ShX([NSString stringWithFormat: @"windowminimize %@", window]);
        }
      else if ([route isEqualToString: @"_NET_WM_STATE"])
        {
          HideByNetState(window);
        }
      else
        {
          ShX(@"key alt+m");
        }
      PASS(WaitWMState(window, @"Iconic"), "%s minimizes the window of %s (window %s, state %s)",
           [route UTF8String], [program UTF8String], [window UTF8String],
           [WMState(window) UTF8String])
      /* The flight to the Dock ends first. */
      [NSThread sleepForTimeInterval: 2.0];
      for (y = (int)NSMinY(cover) + 20; y < (int)NSMaxY(cover); y += 70)
        {
          for (x = (int)NSMinX(cover) + 20; x < (int)NSMaxX(cover); x += 110)
            {
              [wrong appendString: Wrong(x, y, desk, arrow)];
            }
        }
      [wrong appendString: Wrong((int)file.x, (int)file.y, desk, arrow)];
      PASS([wrong length] == 0,
           "S-DESK-052 where the window of %s lay before %s minimized it, the desktop takes "
           "the pointer and shows the arrow:%s",
           [program UTF8String], [route UTF8String], [wrong UTF8String])
      PASS(OpensOnDoubleClick(c, dn, dirName, dir),
           "S-DESK-052 a double click on the folder there opens it (%s, %s)",
           [program UTF8String], [route UTF8String])
      /* Back for the next way; a window manager that cannot bring it back
       * leaves nothing more to try. */
      ShX([NSString stringWithFormat: @"windowactivate %@", window]);
      if (!WaitWMState(window, @"Normal"))
        {
          break;
        }
      [NSThread sleepForTimeInterval: 1.0];
    }
  ShStopProgram(program, 10.0);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("over the desktop the pointer is the arrow outside a rename")
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *deskDir = [ShHome() stringByAppendingPathComponent: @"Desktop"];
    NSString *fileName = @"wtp-pointer.txt";
    NSString *dirName = @"wtp-pointerdir";
    NSString *file = [deskDir stringByAppendingPathComponent: fileName];
    NSString *dir = [deskDir stringByAppendingPathComponent: dirName];
    NSArray *routes = [NSArray arrayWithObjects: @"Return", @"Escape", @"Tab", @"a click beside it", nil];
    NSString *geometry, *deskId;
    NSArray *desks;
    NSNumber *dn;
    Window desk;
    unsigned long arrow;
    NSPoint empty, label, icon;
    NSUInteger r;
    NSRect cover;
    NSRect fileFrame;
    BOOL shownBeam = NO;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    geometry = Trim(ShX(@"getdisplaygeometry"));
    Dpy = XOpenDisplay([ShDisplay() UTF8String]);
    if ([geometry length] == 0 || Dpy == NULL)
      {
        SKIP("xdotool cannot reach the display of the application")
      }
    Width = [[[geometry componentsSeparatedByString: @" "] objectAtIndex: 0] intValue];
    Height = [[[geometry componentsSeparatedByString: @" "] lastObject] intValue];
    ShStopProgram(@"TextEdit", 10.0);
    ShStopProgram(@"xterm", 10.0);
    /* Folder windows an earlier file left open would lie over the icons. */
    {
      NSArray *viewers = ShWindowsOfKind(client, WTPKindViewer);
      NSUInteger i;

      for (i = 0; i < [viewers count]; i++)
        {
          [client.app closeWindow: [[viewers objectAtIndex: i] objectForKey: WTPWindowNumber]];
        }
    }
    [client waitUntilIdle: 20.0];
    ShWrite(file, @"x");
    [fm createDirectoryAtPath: dir withIntermediateDirectories: YES attributes: nil error: NULL];
    [NSThread sleepForTimeInterval: 1.5];
    [client waitUntilIdle: 10.0];
    desks = ShWindowsOfKind(client, WTPKindDesktop);
    dn = [desks count] > 0 ? [[desks objectAtIndex: 0] objectForKey: WTPWindowNumber] : nil;
    PASS(dn != nil && ShItemNamed(client, dn, fileName) != nil
           && ShItemNamed(client, dn, dirName) != nil,
         "the desktop shows the file and the folder placed on it")
    if (dn == nil || ShItemNamed(client, dn, fileName) == nil)
      {
        SKIP("without the icons there is nothing to point at")
      }
    /* The desktop is the window of the application that takes the pointer
     * where no other window is and fills the screen.  It is not looked up
     * by its title: a folder window showing the Desktop folder carries the
     * same one. */
    empty = NSMakePoint(Width / 4, Height / 2);
    PointerTo((int)empty.x, (int)empty.y);
    arrow = CursorPicture();
    desk = TopUnderPointer();
    {
      NSString *hex = [NSString stringWithFormat: @"%lu", (unsigned long)desk];
      NSString *pid = Trim(ShX([NSString stringWithFormat: @"getwindowpid %@", hex]));
      NSSize size = SizeOf(hex);
      NSString *name = Trim(ShX([NSString stringWithFormat: @"getwindowname %@", hex]));
      NSString *cls = ShSh([NSString stringWithFormat: @"DISPLAY=%@ xprop -id %@ WM_CLASS",
                                                       ShDisplay(), hex], NULL);
      BOOL ours = [pid isEqualToString: ShAppPid()]
                  || [cls rangeOfString: @"\"Workspace"].location != NSNotFound;

      deskId = Trim(ShX([NSString stringWithFormat: @"search --onlyvisible --pid %@ --name '^Desktop$'",
                                                    ShAppPid()]));
      PASS(desk != None && ours && size.width >= Width
             && size.height >= Height,
           "the desktop takes the pointer where no window is (window 0x%lx of pid %s, "
           "%.0fx%.0f, %s; the application is pid %s, its windows titled Desktop: %s)",
           (unsigned long)desk, [pid UTF8String], size.width, size.height, [name UTF8String],
           [ShAppPid() UTF8String], [[deskId stringByReplacingOccurrencesOfString: @"\n"
                                                                       withString: @" "] UTF8String])
    }

    fileFrame = NSRectFromString([ShItemNamed(client, dn, fileName) objectForKey: WTPItemFrame]);
    label = Centre(ShItemNamed(client, dn, fileName), WTPItemLabelFrame);
    icon = Centre(ShItemNamed(client, dn, fileName), WTPItemIconFrame);

    /* Every way a rename ends takes its field away with it. */
    for (r = 0; r < [routes count]; r++)
      {
        NSString *route = [routes objectAtIndex: r];
        NSMutableString *wrong = [NSMutableString string];
        BOOL editing;

        [client.app selectItems: [NSArray arrayWithObject: fileName] inWindow: dn];
        [client waitUntilIdle: 10.0];
        [client.app typeKeys: @"{return}" inWindow: dn];
        editing = WaitEditing(client, dn, fileName, YES);
        WTP_PASS_FIXED(editing, "S-DESK-052", "Return starts renaming the desktop file (%s)",
                       [route UTF8String]);
        if (editing && !shownBeam)
          {
            shownBeam = YES;
            PointerTo((int)label.x, (int)label.y);
            PASS(CursorPicture() != arrow, "S-DESK-052 over the name being edited the pointer "
                                           "is the I-beam")
          }
        if ([route isEqualToString: @"Return"])
          {
            [client.app typeKeys: @"{return}" inWindow: dn];
          }
        else if ([route isEqualToString: @"Escape"])
          {
            [client.app typeKeys: @"{escape}" inWindow: dn];
          }
        else if ([route isEqualToString: @"Tab"])
          {
            [client.app typeKeys: @"{tab}" inWindow: dn];
          }
        else
          {
            PointerTo((int)empty.x, (int)empty.y);
            ShX(@"click 1");
          }
        [client waitUntilIdle: 10.0];
        PASS(WaitEditing(client, dn, fileName, NO) && [fm fileExistsAtPath: file],
             "%s ends the rename and keeps the name", [route UTF8String])
        [wrong appendString: Wrong((int)label.x, (int)label.y, desk, arrow)];
        [wrong appendString: Wrong((int)icon.x, (int)icon.y, desk, arrow)];
        PASS([wrong length] == 0,
             "S-DESK-052 after %s ended the rename, the desktop takes the pointer over the "
             "name and the icon and shows the arrow:%s",
             [route UTF8String], [wrong UTF8String])
        PASS(OpensOnDoubleClick(client, dn, dirName, dir),
             "S-DESK-052 after %s ended the rename, a double click opens the folder",
             [route UTF8String])
      }

    /* A minimized window that lay over the icons leaves them to the desktop:
     * a program that is not of GNUstep, and TextEdit where it is installed. */
    cover = NSMakeRect(30, 40, Width - 36,
                       MIN(Height - 180, Height - NSMinY(fileFrame) + 30) - 40);
    CheckMinimized(client, dn, desk, arrow, @"xterm", @"xterm",
                   [NSArray arrayWithObjects: @"xterm", nil],
                   [NSArray arrayWithObjects: @"WM_CHANGE_STATE", @"_NET_WM_STATE", nil],
                   cover, fileName, dirName, dir);
    if ([fm isExecutableFileAtPath: EDITOR])
      {
        CheckMinimized(client, dn, desk, arrow, @"TextEdit", @"TextEdit",
                       [NSArray arrayWithObjects: EDITOR, nil],
                       [NSArray arrayWithObjects: @"WM_CHANGE_STATE", @"_NET_WM_STATE",
                                @"Command-M", nil],
                       cover, fileName, dirName, dir);
      }

    /* At the end no window, seen or not, is left over the desktop. */
    {
      NSMutableString *wrong = [NSMutableString string];
      int x, y;

      for (y = 60; y < Height - 160; y += 80)
        {
          for (x = 40; x < Width - 20; x += 120)
            {
              [wrong appendString: Wrong(x, y, desk, arrow)];
            }
        }
      PASS([wrong length] == 0,
           "S-DESK-052 all over the desktop it takes the pointer and shows the arrow:%s",
           [wrong UTF8String])
    }

    [fm removeItemAtPath: file error: NULL];
    [fm removeItemAtPath: dir error: NULL];
    /* The programs this file started are gone; a click on the empty desktop
     * gives the application the keyboard again for the files after it, and
     * leaves the pointer where no icon is. */
    PointerTo((int)empty.x, (int)empty.y);
    ShX(@"click 1");
    [client waitUntilIdle: 10.0];
    XCloseDisplay(Dpy);
  END_SET("over the desktop the pointer is the arrow outside a rename")

  [pool release];
  return 0;
}
