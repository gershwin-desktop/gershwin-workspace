/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_DesktopClicks.m - the desktop icons answer real pointer clicks while a
 * folder window is the key window (S-DESK-004, S-DESK-032).  The desktop
 * window sits below every other window and is never made key by a click, so
 * a press on it reaches an icon only when the view takes the first mouse
 * event; the test protocol delivers its clicks inside the application and
 * cannot see this, so the clicks here are X events sent with xdotool. */

#import "ShellHelpers.h"
#import "Testing.h"
#import "WTPExpect.h"
#import <Foundation/Foundation.h>

/* Moves the X pointer onto the centre of the icon of the named desktop item
 * (frames are in screen coordinates with y up). */
static BOOL PointerOn(WTPClient *c, NSNumber *dn, NSString *name, int height)
{
  NSDictionary *it = ShItemNamed(c, dn, name);
  NSRect r;

  if (it == nil) {
    return NO;
  }
  r = NSRectFromString([it objectForKey:WTPItemIconFrame]);
  ShX([NSString stringWithFormat:@"mousemove %d %d", (int)NSMidX(r), height - (int)NSMidY(r)]);
  [NSThread sleepForTimeInterval:0.3];
  return YES;
}

static NSDictionary *ShWindowWithNumber(WTPClient *c, NSNumber *number)
{
  NSArray *all = ShWindows(c);
  NSUInteger i;

  for (i = 0; i < [all count]; i++) {
    if ([[[all objectAtIndex:i] objectForKey:WTPWindowNumber] isEqual:number]) {
      return [all objectAtIndex:i];
    }
  }
  return nil;
}

/* A folder window opens large, over the icons; this one is shrunk to the left
 * edge so that the icons stay reachable and the window stays key. */
static void Shrink(WTPClient *c, NSDictionary *viewer)
{
  [c.app setFrame:NSStringFromRect(NSMakeRect(10, 100, 300, 300))
         ofWindow:[viewer objectForKey:WTPWindowNumber]];
  [c waitUntilIdle:10.0];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("desktop icons answer clicks while a viewer is key")
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *desk = [ShHome() stringByAppendingPathComponent:@"Desktop"];
  NSString *file = [desk stringByAppendingPathComponent:@"wtp-click.txt"];
  NSString *dir = [desk stringByAppendingPathComponent:@"wtp-clickdir"];
  NSArray *desks;
  NSNumber *dn;
  NSDictionary *viewer = nil;
  NSSet *before;
  NSDate *until;
  NSString *geometry;
  int height;

  client = [WTPClient connectWithTimeout:3.0];
  if (client == nil) {
    SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
  }
  geometry = [ShX(@"getdisplaygeometry")
      stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  if ([geometry length] == 0) {
    SKIP("xdotool cannot reach the display of the application")
  }
  height = [[[geometry componentsSeparatedByString:@" "] lastObject] intValue];
  [client waitUntilIdle:20.0];
  ShWrite(file, @"x");
  [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
  [NSThread sleepForTimeInterval:1.5];
  [client waitUntilIdle:10.0];
  desks = ShWindowsOfKind(client, WTPKindDesktop);
  dn = [desks count] > 0 ? [[desks objectAtIndex:0] objectForKey:WTPWindowNumber] : nil;
  PASS(dn != nil && ShItemNamed(client, dn, @"wtp-click.txt") != nil,
       "the desktop shows the file and the folder placed on it")

  /* A folder window opens by its key equivalent and takes the key; the desktop
   * is not key now.  (A window opened through the protocol does not take it.) */
  before =
      [NSSet setWithArray:[ShWindowsOfKind(client, WTPKindViewer) valueForKey:WTPWindowNumber]];
  ShX(@"key alt+n");
  until = [NSDate dateWithTimeIntervalSinceNow:10.0];
  while (viewer == nil && [until timeIntervalSinceNow] > 0) {
    NSArray *now = ShWindowsOfKind(client, WTPKindViewer);
    NSUInteger k;

    for (k = 0; k < [now count]; k++) {
      if (![before containsObject:[[now objectAtIndex:k] objectForKey:WTPWindowNumber]]) {
        viewer = [now objectAtIndex:k];
      }
    }
    usleep(100000);
  }
  PASS(viewer != nil, "a folder window opened")
  if (viewer == nil) {
    SKIP("without a folder window there is nothing to check")
  }
  Shrink(client, viewer);
  PASS([[ShWindowWithNumber(client, [viewer objectForKey:WTPWindowNumber])
           objectForKey:WTPWindowKey] boolValue],
       "the folder window is the key window")

  PASS(PointerOn(client, dn, @"wtp-click.txt", height), "the pointer is on the file's icon")
  ShX(@"click 1");
  [NSThread sleepForTimeInterval:0.5];
  [client waitUntilIdle:10.0];
  PASS([[ShItemNamed(client, dn, @"wtp-click.txt") objectForKey:WTPItemSelected] boolValue],
       "S-DESK-004 a click on a desktop icon selects it while a folder window is key")

  PASS(PointerOn(client, dn, @"wtp-clickdir", height), "the pointer is on the folder's icon")
  ShX(@"click --repeat 2 --delay 120 1");
  viewer = ShViewerFor(client, dir, 5.0);
  PASS(viewer != nil,
       "S-DESK-032 a double click on a desktop folder opens it while another window is key")
  if (viewer != nil) {
    Shrink(client, viewer);
  }

  /* The desktop stays answering after the second window opened, too. */
  PASS(PointerOn(client, dn, @"wtp-click.txt", height), "the pointer is on the file's icon again")
  ShX(@"click 1");
  [NSThread sleepForTimeInterval:0.5];
  [client waitUntilIdle:10.0];
  PASS([[ShItemNamed(client, dn, @"wtp-click.txt") objectForKey:WTPItemSelected] boolValue] &&
           ![[ShItemNamed(client, dn, @"wtp-clickdir") objectForKey:WTPItemSelected] boolValue],
       "S-DESK-004 the desktop still answers a click after the second window opened")

  /* Every folder window this file opened goes, whatever it shows: New
   * Workspace Window shows the root of the system disk, not the home folder,
   * and a window left behind would lie under the point a later file clicks
   * on the Desktop. */
  {
    NSArray *now = ShWindowsOfKind(client, WTPKindViewer);
    NSUInteger k;

    for (k = 0; k < [now count]; k++) {
      NSNumber *number = [[now objectAtIndex:k] objectForKey:WTPWindowNumber];

      if (![before containsObject:number]) {
        [client.app closeWindow:number];
      }
    }
    [client waitUntilIdle:10.0];
  }
  [fm removeItemAtPath:file error:NULL];
  [fm removeItemAtPath:dir error:NULL];
  END_SET("desktop icons answer clicks while a viewer is key")

  [pool release];
  return 0;
}
