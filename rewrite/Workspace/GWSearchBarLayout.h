/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The layout of one line of the search bar (S-SRCH-017): the scope line
 * and each criteria row.  A pure function of the line's width, the scale
 * factor and what each widget needs, so it is computed once per size and
 * applied in one pass, and a unit test can check it without a window. */

#import "GWPanelMetrics.h"

/* A line of the bar: a push button of the classic dialogs with the room
 * around it the classic scope bar leaves above and below. */
static const CGFloat GWSearchBarLineHeight = 30;
/* The height of every control on a line: push buttons, segmented
 * controls, pop-ups. */
static const CGFloat GWSearchBarControlHeight = GWMetricsButtonHeight;
/* From the bar's edges to the first and the last widget, and between the
 * widgets of a group. */
static const CGFloat GWSearchBarMargin = GWMetricsLabelGap;
static const CGFloat GWSearchBarGap = GWMetricsLabelGap;
/* At least this much free room between the group on the left and the
 * group on the right; less and the right group gives way. */
static const CGFloat GWSearchBarGroupGap = GWMetricsControlGap;

typedef struct {
  /* The width the widget needs in points; a label's text width.  A
   * widget of no width is not shown and takes no room. */
  CGFloat width;
  /* The widget's height.  The bar's labels are as tall as its controls
   * and centre their text as a control centres its title. */
  CGFloat height;
  /* In the group kept at the right edge, else in the group at the left. */
  BOOL right;
  /* 0: always shown.  1 and up: hidden when the line is too narrow, 1
   * first, then 2, so the count gives way before anything else. */
  int givesWay;
} GWSearchBarItem;

/* Frames of count items in a line width points wide, origin at the line's
 * top left, y down, on whole device pixels of scale.  The left group runs
 * from the left margin, the right group ends at the right margin.  When
 * the two do not fit with GWSearchBarGroupGap between them, items give way
 * by their rank; when that is not enough, the right group stays after the
 * left one and is clipped at the right edge.  Nothing ever overlaps.  A
 * hidden item gets NSZeroRect. */
void GWSearchBarLayOutLine(CGFloat width, CGFloat scale, const GWSearchBarItem *items,
                           NSUInteger count, NSRect *frames);
