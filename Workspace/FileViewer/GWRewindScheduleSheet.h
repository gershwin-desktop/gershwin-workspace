/*
 * GWRewindScheduleSheet.h - edits ~/Library/Rewind/Schedule, which the
 * NextBSD rewind job reads.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef GW_REWIND_SCHEDULE_SHEET_H
#define GW_REWIND_SCHEDULE_SHEET_H

#import <AppKit/AppKit.h>

@class GWRewindSchedule;

@interface GWRewindScheduleSheet : NSObject
{
  NSPanel *_sheet;
  NSButton *_enabledButton;
  NSPopUpButton *_frequencyPopUp;
  NSTextField *_timeField;
  NSPopUpButton *_keepPopUp;
  NSButton *_thinButton;
  NSButton *_beforeButton;
  NSButton *_lowButton;
  NSTextField *_statusField;
  GWRewindSchedule *_schedule;
}

/* Reads the schedule of home afresh and runs the sheet on window. */
- (void)beginForHome:(NSString *)home onWindow:(NSWindow *)window;

@end

#endif
