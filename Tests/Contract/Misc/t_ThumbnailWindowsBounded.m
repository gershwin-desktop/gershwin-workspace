/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_ThumbnailWindowsBounded.m - browsing folder after folder of pictures
 * leaves the application with a bounded number of top-level X windows
 * (S-PLAT-653).
 *
 * GNUstep keeps every picture it draws, and every picture drawn into, in
 * an unmapped X window of its own for as long as the picture lives.  An
 * application that keeps the thumbnails of every picture it ever showed
 * keeps two such windows for each, and a long session of browsing photos
 * piles them up into the thousands.  The count is of the top-level
 * windows of the application's class, after a first folder has drawn
 * what is made once. */

#import <X11/Xlib.h>
#import <X11/Xutil.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "MiscSupport.h"

/* Pictures in each folder, and the X windows two folders of them may
 * leave: a picture made once for good (a type icon at a new size) is not
 * a leak, but one for each thumbnail is. */
static const int Pictures = 300;
static const int Allowed = 8;

static int IgnoreXError(Display *x, XErrorEvent *e)
{
  return 0;
}

/* The number of top-level X windows of the application, -1 when the X
 * server cannot be reached. */
static int AppWindowCount(void)
{
  Display *x = XOpenDisplay(getenv("WTP_DISPLAY"));
  NSString *name = [[[NSProcessInfo processInfo] environment] objectForKey: @"WTP_APP_NAME"];
  Window root, parent, *kids = NULL;
  unsigned int n = 0, i;
  int found = 0;

  if (x == NULL)
    {
      return -1;
    }
  XSetErrorHandler(IgnoreXError);
  XQueryTree(x, DefaultRootWindow(x), &root, &parent, &kids, &n);
  for (i = 0; i < n; i++)
    {
      XClassHint hint;

      if (XGetClassHint(x, kids[i], &hint))
        {
          if (hint.res_class != NULL
              && [name isEqual: [NSString stringWithUTF8String: hint.res_class]])
            {
              found++;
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

/* The count once it has stood still for two seconds, or after 30: the
 * thumbnails arrive for a while after the window opened. */
static int Settled(void)
{
  int last = AppWindowCount(), now, still = 0, i;

  for (i = 0; i < 60 && still < 4; i++)
    {
      [NSThread sleepForTimeInterval: 0.5];
      now = AppWindowCount();
      still = now == last ? still + 1 : 0;
      last = now;
    }
  return last;
}

/* A folder of Pictures pictures, each of a size of its own. */
static NSString *PictureFolder(NSString *tag)
{
  NSString *root = MSFreshRoot(tag);
  int k;

  for (k = 0; k < Pictures; k++)
    {
      [MSMakePNG(40 + k % 50, 30 + k / 50) writeToFile:
         [root stringByAppendingPathComponent: [NSString stringWithFormat: @"p%03d.png", k]]
                                            atomically: NO];
    }
  return root;
}

/* Shows the folder's pictures in a window of their own, waits until their
 * thumbnails are drawn, and closes the window again. */
static void Browse(WTPClient *c, NSString *folder)
{
  NSNumber *win = nil;

  MSOpen(c, folder, YES, &win);
  [c waitUntilIdle: 60.0];
  Settled();
  [c.app closeWindow: win];
  [c waitUntilIdle: 30.0];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("S-PLAT-653 browsing pictures leaves a bounded number of X windows")
    NSString *first, *second, *third;
    int before, after;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    if (AppWindowCount() < 0)
      {
        SKIP("the X server of the application cannot be reached")
      }
    [client waitUntilIdle: 20.0];
    PASS(AppWindowCount() > 0, "the application's X windows are found by their class")
    first = PictureFolder(@"thumbwin1");
    second = PictureFolder(@"thumbwin2");
    third = PictureFolder(@"thumbwin3");
    Browse(client, first);
    before = Settled();
    Browse(client, second);
    Browse(client, third);
    after = Settled();
    WTP_PASS_FIXED(after - before <= Allowed, "S-PLAT-653",
                   "two folders of %d pictures leave at most %d more X windows (%d before, %d after)",
                   Pictures, Allowed, before, after);
    [[NSFileManager defaultManager] removeItemAtPath: first error: NULL];
    [[NSFileManager defaultManager] removeItemAtPath: second error: NULL];
    [[NSFileManager defaultManager] removeItemAtPath: third error: NULL];
  END_SET("S-PLAT-653 browsing pictures leaves a bounded number of X windows")

  [pool release];
  return 0;
}
