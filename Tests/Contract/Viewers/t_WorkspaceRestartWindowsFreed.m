/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_WorkspaceRestartWindowsFreed.m - a window that is closed takes along
 * the X windows it brought: opening and closing folder windows again and
 * again leaves the application with as many top-level X windows as before
 * (S-PLAT-652), in the copy the test finds and in one it starts again
 * (WTPRestartApp).
 *
 * Every picture GNUstep draws is cached in an unmapped X window of its
 * own, kept as long as the picture lives; a closed window whose pictures
 * live on leaves those behind, and over a long session they pile up into
 * the thousands, slowing every query of the X server.  A restarted copy
 * that inherited the zombie setting of the test tools kept them all: a
 * full Shell suite ended with some 1,100 of them.  The count is of the
 * top-level windows of the application's class.  The file sorts last, after the other restart
 * test: the tests of the real pointer, which run before, have met only
 * the copy run-contract.sh started. */

#import "ViewersCommon.h"
#import <X11/Xlib.h>
#import <X11/Xutil.h>
#import "WTPRestart.h"

/* Rounds of opening and closing, and the X windows they may leave in all:
 * a picture cached once for good (a type icon at a new size) is not a
 * leak, but one per round is. */
static const int Rounds = 12;
static const int Allowed = 6;

/* The top-level X windows of the application, as "id WxH", nil when the
 * X server cannot be reached.  Only its own count: the window manager and
 * other programs of the display come and go on their own. */
static NSArray *AppWindows(void)
{
  Display *x = XOpenDisplay(getenv("WTP_DISPLAY"));
  NSString *name = [[[NSProcessInfo processInfo] environment] objectForKey: @"WTP_APP_NAME"];
  NSMutableArray *found = [NSMutableArray array];
  Window root, parent, *kids = NULL;
  unsigned int n = 0, i;

  if (x == NULL)
    {
      return nil;
    }
  XQueryTree(x, DefaultRootWindow(x), &root, &parent, &kids, &n);
  for (i = 0; i < n; i++)
    {
      XClassHint hint;
      XWindowAttributes a;

      if (XGetClassHint(x, kids[i], &hint))
        {
          if (hint.res_class != NULL
              && [name isEqual: [NSString stringWithUTF8String: hint.res_class]]
              && XGetWindowAttributes(x, kids[i], &a))
            {
              [found addObject: [NSString stringWithFormat: @"%lx %dx%d",
                                          (unsigned long)kids[i], a.width, a.height]];
            }
          XFree(hint.res_name);
          XFree(hint.res_class);
        }
    }
  if (kids != NULL)
    {
      XFree(kids);
    }
  XCloseDisplay(x);
  return found;
}

/* The application's top-level X windows once their number has stood
 * still for two seconds, or after 20 seconds: a copy just started still
 * makes the pictures of its Desktop and Dock for a while. */
static NSArray *Settled(void)
{
  NSArray *last = AppWindows(), *now;
  int still = 0, i;

  for (i = 0; i < 40 && still < 4; i++)
    {
      [NSThread sleepForTimeInterval: 0.5];
      now = AppWindows();
      still = [now count] == [last count] ? still + 1 : 0;
      last = now;
    }
  return last;
}

/* The sizes of the windows in after that are not in before, for the
 * message of a failure. */
static NSString *Added(NSArray *before, NSArray *after)
{
  NSCountedSet *sizes = [NSCountedSet set];
  NSMutableArray *words = [NSMutableArray array];
  NSEnumerator *e;
  NSString *w;

  for (e = [after objectEnumerator]; (w = [e nextObject]) != nil;)
    {
      if (![before containsObject: w])
        {
          [sizes addObject: [[w componentsSeparatedByString: @" "] lastObject]];
        }
    }
  for (e = [sizes objectEnumerator]; (w = [e nextObject]) != nil;)
    {
      [words addObject: [NSString stringWithFormat: @"%lu of %@",
                                  (unsigned long)[sizes countForObject: w], w]];
    }
  return [words componentsJoinedByString: @", "];
}

/* Opens d in a new window and closes it again. */
static void Round(WTPClient *c, NSString *d)
{
  NSNumber *w = VOpen(c, d, YES);

  VClose(c, w);
}

/* The top-level X windows that Rounds rounds in d leave behind, after the
 * first rounds have drawn what stays cached for good; *added names the
 * sizes of the new ones. */
static int Left(WTPClient *c, NSString *d, NSString **added)
{
  NSArray *before, *after;
  int i;

  Round(c, d);
  Round(c, d);
  before = Settled();
  for (i = 0; i < Rounds; i++)
    {
      Round(c, d);
    }
  [c waitUntilIdle: 20.0];
  after = Settled();
  *added = Added(before, after);
  return (int)[after count] - (int)[before count];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("S-PLAT-652 closed folder windows leave no X windows behind")
    NSString *root, *d, *added;
    int left;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    if (AppWindows() == nil)
      {
        SKIP("the X server of the application cannot be reached")
      }
    [client waitUntilIdle: 20.0];
    PASS([AppWindows() count] > 0, "the application's X windows are found by their class")
    root = VTempRoot(@"closedfreed");
    d = VMkdir(root, @"d");
    VTouch(d, @"notes.txt");
    VMkdir(d, @"sub");
    left = Left(client, d, &added);
    PASS(left <= Allowed, "S-PLAT-652 %d rounds of opening and closing a folder window leave"
         " at most %d more X windows (%d: %s)", Rounds, Allowed, left, [added UTF8String])

    client = WTPRestartApp();
    if (client == nil)
      {
        SKIP("the application cannot be started again (run it through run-contract.sh)")
      }
    left = Left(client, d, &added);
    PASS(left <= Allowed, "S-PLAT-652 and so they do in the application started again (%d: %s)",
         left, [added UTF8String])
    VRemove(root);
  END_SET("S-PLAT-652 closed folder windows leave no X windows behind")

  [pool release];
  return 0;
}
