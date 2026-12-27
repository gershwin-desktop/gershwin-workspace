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

/* Rounds of opening and closing in each of two blocks, and the X windows
 * a block may leave: a picture cached once for good (a type icon at a new
 * size) is not a leak, but one per round is.  A leak grows in both blocks;
 * something made once (a window kept until the next one closes, late
 * pictures of a copy just started) shows in one at most. */
static const int Rounds = 8;
static const int Allowed = 4;

/* A window that goes between the listing and the question about it is an
 * error Xlib would end the test for; it is only left out. */
static int IgnoreXError(Display *x, XErrorEvent *e)
{
  return 0;
}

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
  XSetErrorHandler(IgnoreXError);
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

/* Opens d in a new window and closes every window of it again. */
static void Round(WTPClient *c, NSString *d)
{
  VOpen(c, d, YES);
  VCloseAllUnder(c, d);
}

/* The folders the viewer windows show, for the message of a failure: a
 * window still open keeps its pictures, which is no leak. */
static NSString *Shown(WTPClient *c)
{
  NSArray *all = [c.app windows];
  NSMutableArray *paths = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [all count]; i++)
    {
      NSDictionary *w = [all objectAtIndex: i];

      /* The old application names no folder for some windows. */
      if ([[w objectForKey: WTPWindowKind] isEqual: WTPKindViewer])
        {
          [paths addObject: [w objectForKey: WTPWindowPath] != nil
                   ? WTPPlain([w objectForKey: WTPWindowPath]) : @"?"];
        }
    }
  return [paths componentsJoinedByString: @", "];
}

/* Rounds rounds in d, the number of top-level X windows they leave behind
 * (once the number settles), and in *added the sizes of the new ones and
 * the viewer windows open before and after. */
static int Block(WTPClient *c, NSString *d, NSString **added)
{
  NSArray *before = Settled(), *after;
  NSString *open = Shown(c);
  int i;

  for (i = 0; i < Rounds; i++)
    {
      Round(c, d);
    }
  [c waitUntilIdle: 20.0];
  after = Settled();
  *added = [NSString stringWithFormat: @"%@; viewers before: %@; after: %@",
                     Added(before, after), open, Shown(c)];
  return (int)[after count] - (int)[before count];
}

/* The X windows that each of two blocks of rounds in d leaves at least,
 * after first rounds have drawn what stays cached for good; *found
 * describes both blocks. */
static int Left(WTPClient *c, NSString *d, NSString **found)
{
  NSString *first, *second;
  int one, two;

  Round(c, d);
  Round(c, d);
  one = Block(c, d, &first);
  two = Block(c, d, &second);
  *found = [NSString stringWithFormat: @"%d (%@), then %d (%@)", one, first, two, second];
  return MIN(one, two);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("S-PLAT-652 closed folder windows leave no X windows behind")
    NSString *root, *d, *found;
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
    left = Left(client, d, &found);
    PASS(left <= Allowed, "S-PLAT-652 %d rounds of opening and closing a folder window leave"
         " at most %d more X windows (%s)", Rounds, Allowed, [found UTF8String])

    client = WTPRestartApp();
    if (client == nil)
      {
        SKIP("the application cannot be started again (run it through run-contract.sh)")
      }
    left = Left(client, d, &found);
    PASS(left <= Allowed, "S-PLAT-652 and so they do in the application started again (%s)",
         [found UTF8String])
    VRemove(root);
  END_SET("S-PLAT-652 closed folder windows leave no X windows behind")

  [pool release];
  return 0;
}
