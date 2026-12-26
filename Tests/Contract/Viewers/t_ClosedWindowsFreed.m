/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_ClosedWindowsFreed.m - a window that is closed takes along the X
 * windows it brought: opening and closing folder windows again and again
 * leaves the application with as many top-level X windows as before
 * (S-PLAT-652), in the copy run-contract.sh started and in one a test
 * started again (WTPRestartApp).  The old application keeps a few more
 * each round.
 *
 * Every picture GNUstep draws is cached in an unmapped X window of its
 * own, kept as long as the picture lives; a closed window whose pictures
 * live on leaves those behind, and over a long session they pile up into
 * the thousands, slowing every query of the X server.  A restarted copy
 * that inherited the zombie setting of the test tools kept them all: a
 * full Shell suite ended with some 1,100 of them.  The count is of every
 * top-level window of the display, which only the application changes
 * while the test waits. */

#import "ViewersCommon.h"
#import <X11/Xlib.h>
#import "WTPRestart.h"

/* Rounds of opening and closing, and the X windows they may leave in all:
 * a picture cached once for good (a type icon at a new size) is not a
 * leak, but one per round is. */
static const int Rounds = 12;
static const int Allowed = 6;

static int TopLevelWindows(void)
{
  Display *x = XOpenDisplay(getenv("WTP_DISPLAY"));
  Window root, parent, *kids = NULL;
  unsigned int n = 0;

  if (x == NULL)
    {
      return -1;
    }
  XQueryTree(x, DefaultRootWindow(x), &root, &parent, &kids, &n);
  if (kids != NULL)
    {
      XFree(kids);
    }
  XCloseDisplay(x);
  return (int)n;
}

/* Opens d in a new window and closes it again. */
static void Round(WTPClient *c, NSString *d)
{
  NSNumber *w = VOpen(c, d, YES);

  VClose(c, w);
}

/* The top-level X windows that Rounds rounds in d leave behind, after the
 * first rounds have drawn what stays cached for good. */
static int Left(WTPClient *c, NSString *d)
{
  int before, i;

  Round(c, d);
  Round(c, d);
  before = TopLevelWindows();
  for (i = 0; i < Rounds; i++)
    {
      Round(c, d);
    }
  [c waitUntilIdle: 20.0];
  return TopLevelWindows() - before;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("S-PLAT-652 closed folder windows leave no X windows behind")
    NSString *root, *d;
    int left;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    if (TopLevelWindows() < 0)
      {
        SKIP("the X server of the application cannot be reached")
      }
    [client waitUntilIdle: 20.0];
    root = VTempRoot(@"closedfreed");
    d = VMkdir(root, @"d");
    VTouch(d, @"notes.txt");
    VMkdir(d, @"sub");
    left = Left(client, d);
    WTP_PASS_FIXED(left <= Allowed, "S-PLAT-652",
                   "%d rounds of opening and closing a folder window leave at most %d"
                   " more X windows (%d)", Rounds, Allowed, left);

    client = WTPRestartApp();
    if (client == nil)
      {
        SKIP("the application cannot be started again (run it through run-contract.sh)")
      }
    left = Left(client, d);
    WTP_PASS_FIXED(left <= Allowed, "S-PLAT-652",
                   "and so they do in the application started again (%d)", left);
    VRemove(root);
  END_SET("S-PLAT-652 closed folder windows leave no X windows behind")

  [pool release];
  return 0;
}
