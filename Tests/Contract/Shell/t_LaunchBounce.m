/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_LaunchBounce.m - S-DOCK-022: a launch makes the Dock tile of its
 * application bounce from the request on, however it was asked for, and
 * the bounce ends once the application's window shows.  Three requests are
 * tried: a double click on the application in a viewer, a launch another
 * GNUstep program asks of NSWorkspace, which the toolkit hands to the
 * workspace application, and gopen, which the menu bar opens applications
 * with.  The bounce is read from the screen (BounceSupport.h). */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"
#import "BounceSupport.h"

/* The tile of TextEdit at rest, with the pointer away from the Dock. */
static NSData *LBRest(WTPClient *c, Display *d, int height, LBRegion *r, int *tile)
{
  ShX(@"mousemove 400 300");
  [NSThread sleepForTimeInterval: 1.5];
  return LBRestOfFrame(d, NSRectFromString([ShTileNamed(c, @"TextEdit") objectForKey: WTPTileFrame]),
                       height, r, tile);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-DOCK-022 a launch bounces the tile until the window shows")
    WTPClient *client = [WTPClient connectWithTimeout: 3.0];
    Display *d;
    NSString *geometry, *app, *folder;
    NSDictionary *viewer;
    NSNumber *window;
    NSRect icon;
    LBRegion r;
    NSData *rest;
    int height, tile, during, after;
    BOOL watched;

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    geometry = [ShX(@"getdisplaygeometry")
      stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    height = [[[geometry componentsSeparatedByString: @" "] lastObject] intValue];
    d = XOpenDisplay([ShDisplay() UTF8String]);
    if (d == NULL || height <= 0)
      {
        SKIP("the display of the application cannot be read")
      }
    XSetErrorHandler(LBIgnoreErrors);
    if (ShTileNamed(client, @"TextEdit") == nil)
      {
        SKIP("the Dock of this session keeps no TextEdit tile")
      }
    app = [ShTileNamed(client, @"TextEdit") objectForKey: WTPTilePath];
    if ([app length] == 0)
      {
        app = [[NSWorkspace sharedWorkspace] fullPathForApplication: @"TextEdit"];
      }
    folder = [app stringByDeletingLastPathComponent];

    /* A double click on the application in a viewer. */
    ShStopProgram(@"TextEdit", 10.0);
    [client waitUntilIdle: 10.0];
    window = [[client.app openFolder: folder newBrowser: NO] objectForKey: @"window"];
    viewer = ShViewerFor(client, folder, 10.0);
    if (viewer != nil)
      {
        window = [viewer objectForKey: WTPWindowNumber];
      }
    [client waitUntilIdle: 10.0];
    /* Selected, so the view scrolls it into sight; a list row has no icon
     * frame of its own and is hit anywhere. */
    [client.app selectItems: [NSArray arrayWithObject: [app lastPathComponent]] inWindow: window];
    [client waitUntilIdle: 10.0];
    icon = NSRectFromString([ShItemNamed(client, window, [app lastPathComponent])
                              objectForKey: WTPItemIconFrame]);
    if (NSIsEmptyRect(icon))
      {
        icon = NSRectFromString([ShItemNamed(client, window, [app lastPathComponent])
                                  objectForKey: WTPItemFrame]);
        icon.size.width = MIN(NSWidth(icon), 60);
      }
    rest = LBRest(client, d, height, &r, &tile);
    PASS(rest != nil && !NSIsEmptyRect(icon),
         "the tile of TextEdit and its icon in a viewer of %s are found", [folder UTF8String])
    [client.app mouse: [NSDictionary dictionaryWithObjectsAndKeys:
                           @"click", WTPMouseKind,
                           NSStringFromPoint(NSMakePoint(NSMidX(icon), NSMidY(icon))), WTPMousePoint,
                           [NSNumber numberWithInt: 2], WTPMouseClicks, nil]
             inWindow: window];
    watched = rest != nil && LBWatch(d, r, tile, rest, @"TextEdit", &during, &after);
    PASS(watched, "a double click in a viewer starts TextEdit and its window shows")
    WTP_PASS_FIXED(watched && during >= tile / 4, "S-DOCK-022",
                   "the tile bounced from the double click on (%d pixels up)", during);
    PASS(watched && after <= 1,
         "S-DOCK-022 and it rests once the window has shown (%d pixels up)", after)
    [client.app closeWindow: window];

    /* A launch another program asks of NSWorkspace. */
    ShStopProgram(@"TextEdit", 10.0);
    [client waitUntilIdle: 10.0];
    rest = LBRest(client, d, height, &r, &tile);
    PASS([[NSWorkspace sharedWorkspace] launchApplication: app],
         "S-SHELL-156 another program asks NSWorkspace to launch TextEdit")
    watched = rest != nil && LBWatch(d, r, tile, rest, @"TextEdit", &during, &after);
    PASS(watched, "TextEdit starts and its window shows")
    WTP_PASS_FIXED(watched && during >= tile / 4, "S-DOCK-022",
                   "the tile bounced from the request on (%d pixels up)", during);
    PASS(watched && after <= 1,
         "S-DOCK-022 and it rests once the window has shown (%d pixels up)", after)

    /* The menu bar opens an application with gopen, which asks
     * NSWorkspace as well. */
    ShStopProgram(@"TextEdit", 10.0);
    [client waitUntilIdle: 10.0];
    if ([[NSFileManager defaultManager] isExecutableFileAtPath: @"/System/Library/Tools/gopen"])
      {
        rest = LBRest(client, d, height, &r, &tile);
        ShSh([NSString stringWithFormat: @"DISPLAY=%@ /System/Library/Tools/gopen '%@' "
                                         @">/dev/null 2>&1 &", ShDisplay(), app], NULL);
        watched = rest != nil && LBWatch(d, r, tile, rest, @"TextEdit", &during, &after);
        PASS(watched, "gopen starts TextEdit and its window shows")
        WTP_PASS_FIXED(watched && during >= tile / 4, "S-DOCK-022",
                       "the tile bounced from gopen's request on (%d pixels up)", during);
        PASS(watched && after <= 1,
             "S-DOCK-022 and it rests once the window has shown (%d pixels up)", after)
      }

    ShStopProgram(@"TextEdit", 10.0);
    [client waitUntilIdle: 10.0];
    XCloseDisplay(d);
  END_SET("S-DOCK-022 a launch bounces the tile until the window shows")

  [pool release];
  return 0;
}
