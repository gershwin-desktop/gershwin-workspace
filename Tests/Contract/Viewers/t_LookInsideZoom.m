/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_LookInsideZoom.m - the Look Inside window grows out of the icon of the
 * item it is opened on, in a folder window's icons, a list row or on the
 * desktop, and shrinks back into the icon of the item it shows when it
 * closes; a new selection only swaps what it shows, and with the source
 * window gone it closes the plain way (S-LOOK-012).
 *
 * The animations are what the application asks of the window manager:
 * the birth property written on the window before it maps and the close
 * message sent to the root (S-PLAT-309, S-PLAT-310).  The window manager
 * deletes the birth property as it maps the window, so both are watched
 * with the RECORD extension, which sees every client's requests as they
 * are made, and compared with the icon frames the application reports.
 * The old application zooms the same way. */

#import "ViewersCommon.h"
#import <X11/Xlib.h>
#import <X11/Xatom.h>
#import <X11/Xproto.h>
#import <X11/extensions/record.h>
#include <sys/select.h>

static Display *ZControl, *ZData;
static XRecordContext ZContext;
static Atom ZBirthAtom, ZCloseAtom;
static int ZRootHeight;
/* Each request seen: {window, kind (birth or close), values}. */
static NSMutableArray *ZSeen;

#define ZBirth @"birth"
#define ZClose @"close"

static void ZNote(unsigned long window, NSString *kind, const long *values, int count)
{
  NSMutableArray *v = [NSMutableArray array];
  int i;

  for (i = 0; i < count; i++)
    {
      [v addObject: [NSNumber numberWithLong: values[i]]];
    }
  [ZSeen addObject: [NSArray arrayWithObjects: [NSNumber numberWithUnsignedLong: window],
                                               kind, v, nil]];
}

static void ZIntercept(XPointer closure, XRecordInterceptData *d)
{
  unsigned char *req = d->data;

  if (d->category == XRecordFromClient && req != NULL && d->data_len >= 2)
    {
      if (req[0] == X_ChangeProperty && d->data_len * 4 >= sz_xChangePropertyReq)
        {
          xChangePropertyReq *r = (xChangePropertyReq *)req;

          if (r->property == ZBirthAtom && r->format == 32 && r->nUnits >= 9
              && d->data_len * 4 >= sz_xChangePropertyReq + 9 * 4)
            {
              INT32 *raw = (INT32 *)(req + sz_xChangePropertyReq);
              long v[9];
              int i;

              for (i = 0; i < 9; i++)
                {
                  v[i] = raw[i];
                }
              ZNote(r->window, ZBirth, v, 9);
            }
        }
      else if (req[0] == X_SendEvent && d->data_len * 4 >= sz_xSendEventReq)
        {
          xSendEventReq *r = (xSendEventReq *)req;
          xEvent *e = &r->event;

          if ((e->u.u.type & 0x7f) == ClientMessage
              && e->u.clientMessage.u.l.type == ZCloseAtom)
            {
              long v[5];

              v[0] = e->u.clientMessage.u.l.longs0;
              v[1] = e->u.clientMessage.u.l.longs1;
              v[2] = e->u.clientMessage.u.l.longs2;
              v[3] = e->u.clientMessage.u.l.longs3;
              v[4] = e->u.clientMessage.u.l.longs4;
              ZNote(e->u.clientMessage.window, ZClose, v, 5);
            }
        }
    }
  XRecordFreeData(d);
}

/* Starts watching; NO when the server has no RECORD extension. */
static BOOL ZStart(void)
{
  const char *name = getenv("WTP_DISPLAY");
  XRecordClientSpec all = XRecordAllClients;
  XRecordRange *ranges[2];
  int major, minor;

  ZSeen = [[NSMutableArray alloc] init];
  ZControl = XOpenDisplay(name);
  ZData = XOpenDisplay(name);
  if (ZControl == NULL || ZData == NULL || !XRecordQueryVersion(ZControl, &major, &minor))
    {
      return NO;
    }
  ZRootHeight = DisplayHeight(ZControl, DefaultScreen(ZControl));
  ZBirthAtom = XInternAtom(ZControl, "_WINDOW_BIRTH_ANIMATION", False);
  ZCloseAtom = XInternAtom(ZControl, "_WINDOW_CLOSE_ANIMATION", False);
  ranges[0] = XRecordAllocRange();
  ranges[1] = XRecordAllocRange();
  ranges[0]->core_requests.first = X_ChangeProperty;
  ranges[0]->core_requests.last = X_ChangeProperty;
  ranges[1]->core_requests.first = X_SendEvent;
  ranges[1]->core_requests.last = X_SendEvent;
  ZContext = XRecordCreateContext(ZControl, 0, &all, 1, ranges, 2);
  XFree(ranges[0]);
  XFree(ranges[1]);
  if (ZContext == 0)
    {
      return NO;
    }
  XSync(ZControl, False);
  return XRecordEnableContextAsync(ZData, ZContext, ZIntercept, NULL) != 0;
}

/* Takes in what was recorded until now: the requests of a command the test
 * protocol has answered are on the server, but their copies may still be on
 * their way to this connection, so it waits a little for more. */
static void ZPump(NSTimeInterval seconds)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: seconds];
  int fd = ConnectionNumber(ZData);

  do
    {
      fd_set read;
      struct timeval tv = { 0, 20000 };

      FD_ZERO(&read);
      FD_SET(fd, &read);
      select(fd + 1, &read, NULL, NULL, &tv);
      XRecordProcessReplies(ZData);
    }
  while ([until timeIntervalSinceNow] > 0);
}

static void ZStop(void)
{
  if (ZControl != NULL && ZContext != 0)
    {
      XRecordDisableContext(ZControl, ZContext);
      XRecordFreeContext(ZControl, ZContext);
      XSync(ZControl, False);
    }
}

static NSArray *ZTaken(NSString *kind)
{
  NSMutableArray *r = [NSMutableArray array];
  NSUInteger i;

  ZPump(0.5);
  for (i = 0; i < [ZSeen count]; i++)
    {
      if ([[[ZSeen objectAtIndex: i] objectAtIndex: 1] isEqual: kind])
        {
          [r addObject: [ZSeen objectAtIndex: i]];
        }
    }
  return r;
}

static void ZForget(void)
{
  ZPump(0.3);
  [ZSeen removeAllObjects];
}

/* Whether the window manager lists the animation protocol; the
 * application asks for nothing otherwise (S-PLAT-308). */
static BOOL ZWindowManagerAnimates(void)
{
  Display *dpy = XOpenDisplay(getenv("WTP_DISPLAY"));
  Atom supported, type, *atoms = NULL;
  int format;
  unsigned long count = 0, after, i;
  BOOL birth = NO, close = NO;

  if (dpy == NULL)
    {
      return NO;
    }
  supported = XInternAtom(dpy, "_NET_SUPPORTED", False);
  if (XGetWindowProperty(dpy, DefaultRootWindow(dpy), supported, 0, 4096, False, XA_ATOM,
                         &type, &format, &count, &after, (unsigned char **)&atoms) == Success
      && atoms != NULL)
    {
      for (i = 0; i < count; i++)
        {
          birth = birth || atoms[i] == XInternAtom(dpy, "_WINDOW_BIRTH_ANIMATION", False);
          close = close || atoms[i] == XInternAtom(dpy, "_WINDOW_CLOSE_ANIMATION", False);
        }
      XFree(atoms);
    }
  XCloseDisplay(dpy);
  return birth && close;
}

/* The icon an item's frame names, as the window manager is told it: root
 * coordinates (top left origin), whole pixels; a birth source smaller than
 * 16 pixels is widened to 16 around its middle. */
static NSRect ZRoot(NSRect screen, BOOL birth)
{
  NSRect r = NSMakeRect(floor(NSMinX(screen)), floor(ZRootHeight - NSMaxY(screen)), 0, 0);

  r.size.width = ceil(NSMaxX(screen)) - NSMinX(r);
  r.size.height = ceil(ZRootHeight - NSMinY(screen)) - NSMinY(r);
  if (birth && NSWidth(r) < 16)
    {
      r.origin.x -= floor((16 - NSWidth(r)) / 2);
      r.size.width = 16;
    }
  if (birth && NSHeight(r) < 16)
    {
      r.origin.y -= floor((16 - NSHeight(r)) / 2);
      r.size.height = 16;
    }
  return r;
}

/* Whether values from offset hold rect, give or take a pixel of rounding. */
static BOOL ZMatches(NSArray *values, NSUInteger offset, NSRect rect)
{
  CGFloat want[4] = { NSMinX(rect), NSMinY(rect), NSWidth(rect), NSHeight(rect) };
  NSUInteger i;

  if ([values count] < offset + 4)
    {
      return NO;
    }
  for (i = 0; i < 4; i++)
    {
      if (fabs([[values objectAtIndex: offset + i] doubleValue] - want[i]) > 1.5)
        {
          return NO;
        }
    }
  return YES;
}

static NSString *ZDescribe(NSArray *seen)
{
  NSMutableArray *r = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [seen count]; i++)
    {
      [r addObject: [[[seen objectAtIndex: i] objectAtIndex: 2] componentsJoinedByString: @" "]];
    }
  return [r componentsJoinedByString: @" | "];
}

/* Whether one birth request grows a window out of icon. */
static BOOL ZGrewFrom(NSArray *births, NSRect icon)
{
  NSUInteger i;

  for (i = 0; i < [births count]; i++)
    {
      if (ZMatches([[births objectAtIndex: i] objectAtIndex: 2], 0, ZRoot(icon, YES)))
        {
          return YES;
        }
    }
  return NO;
}

/* Whether one close request shrinks a window into icon (type 0). */
static BOOL ZShrankInto(NSArray *closes, NSRect icon)
{
  NSUInteger i;

  for (i = 0; i < [closes count]; i++)
    {
      NSArray *v = [[closes objectAtIndex: i] objectAtIndex: 2];

      if ([[v objectAtIndex: 0] intValue] == 0 && ZMatches(v, 1, ZRoot(icon, NO)))
        {
          return YES;
        }
    }
  return NO;
}

static BOOL ZAnyShrink(NSArray *closes)
{
  NSUInteger i;

  for (i = 0; i < [closes count]; i++)
    {
      if ([[[[closes objectAtIndex: i] objectAtIndex: 2] objectAtIndex: 0] intValue] == 0)
        {
          return YES;
        }
    }
  return NO;
}

/* The shown Look Inside window titled title, or nil. */
static NSNumber *ZPanel(WTPClient *c, NSString *title)
{
  NSArray *all = [c.app windows];
  NSUInteger i;

  for (i = 0; i < [all count]; i++)
    {
      NSDictionary *w = [all objectAtIndex: i];

      if ([[w objectForKey: WTPWindowKind] isEqual: WTPKindOther]
          && [[w objectForKey: WTPWindowVisible] boolValue]
          && [[w objectForKey: WTPWindowTitle] isEqual: title])
        {
          return [w objectForKey: WTPWindowNumber];
        }
    }
  return nil;
}

static NSNumber *ZDesktop(WTPClient *c)
{
  NSArray *all = [c.app windows];
  NSUInteger i;

  for (i = 0; i < [all count]; i++)
    {
      NSDictionary *w = [all objectAtIndex: i];

      if ([[w objectForKey: WTPWindowKind] isEqual: WTPKindDesktop])
        {
          return [w objectForKey: WTPWindowNumber];
        }
    }
  return nil;
}

static NSRect ZIcon(WTPClient *c, NSNumber *w, NSString *name)
{
  NSString *f = [[c itemNamed: name inWindow: w] objectForKey: WTPItemIconFrame];

  return f != nil ? NSRectFromString(f) : NSZeroRect;
}

/* Selects name in w and presses Space there; answers the Look Inside window. */
static NSNumber *ZLook(WTPClient *c, NSNumber *w, NSString *name)
{
  NSNumber *panel = nil;
  int tries;

  [c.app selectItems: [NSArray arrayWithObject: name] inWindow: w];
  [c waitUntilIdle: 20.0];
  [c.app typeKeys: @" " inWindow: w];
  [c waitUntilIdle: 20.0];
  for (tries = 0; tries < 30 && panel == nil; tries++)
    {
      [NSThread sleepForTimeInterval: 0.1];
      panel = ZPanel(c, name);
    }
  return panel;
}

/* Closes the Look Inside window with Space, as the user would. */
static void ZUnlook(WTPClient *c, NSNumber *panel)
{
  [c.app typeKeys: @" " inWindow: panel];
  [c waitUntilIdle: 20.0];
  [NSThread sleepForTimeInterval: 0.3];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("S-LOOK-012 Look Inside grows out of and shrinks into the icon")
    NSString *root, *d;
    NSNumber *w, *panel;
    NSRect a, b;
    NSArray *seen;
    int view;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    if (!ZWindowManagerAnimates())
      {
        SKIP("the window manager offers no window animations")
      }
    PASS(ZStart(), "the X server records requests (RECORD extension)")
    [client waitUntilIdle: 20.0];
    root = VTempRoot(@"lookzoom");
    d = VMkdir(root, @"d");
    VTouch(d, @"a.txt");
    VTouch(d, @"b.txt");

    /* Icons in a folder window. */
    w = VOpenSpatial(client, d);
    VFocus(client, w);
    a = ZIcon(client, w, @"a.txt");
    b = ZIcon(client, w, @"b.txt");
    PASS(!NSIsEmptyRect(a) && !NSIsEmptyRect(b), "the folder window reports its icons (%s %s)",
         WTPStr(NSStringFromRect(a)), WTPStr(NSStringFromRect(b)))
    ZForget();
    panel = ZLook(client, w, @"a.txt");
    PASS(panel != nil, "Space opens Look Inside on a.txt")
    seen = ZTaken(ZBirth);
    PASS(ZGrewFrom(seen, a),
         "the window grows out of a.txt's icon %s (asked: %s)",
         WTPStr(NSStringFromRect(ZRoot(a, YES))), WTPStr(ZDescribe(seen)));

    ZForget();
    [client.app selectItems: [NSArray arrayWithObject: @"b.txt"] inWindow: w];
    [client waitUntilIdle: 20.0];
    [NSThread sleepForTimeInterval: 0.5];
    PASS(ZPanel(client, @"b.txt") != nil, "a new selection shows b.txt in the open window")
    PASS([ZTaken(ZBirth) count] == 0 && [ZTaken(ZClose) count] == 0,
         "and only swaps the content: no animation (%s)", WTPStr(ZDescribe(ZSeen)))
    panel = ZPanel(client, @"b.txt");

    ZForget();
    if (panel != nil)
      {
        ZUnlook(client, panel);
      }
    PASS(ZPanel(client, @"b.txt") == nil, "Space closes it again")
    seen = ZTaken(ZClose);
    PASS(ZShrankInto(seen, b),
         "it shrinks into the icon of b.txt, the item it shows %s (asked: %s)",
         WTPStr(NSStringFromRect(ZRoot(b, NO))), WTPStr(ZDescribe(seen)));

    /* With its source window closed, the window closes the plain way. */
    panel = ZLook(client, w, @"a.txt");
    PASS(panel != nil, "Look Inside opens on a.txt again")
    VClose(client, w);
    [NSThread sleepForTimeInterval: 0.5];
    ZForget();
    panel = ZPanel(client, @"a.txt");
    if (panel != nil)
      {
        [client.app typeKeys: @"{escape}" inWindow: panel];
        [client waitUntilIdle: 20.0];
        [NSThread sleepForTimeInterval: 0.3];
      }
    PASS(ZPanel(client, @"a.txt") == nil, "Escape closes it")
    seen = ZTaken(ZClose);
    PASS(!ZAnyShrink(seen), "with the source window gone it shrinks into nothing (asked: %s)",
         WTPStr(ZDescribe(seen)))

    /* A list row and a column row. */
    for (view = 0; view < 2; view++)
      {
        NSString *type = view == 0 ? WTPViewTypeList : WTPViewTypeColumn;

        w = VOpen(client, d, YES);
        VFocus(client, w);
        [client.app setViewType: type ofWindow: w];
        [client waitUntilIdle: 20.0];
        a = ZIcon(client, w, @"a.txt");
        WTP_PASS_FIXED(!NSIsEmptyRect(a), "WTP",
                       "the %s view reports a.txt's icon, which the old application leaves out (%s)",
                       [type UTF8String], WTPStr(NSStringFromRect(a)));
        ZForget();
        panel = ZLook(client, w, @"a.txt");
        PASS(panel != nil, "Space opens Look Inside on a %s row", [type UTF8String])
        seen = ZTaken(ZBirth);
        /* Measured only where the view reports its icons. */
        WTP_PASS_FIXED(ZGrewFrom(seen, a), "WTP",
                       "the window grows out of the %s row's icon %s (asked: %s)",
                       [type UTF8String], WTPStr(NSStringFromRect(ZRoot(a, YES))),
                       WTPStr(ZDescribe(seen)));
        ZForget();
        if (panel != nil)
          {
            [client.app typeKeys: @"{escape}" inWindow: panel];
            [client waitUntilIdle: 20.0];
            [NSThread sleepForTimeInterval: 0.3];
          }
        seen = ZTaken(ZClose);
        WTP_PASS_FIXED(ZShrankInto(seen, a), "WTP",
                       "and Escape shrinks it back into the %s row's icon %s (asked: %s)",
                       [type UTF8String], WTPStr(NSStringFromRect(ZRoot(a, NO))),
                       WTPStr(ZDescribe(seen)));
        VClose(client, w);
      }

    VCloseAllUnder(client, root);
    VRemove(root);
  END_SET("S-LOOK-012 Look Inside grows out of and shrinks into the icon")

  START_SET("S-LOOK-012 Look Inside on the desktop")
    NSString *desk = [NSHomeDirectory() stringByAppendingPathComponent: @"Desktop"];
    NSString *name = @"wtp-lookzoom.txt";
    NSNumber *dn, *panel;
    NSRect icon;
    NSArray *seen;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    if (!ZWindowManagerAnimates() || ZData == NULL)
      {
        SKIP("the window manager offers no window animations")
      }
    [[NSFileManager defaultManager] createDirectoryAtPath: desk
                              withIntermediateDirectories: YES attributes: nil error: NULL];
    [@"zoom" writeToFile: [desk stringByAppendingPathComponent: name]
              atomically: NO encoding: NSUTF8StringEncoding error: NULL];
    [NSThread sleepForTimeInterval: 1.5];
    [client waitUntilIdle: 10.0];
    dn = ZDesktop(client);
    icon = dn != nil ? ZIcon(client, dn, name) : NSZeroRect;
    PASS(!NSIsEmptyRect(icon), "the desktop shows the item's icon (%s)",
         WTPStr(NSStringFromRect(icon)))
    ZForget();
    panel = dn != nil ? ZLook(client, dn, name) : nil;
    PASS(panel != nil, "Space opens Look Inside on a desktop item")
    seen = ZTaken(ZBirth);
    PASS(ZGrewFrom(seen, icon),
         "the window grows out of the desktop icon %s (asked: %s)",
         WTPStr(NSStringFromRect(ZRoot(icon, YES))), WTPStr(ZDescribe(seen)));
    ZForget();
    if (panel != nil)
      {
        [client.app closeWindow: panel];
        [client waitUntilIdle: 20.0];
        [NSThread sleepForTimeInterval: 0.3];
      }
    seen = ZTaken(ZClose);
    PASS(ZShrankInto(seen, icon),
         "and closing it shrinks it back into that icon %s (asked: %s)",
         WTPStr(NSStringFromRect(ZRoot(icon, NO))), WTPStr(ZDescribe(seen)));
    [[NSFileManager defaultManager] removeItemAtPath: [desk stringByAppendingPathComponent: name]
                                               error: NULL];
  END_SET("S-LOOK-012 Look Inside on the desktop")

  ZStop();
  [pool release];
  return 0;
}
