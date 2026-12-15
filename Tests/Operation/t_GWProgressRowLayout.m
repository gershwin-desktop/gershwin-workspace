/* t_GWProgressRowLayout.m - a row of the progress window spans the whole
 * window: the room of a scroller that is not shown is not taken from it,
 * so the stop button keeps the same margin to the edge as the icon does.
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
  GWProgressPanel *panel;
  GWProgressRow *row;
  NSImageView *iconView = nil;
  NSTextField *titleField = nil;
  NSTextField *statusField = nil;
  NSProgressIndicator *bar = nil;
  NSButton *stop = nil;
  NSRect icon, title, status, barRect, stopRect, rowRect;
  NSView *view;
  NSEnumerator *e;

  [NSApplication sharedApplication];
  panel = [GWProgressPanel sharedPanel];
  row = [panel addRowWithDelegate:nil];
  e = [[row subviews] objectEnumerator];
  while ((view = [e nextObject]) != nil) {
    if ([view isKindOfClass:[NSImageView class]]) {
      iconView = (NSImageView *)view;
    }
    else if ([view isKindOfClass:[NSProgressIndicator class]]) {
      bar = (NSProgressIndicator *)view;
    }
    else if ([view isKindOfClass:[NSButton class]]) {
      stop = (NSButton *)view;
    }
    else if ([view isKindOfClass:[NSTextField class]]) {
      if (titleField == nil) {
        titleField = (NSTextField *)view;
      }
      else {
        statusField = (NSTextField *)view;
      }
    }
  }

  START_SET("the parts of a row")
  PASS(iconView != nil && titleField != nil && statusField != nil && bar != nil && stop != nil,
       "an icon, a title, a bar, a stop button and a status line");
  END_SET("the parts of a row")

  rowRect = [row frame];
  icon = [iconView frame];
  title = [titleField frame];
  status = [statusField frame];
  barRect = [bar frame];
  stopRect = [stop frame];

  START_SET("the row fills the window")
  PASS(NSWidth(rowRect) == METRICS_PROGRESS_WIN_WIDTH,
       "a row is as wide as the window while no scroller is shown");
  PASS(NSMaxX(stopRect) == NSWidth(rowRect) - METRICS_CONTENT_SIDE_MARGIN,
       "the stop button keeps the side margin to the window's edge");
  PASS(NSMinX(stopRect) == NSMaxX(barRect) + METRICS_SPACE_8, "the bar runs up to the stop button");
  PASS(NSMinX(icon) == METRICS_CONTENT_SIDE_MARGIN, "the icon keeps the side margin");
  END_SET("the row fills the window")

  START_SET("more rows than fit")
  NSMutableArray *more = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < METRICS_PROGRESS_MAX_VISIBLE_ROWS; i++) {
    [more addObject:[panel addRowWithDelegate:nil]];
  }
  PASS([[[panel panel] contentView] hasVerticalScroller],
       "a scroller comes with the row that does not fit");
  PASS(NSWidth([row frame]) < METRICS_PROGRESS_WIN_WIDTH, "the rows make room for it");
  for (i = 0; i < [more count]; i++) {
    [panel removeRow:[more objectAtIndex:i]];
  }
  PASS(![[[panel panel] contentView] hasVerticalScroller] &&
           NSWidth([row frame]) == METRICS_PROGRESS_WIN_WIDTH,
       "the scroller goes once the rows fit again");
  END_SET("more rows than fit")

  [panel removeRow:row];
  [pool release];
  return 0;
}
