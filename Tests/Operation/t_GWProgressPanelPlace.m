/* t_GWProgressPanelPlace.m - the progress window opens near the top of the
 * screen like Go To and Run, and where the user last put it after that.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */
#import "AppearanceMetrics.h"
#import "GWProgressPanel.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSRect screen = NSMakeRect(0, 0, 1280, 800);
  NSSize size = NSMakeSize(460, 100);
  NSPoint p;

  [NSApplication sharedApplication];

  START_SET("placement")
  p = [GWProgressPanel topLeftForSavedPoint:nil size:size screenFrame:screen];
  PASS(p.x == 410 && p.y == 800 - METRICS_PANEL_SCREEN_TOP_GAP,
       "by default centered across, near the top like Go To and Run");
  p = [GWProgressPanel topLeftForSavedPoint:@"{100, 500}" size:size screenFrame:screen];
  PASS(p.x == 100 && p.y == 500, "where the user put it");
  p = [GWProgressPanel topLeftForSavedPoint:@"{5000, 500}" size:size screenFrame:screen];
  PASS(p.x == 410 && p.y == 800 - METRICS_PANEL_SCREEN_TOP_GAP,
       "a place off the screen is not used");
  p = [GWProgressPanel topLeftForSavedPoint:@"{100, 20}" size:size screenFrame:screen];
  PASS(p.y == 800 - METRICS_PANEL_SCREEN_TOP_GAP,
       "nor one that leaves the window below the screen");
  p = [GWProgressPanel topLeftForSavedPoint:@"garbage" size:size screenFrame:screen];
  PASS(p.x == 410, "an unreadable place is not used");
  END_SET("placement")

  START_SET("remembering")
  GWProgressPanel *panel = [GWProgressPanel sharedPanel];
  NSPanel *win = [panel panel];
  NSString *saved;

  [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"GWProgressPanelTopLeft"];
  [win setFrameTopLeftPoint:NSMakePoint(77, 88)];
  [[NSNotificationCenter defaultCenter] postNotificationName:NSWindowDidMoveNotification
                                                      object:win];
  PASS([[NSUserDefaults standardUserDefaults] stringForKey:@"GWProgressPanelTopLeft"] == nil,
       "the window's own layout before it is shown is not taken for the user's place");
  [win orderFront:nil];
  [win setFrameTopLeftPoint:NSMakePoint(123, 456)];
  [[NSNotificationCenter defaultCenter] postNotificationName:NSWindowDidMoveNotification
                                                      object:win];
  saved = [[NSUserDefaults standardUserDefaults] stringForKey:@"GWProgressPanelTopLeft"];
  PASS(saved != nil && NSEqualPoints(NSPointFromString(saved), NSMakePoint(123, 456)),
       "a move is remembered by the window's top left corner");
  [win orderOut:nil];
  [[NSUserDefaults standardUserDefaults] removeObjectForKey:@"GWProgressPanelTopLeft"];
  END_SET("remembering")

  [pool release];
  return 0;
}
