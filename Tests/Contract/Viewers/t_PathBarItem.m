/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_PathBarItem.m - the path bar appends the one selected item to the path
 * (S-VIEW-314), as the old application does.  The protocol does not tell
 * what the bar shows, so the test looks at the screen: how far right the
 * dark ink of the bar's row reaches grows when one item is selected, and
 * falls back with none or with several. */

#import "ViewersCommon.h"
#import <Foundation/Foundation.h>
#include <stdlib.h>

/* The right edge, in points of the window, of the dark ink in the path
 * bar's row; 0 when the row holds none. */
static NSInteger InkEdgeOnce(NSDictionary *window, NSString *shot)
{
  NSRect frame = NSRectFromString([window objectForKey:WTPWindowFrame]);
  NSString *display = [[[NSProcessInfo processInfo] environment] objectForKey:@"WTP_DISPLAY"];
  NSInteger screenHeight, bottom, left = 170, band = 22, status = 17;
  NSString *cmd;
  NSString *out;
  NSTask *task;
  NSPipe *pipe = [NSPipe pipe];
  NSData *data;
  NSInteger w = 0, x = 0;

  if (display == nil) {
    display = [[[NSProcessInfo processInfo] environment] objectForKey:@"DISPLAY"];
  }
  task = [[[NSTask alloc] init] autorelease];
  [task setLaunchPath:@"/bin/sh"];
  cmd = [NSString stringWithFormat:
                      @"DISPLAY=%@ import -window root %@ && DISPLAY=%@ xdotool getdisplaygeometry",
                      display, shot, display];
  [task setArguments:[NSArray arrayWithObjects:@"-c", cmd, nil]];
  [task setStandardOutput:pipe];
  [task launch];
  data = [[pipe fileHandleForReading] readDataToEndOfFile];
  [task waitUntilExit];
  out = [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease];
  screenHeight = [[[out componentsSeparatedByString:@" "] lastObject] integerValue];
  bottom = screenHeight - (NSInteger)NSMinY(frame);
  cmd =
      [NSString stringWithFormat:@"convert %@ -crop %ldx%ld+%ld+%ld +repage -colorspace Gray "
                                 @"-threshold 55%% -negate -trim "
                                 @"-format '%%w %%X' info:",
                                 shot, (long)(NSWidth(frame) - left - 4), (long)band,
                                 (long)(NSMinX(frame) + left), (long)(bottom - status - band - 4)];
  task = [[[NSTask alloc] init] autorelease];
  pipe = [NSPipe pipe];
  [task setLaunchPath:@"/bin/sh"];
  [task setArguments:[NSArray arrayWithObjects:@"-c", cmd, nil]];
  [task setStandardOutput:pipe];
  [task launch];
  data = [[pipe fileHandleForReading] readDataToEndOfFile];
  [task waitUntilExit];
  out = [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease];
  if ([[out componentsSeparatedByString:@" "] count] == 2) {
    w = [[[out componentsSeparatedByString:@" "] objectAtIndex:0] integerValue];
    x = [[[out componentsSeparatedByString:@" "] objectAtIndex:1] integerValue];
  }
  return w > 0 ? x + w : 0;
}

/* A screen grab can come back empty while the server is busy; the bar never
 * holds no ink, so an empty reading is taken again. */
static NSInteger InkEdge(NSDictionary *window, NSString *shot)
{
  NSInteger edge = 0;
  int attempt;

  for (attempt = 0; attempt < 3 && edge == 0; attempt++) {
    if (attempt > 0) {
      [NSThread sleepForTimeInterval:0.5];
    }
    edge = InkEdgeOnce(window, shot);
  }
  return edge;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("path bar item")
  NSString *root;
  NSNumber *n;
  NSDictionary *w;
  NSInteger none, one, two;
  NSString *shot;

  client = [WTPClient connectWithTimeout:3.0];
  if (client == nil) {
    SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
  }
  [client waitUntilIdle:20.0];
  /* The screen is read with ImageMagick; without it every edge would read 0
   * and the checks would fail for the wrong reason. */
  PASS(system("command -v import >/dev/null && command -v convert >/dev/null") == 0,
       "ImageMagick's import and convert are installed")
  root = VTempRoot(@"pathbar");
  VTouch(root, @"f.txt");
  VTouch(root, @"zz.txt");
  [client.app openFolder:root newBrowser:YES];
  [client waitUntilIdle:10.0];
  w = [client windowForPath:root];
  n = [w objectForKey:WTPWindowNumber];
  shot = [root stringByAppendingPathComponent:@"shot.png"];

  [client.app selectItems:[NSArray array] inWindow:n];
  [client waitUntilIdle:10.0];
  [NSThread sleepForTimeInterval:1.0];
  none = InkEdge([client windowForPath:root], shot);
  [client.app selectItems:[NSArray arrayWithObject:@"f.txt"] inWindow:n];
  [client waitUntilIdle:10.0];
  [NSThread sleepForTimeInterval:1.0];
  one = InkEdge([client windowForPath:root], shot);
  [client.app selectItems:[NSArray arrayWithObjects:@"f.txt", @"zz.txt", nil] inWindow:n];
  [client waitUntilIdle:10.0];
  [NSThread sleepForTimeInterval:1.0];
  two = InkEdge([client windowForPath:root], shot);
  PASS(none > 0, "S-VIEW-314 the path bar shows the folder's path (ink to %ld)", (long)none)
  PASS(one >= none + 20, "S-VIEW-314 one selected item is appended to the path (%ld after %ld)",
       (long)one, (long)none)
  PASS(labs(two - none) <= 3, "S-VIEW-314 several selected items are not (%ld, none %ld)",
       (long)two, (long)none)
  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  END_SET("path bar item")
  [pool release];
  return 0;
}
