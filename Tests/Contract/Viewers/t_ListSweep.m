/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_ListSweep.m - in the list a drag that starts outside the Name column, or
 * in the empty space below the rows, selects the rows it passes over instead
 * of moving a file (S-VIEW-117).  The pointer is moved with real X events. */

#import "ViewersCommon.h"
#include <stdlib.h>

static NSRect RowFrame(WTPClient *c, NSNumber *w, NSString *name)
{
  return NSRectFromString([[c itemNamed: name inWindow: w] objectForKey: WTPItemFrame]);
}

/* Press at from, move to to, release; points as WTP writes them (y up). */
static void Drag(WTPClient *c, NSPoint from, NSPoint to)
{
  char command[256];
  const int height = 600;

  snprintf(command, sizeof(command),
           "xdotool mousemove %d %d mousedown 1 sleep 0.2 mousemove %d %d sleep 0.2 "
           "mousemove %d %d sleep 0.2 mouseup 1",
           (int)from.x, height - (int)from.y, (int)((from.x + to.x) / 2),
           height - (int)((from.y + to.y) / 2), (int)to.x, height - (int)to.y);
  if (system(command) != 0)
    {
      NSLog(@"xdotool failed");
    }
  [NSThread sleepForTimeInterval: 0.5];
  [c waitUntilIdle: 20.0];
}

static NSString *Selected(WTPClient *c, NSNumber *w, NSArray *names)
{
  NSMutableString *s = [NSMutableString string];
  NSUInteger i;

  for (i = 0; i < [names count]; i++)
    {
      if (VSelected(c, w, [names objectAtIndex: i]))
        {
          [s appendString: [[names objectAtIndex: i] stringByDeletingPathExtension]];
        }
    }
  return s;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Viewers: list sweep")
    NSString *root;
    NSNumber *w;
    NSArray *names;
    NSRect two, five, last;
    NSUInteger i;
    CGFloat x;

    client = [WTPClient connectWithTimeout: 30.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = VTempRoot(@"sweep");
    names = [NSArray arrayWithObjects: @"f1.txt", @"f2.txt", @"f3.txt", @"f4.txt", @"f5.txt",
                                       @"f6.txt", nil];
    for (i = 0; i < [names count]; i++)
      {
        VTouch(root, [names objectAtIndex: i]);
      }
    w = VOpen(client, root, YES);
    VFocus(client, w);
    VMenu(client, @"View > as List");
    VFocus(client, w);
    /* The pointer is real, so a panel an earlier test left floating over the
     * rows has to go. */
    /* The pointer is real, so a panel an earlier test left floating over the
     * rows is taken off the screen; closing it would be a change to the
     * application's state. */
    if (system("xdotool search --onlyvisible --name 'View Options$' windowunmap %@ "
               ">/dev/null 2>&1") != 0)
      {
        NSLog(@"no panel to hide");
      }
    [NSThread sleepForTimeInterval: 0.5];
    VFocus(client, w);
    two = RowFrame(client, w, @"f2.txt");
    five = RowFrame(client, w, @"f5.txt");
    last = RowFrame(client, w, @"f6.txt");
    x = NSMinX(two) + 340; /* inside the Size column */

    Drag(client, NSMakePoint(x, NSMidY(two)), NSMakePoint(x, NSMidY(five)));
    PASS([Selected(client, w, names) isEqual: @"f2f3f4f5"],
         "S-VIEW-117 a drag down the Size column selects the rows it passes (%s)",
         WTPStr(Selected(client, w, names)))

    [client.app selectItems: [NSArray array] inWindow: w];
    [client waitUntilIdle: 20.0];
    Drag(client, NSMakePoint(x, NSMinY(last) - 60), NSMakePoint(x, NSMidY(five)));
    PASS([Selected(client, w, names) isEqual: @"f5f6"],
         "S-VIEW-117 a band from below the rows selects the rows it reaches (%s)",
         WTPStr(Selected(client, w, names)))

    /* A folder store may have been written beside them, so ask for each. */
    for (i = 0; i < [names count] && VExists([root stringByAppendingPathComponent:
                                                [names objectAtIndex: i]]); i++)
      {
      }
    PASS(i == [names count], "no file was moved")

    VCloseAllUnder(client, root);
    VRemove(root);
  END_SET("Viewers: list sweep")

  [pool release];
  return 0;
}
