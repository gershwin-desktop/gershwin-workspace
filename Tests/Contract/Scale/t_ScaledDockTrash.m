/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_ScaledDockTrash.m - a file dragged from the desktop onto the Dock's
 * Trash tile with a real pointer goes to the Trash at the scale factor this
 * suite sets (S-DOCK-040, S-PLAT-206).  The drag's place reaches the Dock
 * in device pixels while its tiles are laid out in points, so a drop judged
 * in the wrong unit misses the tile. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "ShellHelpers.h"
#import "DragSupport.h"

static NSNumber *DesktopNumber(WTPClient *c)
{
  NSArray *d = ShWindowsOfKind(c, WTPKindDesktop);

  return [d count] > 0 ? [[d objectAtIndex: 0] objectForKey: WTPWindowNumber] : nil;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("a drop on the Dock's Trash at a scale of 1.5")
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *name = @"st-drop.txt";
    NSString *file = [[ShHome() stringByAppendingPathComponent: @"Desktop"]
                       stringByAppendingPathComponent: name];
    NSString *trashed = [[ShHome() stringByAppendingPathComponent: @".Trash"]
                          stringByAppendingPathComponent: name];
    NSRect icon = NSZeroRect, trash;
    NSNumber *desktop;
    int i;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [fm removeItemAtPath: trashed error: NULL];
    ShWrite(file, @"drop me\n");
    [client waitUntilIdle: 20.0];
    desktop = DesktopNumber(client);
    for (i = 0; i < 50 && desktop != nil; i++)
      {
        icon = DGItemRect(client, desktop, name, WTPItemIconFrame);
        if (!NSIsEmptyRect(icon))
          {
            break;
          }
        usleep(200000);
      }
    trash = NSRectFromString([ShTileNamed(client, @"Trash") objectForKey: WTPTileFrame]);
    PASS(!NSIsEmptyRect(icon) && !NSIsEmptyRect(trash),
         "the desktop shows the file and the Dock its Trash")
    if (!NSIsEmptyRect(icon) && !NSIsEmptyRect(trash))
      {
        NSPoint from = NSMakePoint(NSMidX(icon), NSMidY(icon));
        NSPoint aim = NSMakePoint(NSMidX(trash), NSMidY(trash));
        NSPoint above = NSMakePoint(aim.x, aim.y + 200);

        /* Above the tile first and straight down, so the drag crosses no
         * other tile on its way. */
        DGPressAndMove(from, above);
        usleep(300000);
        DGMoveTo(above, aim);
        usleep(600000);
        DGRelease();
        DGXdo(@"mousemove 400 300");
        [client waitUntilIdle: 10.0];
        for (i = 0; i < 25 && [fm fileExistsAtPath: file]; i++)
          {
            usleep(200000);
          }
      }
    PASS(![fm fileExistsAtPath: file] && [fm fileExistsAtPath: trashed],
         "S-DOCK-040 a file dropped on the Trash tile with the pointer is moved to the Trash")
    [fm removeItemAtPath: file error: NULL];
    [fm removeItemAtPath: trashed error: NULL];
  END_SET("a drop on the Dock's Trash at a scale of 1.5")

  [pool release];
  return 0;
}
