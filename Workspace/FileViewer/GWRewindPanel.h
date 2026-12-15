/*
 * GWRewindPanel.h - the Rewind window: a folder's snapshots, and getting
 * items back from them.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef GW_REWIND_PANEL_H
#define GW_REWIND_PANEL_H

#import <AppKit/AppKit.h>

@class GWRewindScheduleSheet;

@interface GWRewindPanel : NSObject
{
  NSPanel *_panel;
  NSTextField *_titleField;
  NSTableView *_snapshotTable;
  NSTableView *_itemTable;
  NSTextField *_statusField;
  NSButton *_scheduleButton;
  NSButton *_showButton;
  NSButton *_restoreButton;
  NSProgressIndicator *_spinner;
  GWRewindScheduleSheet *_scheduleSheet;
  NSDateFormatter *_dateFormatter;

  NSString *_folder;
  NSArray *_snapshots;
  NSArray *_items;
  /* Counts the folders asked for, so a listing that ends after the window
   * moved on to another folder is dropped. */
  unsigned _generation;
  /* GWRewindActivity bits: what the spinner and status line speak for. */
  unsigned _activity;
}

+ (GWRewindPanel *)sharedPanel;

/* Whether Rewind has anything to show for folder: it is on a ZFS dataset
 * with .zfs/snapshot.  Cheap enough for menu validation. */
+ (BOOL)isAvailableForFolder:(NSString *)folder;

/* Whether the snapshot schedule of the user's home can be set here. */
+ (BOOL)isScheduleAvailable;

/* Brings the window up on folder's snapshots. */
- (void)showForFolder:(NSString *)folder;

/* Brings the schedule sheet up, on the window. */
- (void)showSchedule;

@end

#endif
