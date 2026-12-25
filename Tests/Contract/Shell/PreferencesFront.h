/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* PreferencesFront.h - choosing Workspace > Preferences... while the
 * Preferences window is already open behind a folder window brings it to
 * the front and makes it key, every time: with the folder window key and
 * with the desktop key (S-PREF-001).  Shared by Shell/t_PreferencesFront.m
 * and Scale/t_ScaledPreferencesFront.m, which runs it at a scale factor.
 * Which window is in front is judged from the X server's stacking order,
 * not from the application's own idea of it. */

#import <Foundation/Foundation.h>
#import <X11/Xlib.h>
#import "Testing.h"
#import "ShellHelpers.h"
#import "WTPExpect.h"

static int PFIgnoreXError(Display *dpy, XErrorEvent *event)
{
  return 0;
}

/* The X window of the application titled title, nil when none is mapped. */
static NSString *PFXWindowTitled(NSString *title)
{
  NSString *out = ShX([NSString stringWithFormat:
      @"search --all --onlyvisible --pid %@ --name '^%@$'", ShAppPid(), title]);
  NSArray *lines = [out componentsSeparatedByString: @"\n"];

  return [[lines objectAtIndex: 0] length] > 0 ? [lines objectAtIndex: 0] : nil;
}

/* The place of window wid among the root's children, bottom first: the
 * place of the top-level window (the window manager's frame) holding it.
 * -1 when it is not found. */
static int PFStackPlace(NSString *wid)
{
  Display *dpy;
  Window window;
  Window root, parent, *children = NULL;
  unsigned int n, i;
  int place = -1;

  if (wid == nil || (dpy = XOpenDisplay([ShDisplay() UTF8String])) == NULL)
    {
      return -1;
    }
  window = (Window)strtoul([wid UTF8String], NULL, 0);
  XSetErrorHandler(PFIgnoreXError);
  /* Up to the child of the root. */
  while (XQueryTree(dpy, window, &root, &parent, &children, &n))
    {
      if (children != NULL)
        {
          XFree(children);
          children = NULL;
        }
      if (parent == root || parent == None)
        {
          break;
        }
      window = parent;
    }
  if (XQueryTree(dpy, DefaultRootWindow(dpy), &root, &parent, &children, &n))
    {
      for (i = 0; i < n; i++)
        {
          if (children[i] == window)
            {
              place = (int)i;
            }
        }
      if (children != NULL)
        {
          XFree(children);
        }
    }
  XCloseDisplay(dpy);
  return place;
}

/* Whether the window titled upper is stacked above the one titled lower. */
static BOOL PFAbove(NSString *upper, NSString *lower)
{
  int u = PFStackPlace(PFXWindowTitled(upper));
  int l = PFStackPlace(PFXWindowTitled(lower));

  return u >= 0 && l >= 0 && u > l;
}

static NSDictionary *PFWindowTitled(WTPClient *c, NSString *title);
static BOOL PFIsKey(WTPClient *c, NSString *title);

/* What the test saw, for its messages. */
static const char *PFState(WTPClient *c, NSString *prefs, NSString *folder)
{
  NSString *p = PFXWindowTitled(prefs);
  NSString *f = PFXWindowTitled(folder);

  return [[NSString stringWithFormat: @"prefs %@ at %d key %d, folder %@ at %d key %d",
                    p, PFStackPlace(p), PFIsKey(c, prefs), f, PFStackPlace(f),
                    PFIsKey(c, folder)] UTF8String];
}

static NSDictionary *PFWindowTitled(WTPClient *c, NSString *title)
{
  NSArray *windows = ShWindows(c);
  NSUInteger i;

  for (i = 0; i < [windows count]; i++)
    {
      if ([[[windows objectAtIndex: i] objectForKey: WTPWindowTitle] isEqual: title])
        {
          return [windows objectAtIndex: i];
        }
    }
  return nil;
}

static BOOL PFIsKey(WTPClient *c, NSString *title)
{
  return [[PFWindowTitled(c, title) objectForKey: WTPWindowKey] boolValue];
}

/* Polls for up to timeout seconds until the Preferences window is key and
 * in front of the window titled other. */
static BOOL PFPrefsInFront(WTPClient *c, NSString *prefs, NSString *other, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      [c waitUntilIdle: 5.0];
      if (PFIsKey(c, prefs) && PFAbove(prefs, other))
        {
          return YES;
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return NO;
}

/* Puts the folder window titled folder over the Preferences window and
 * makes it key; answers whether it now is in front.  The folder window
 * covers the screen, so it is clicked in the middle of the largest strip
 * the Preferences window leaves free: left, right or above it, under the
 * menu bar. */
static BOOL PFCoverWithFolder(WTPClient *c, NSNumber *viewer, NSString *folder, NSString *prefs)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 10.0];
  NSString *wid = PFXWindowTitled(folder);
  NSDictionary *shown = PFWindowTitled(c, prefs);
  NSRect frame = shown != nil ? NSRectFromString([shown objectForKey: WTPWindowFrame]) : NSZeroRect;
  NSArray *size = [[ShX(@"getdisplaygeometry") stringByTrimmingCharactersInSet:
                      [NSCharacterSet whitespaceAndNewlineCharacterSet]]
                    componentsSeparatedByString: @" "];
  double width = [[size objectAtIndex: 0] doubleValue];
  double height = [[size lastObject] doubleValue];
  /* X counts from the top. */
  double top = height - NSMaxY(frame);
  double left = NSMinX(frame) * height;
  double right = (width - NSMaxX(frame)) * height;
  double above = (top - 40) * width;
  double x = NSMinX(frame) / 2;
  double y = height / 2;

  if (right > left && right > above)
    {
      x = (NSMaxX(frame) + width) / 2;
    }
  else if (above > left)
    {
      x = width / 2;
      y = (top + 40) / 2;
    }

  /* A real click, as the user would, so the window manager raises the
   * window and gives it the focus on its own. */
  if (wid != nil)
    {
      ShX([NSString stringWithFormat: @"mousemove %d %d click 1", (int)x, (int)y]);
    }
  do
    {
      [c waitUntilIdle: 5.0];
      if (PFIsKey(c, folder) && PFAbove(folder, prefs))
        {
          return YES;
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return NO;
}

/* Maps a small window of another X client and gives it the keyboard; the
 * window lasts until the answered connection is closed. */
static Display *PFOtherApplicationWindow(void)
{
  Display *dpy = XOpenDisplay([ShDisplay() UTF8String]);
  Window window;
  XEvent event;
  int tries;

  if (dpy == NULL)
    {
      return NULL;
    }
  window = XCreateSimpleWindow(dpy, DefaultRootWindow(dpy), 600, 300, 120, 80, 0, 0,
                               WhitePixel(dpy, DefaultScreen(dpy)));
  XStoreName(dpy, window, "PrefsFrontOther");
  XSelectInput(dpy, window, StructureNotifyMask);
  XMapRaised(dpy, window);
  for (tries = 0; tries < 50; tries++)
    {
      if (XCheckTypedWindowEvent(dpy, window, MapNotify, &event))
        {
          break;
        }
      [NSThread sleepForTimeInterval: 0.1];
    }
  XSetInputFocus(dpy, window, RevertToPointerRoot, CurrentTime);
  XSync(dpy, False);
  return dpy;
}

static void PFRun(WTPClient *client, const char *where)
{
  NSString *prefs = @"Workspace Preferences";
  NSString *folder = @"PrefsFrontFolder";
  NSString *root = [ShHome() stringByAppendingPathComponent: folder];
  NSDictionary *viewer;
  NSNumber *number;
  NSDictionary *prefsWindow;
  NSDictionary *desktop;
  Display *other;
  int round;

  [[NSFileManager defaultManager] createDirectoryAtPath: root
                            withIntermediateDirectories: YES
                                             attributes: nil
                                                  error: NULL];
  [client.app openFolder: root newBrowser: NO];
  viewer = ShViewerFor(client, root, 20.0);
  PASS(viewer != nil, "%s: a folder window opens", where)
  if (viewer == nil)
    {
      return;
    }
  number = [viewer objectForKey: WTPWindowNumber];
  [client.app performMenuItem: @"Workspace > Preferences..."];
  PASS(PFPrefsInFront(client, prefs, folder, 10.0),
       "S-PREF-001 %s: the Preferences window opens in front and key (%s)", where,
       PFState(client, prefs, folder))
  /* The folder window grows over the whole screen, so it hides the
   * Preferences window. */
  [client.app setFrame: NSStringFromRect(NSMakeRect(0, 0, 4000, 4000)) ofWindow: number];
  [client waitUntilIdle: 10.0];
  for (round = 1; round <= 3; round++)
    {
      PASS(PFCoverWithFolder(client, number, folder, prefs),
           "%s: round %d, the folder window is key in front of the Preferences window (%s)", where,
           round, PFState(client, prefs, folder))
      [client.app performMenuItem: @"Workspace > Preferences..."];
      PASS(PFPrefsInFront(client, prefs, folder, 10.0),
           "S-PREF-001 %s: round %d, Preferences... with the folder window key brings the "
           "Preferences window to the front and makes it key (%s)", where, round,
           PFState(client, prefs, folder))
    }
  /* The same with the desktop key: the folder window still covers the
   * Preferences window. */
  desktop = [ShWindowsOfKind(client, WTPKindDesktop) firstObject];
  if (desktop != nil)
    {
      PASS(PFCoverWithFolder(client, number, folder, prefs),
           "%s: the folder window is in front of the Preferences window again (%s)", where,
           PFState(client, prefs, folder))
      [client.app selectItems: [NSArray array]
                     inWindow: [desktop objectForKey: WTPWindowNumber]];
      [client waitUntilIdle: 5.0];
      [client.app performMenuItem: @"Workspace > Preferences..."];
      PASS(PFPrefsInFront(client, prefs, folder, 10.0),
           "S-PREF-001 %s: Preferences... with the desktop key brings the Preferences window "
           "to the front and makes it key (%s)", where, PFState(client, prefs, folder))
    }
  /* The same while another application has the keyboard, as when the
   * command comes from a menu bar another process draws. */
  PASS(PFCoverWithFolder(client, number, folder, prefs),
       "%s: the folder window is in front of the Preferences window once more (%s)", where,
       PFState(client, prefs, folder))
  other = PFOtherApplicationWindow();
  PASS(other != NULL, "%s: another application's window takes the keyboard", where)
  [NSThread sleepForTimeInterval: 1.5];
  [client waitUntilIdle: 5.0];
  [client.app performMenuItem: @"Workspace > Preferences..."];
  PASS(PFPrefsInFront(client, prefs, folder, 10.0),
       "S-PREF-001 %s: Preferences... while another application has the keyboard brings the "
       "Preferences window to the front and makes it key (%s)", where,
       PFState(client, prefs, folder))
  if (other != NULL)
    {
      XCloseDisplay(other);
    }
  /* The same over the folder window in full screen, which the window
   * manager keeps above the other windows. */
  if (ShMenuItem(client, @"View > Enter Full Screen") != nil)
    {
      NSDate *deadline;
      BOOL full = NO;

      PFCoverWithFolder(client, number, folder, prefs);
      [client.app performMenuItem: @"View > Enter Full Screen"];
      deadline = [NSDate dateWithTimeIntervalSinceNow: 10.0];
      while (!full && [deadline timeIntervalSinceNow] > 0)
        {
          [client waitUntilIdle: 5.0];
          full = [[[client windowNumbered: number] objectForKey: WTPWindowFullScreen] boolValue];
          [NSThread sleepForTimeInterval: 0.2];
        }
      PASS(full && PFCoverWithFolder(client, number, folder, prefs),
           "%s: the folder window is in full screen, key, in front of the Preferences window "
           "(%s)", where, PFState(client, prefs, folder))
      [client.app performMenuItem: @"Workspace > Preferences..."];
      /* The old application makes it key but leaves it hidden behind. */
      WTP_PASS_FIXED(PFPrefsInFront(client, prefs, folder, 10.0), "S-PREF-001",
                     "%s: Preferences... over a folder window in full screen brings the "
                     "Preferences window to the front and makes it key (%s)", where,
                     PFState(client, prefs, folder));
      PASS(PFCoverWithFolder(client, number, folder, prefs),
           "S-PREF-001 %s: a click on the full screen folder window brings it back in front "
           "(%s)", where, PFState(client, prefs, folder))
      [client.app performMenuItem: @"View > Exit Full Screen"];
      [client waitUntilIdle: 10.0];
    }
  prefsWindow = PFWindowTitled(client, prefs);
  if (prefsWindow != nil)
    {
      [client.app closeWindow: [prefsWindow objectForKey: WTPWindowNumber]];
    }
  ShCloseViewersUnder(client, root);
  [[NSFileManager defaultManager] removeItemAtPath: root error: NULL];
}
