/* t_GWProgressRowLayout.m - a row of the progress window is laid out like
 * a dialog: the 64 point icon at the content margins, the text column where
 * a dialog's text starts, room between the lines and a bar of button
 * height, so a copy reads like the alerts around it.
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

  START_SET("dialog measurements")
  PASS(NSWidth(icon) == METRICS_ICON_SIDE && NSHeight(icon) == METRICS_ICON_SIDE,
       "the icon is as big as a dialog's");
  PASS(NSMinX(icon) == METRICS_ICON_LEFT && NSMinY(icon) == METRICS_CONTENT_TOP_MARGIN,
       "the icon sits at the content margins");
  PASS(NSMinX(title) == METRICS_TEXT_LEFT && NSMinY(title) == METRICS_CONTENT_TOP_MARGIN,
       "the title starts where a dialog's text does");
  PASS([[titleField font] pointSize] == 13.0, "the title is in the System Font");
  PASS([[statusField font] pointSize] == 11.0, "the status is in the Small System Font");
  PASS(NSMinY(barRect) == NSMaxY(title) + METRICS_TITLE_MESSAGE_GAP &&
           NSMinX(barRect) == METRICS_TEXT_LEFT,
       "the bar follows the title after the dialog's line gap");
  PASS(NSHeight(barRect) == METRICS_BUTTON_HEIGHT, "the bar is as tall as a push button");
  PASS(NSMinY(status) == NSMaxY(barRect) + METRICS_TITLE_MESSAGE_GAP,
       "the status follows the bar after the same gap");
  PASS(NSHeight(rowRect) == NSMaxY(status) + METRICS_CONTENT_BOTTOM_MARGIN,
       "the row ends at the dialog's bottom margin under the status");
  PASS(NSHeight(rowRect) >= NSMaxY(icon) + METRICS_CONTENT_BOTTOM_MARGIN,
       "the row has room for the icon and the bottom margin");
  PASS(NSMinX(stopRect) == NSMaxX(barRect) + 8.0 &&
           NSMaxX(stopRect) == NSWidth(rowRect) - METRICS_CONTENT_SIDE_MARGIN,
       "the stop button ends the bar at the side margin");
  PASS(fabs(NSMidY(stopRect) - NSMidY(barRect)) <= 0.5, "the stop button is centered on the bar");
  END_SET("dialog measurements")

  [panel removeRow:row];
  [pool release];
  return 0;
}
