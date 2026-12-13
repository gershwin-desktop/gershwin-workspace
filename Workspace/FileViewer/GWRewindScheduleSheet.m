/*
 * GWRewindScheduleSheet.m - edits ~/Library/Rewind/Schedule, which the
 * NextBSD rewind job reads.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWRewindScheduleSheet.h"
#import "GWRewind.h"
#import "AppearanceMetrics.h"

static const float SheetWidth = 460.0;
static const float LabelWidth = 120.0;
static const float PopUpWidth = 180.0;
static const float CheckHeight = 18.0;
static const float StatusHeight = 32.0;

@implementation GWRewindScheduleSheet

- (void)dealloc
{
  [_sheet release];
  [_schedule release];
  [super dealloc];
}

- (NSTextField *)labelWithTitle:(NSString *)title frame:(NSRect)frame
{
  NSTextField *label = [[[NSTextField alloc] initWithFrame: frame] autorelease];

  [label setStringValue: title];
  [label setEditable: NO];
  [label setSelectable: NO];
  [label setBezeled: NO];
  [label setDrawsBackground: NO];
  [label setAlignment: NSRightTextAlignment];
  return label;
}

- (NSButton *)checkWithTitle:(NSString *)title frame:(NSRect)frame
{
  NSButton *check = [[[NSButton alloc] initWithFrame: frame] autorelease];

  [check setButtonType: NSSwitchButton];
  [check setTitle: title];
  return check;
}

- (NSButton *)buttonWithTitle:(NSString *)title action:(SEL)action frame:(NSRect)frame
{
  NSButton *button = [[[NSButton alloc] initWithFrame: frame] autorelease];

  [button setButtonType: NSMomentaryPushInButton];
  [button setBezelStyle: NSRoundedBezelStyle];
  [button setTitle: title];
  [button setTarget: self];
  [button setAction: action];
  return button;
}

- (void)buildSheet
{
  float inner = SheetWidth - 2 * METRICS_CONTENT_SIDE_MARGIN;
  float fieldX = METRICS_CONTENT_SIDE_MARGIN + LabelWidth + METRICS_SPACE_8;
  float height = METRICS_CONTENT_TOP_MARGIN + CheckHeight
                 + METRICS_SPACE_12 + 3 * METRICS_TEXT_INPUT_FIELD_HEIGHT + 2 * METRICS_SPACE_8
                 + METRICS_SPACE_12 + 3 * CheckHeight + 2 * METRICS_SPACE_8
                 + METRICS_SPACE_12 + StatusHeight
                 + METRICS_BUTTON_VERT_INTERSPACE + METRICS_BUTTON_HEIGHT
                 + METRICS_CONTENT_BOTTOM_MARGIN;
  float top = height - METRICS_CONTENT_TOP_MARGIN;
  float buttonY = METRICS_CONTENT_BOTTOM_MARGIN;
  float x;
  NSView *content;
  NSButton *button;
  NSEnumerator *e;
  NSString *title;

  _sheet = [[NSPanel alloc] initWithContentRect: NSMakeRect(0, 0, SheetWidth, height)
                                      styleMask: NSTitledWindowMask
                                        backing: NSBackingStoreBuffered
                                          defer: YES];
  [_sheet setTitle: NSLocalizedString(@"Rewind Schedule", @"")];
  content = [_sheet contentView];

  top -= CheckHeight;
  _enabledButton = [self checkWithTitle: NSLocalizedString(@"Take snapshots of my home folder", @"")
                                  frame: NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, top, inner,
                                                    CheckHeight)];
  [_enabledButton setTarget: self];
  [_enabledButton setAction: @selector(controlsChanged:)];
  [content addSubview: _enabledButton];

  top -= METRICS_SPACE_12 + METRICS_TEXT_INPUT_FIELD_HEIGHT;
  [content addSubview: [self labelWithTitle: NSLocalizedString(@"Take one:", @"")
                                      frame: NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, top - 2,
                                                        LabelWidth,
                                                        METRICS_TEXT_INPUT_FIELD_HEIGHT)]];
  _frequencyPopUp = [[[NSPopUpButton alloc]
                       initWithFrame: NSMakeRect(fieldX, top, PopUpWidth,
                                                 METRICS_TEXT_INPUT_FIELD_HEIGHT)
                           pullsDown: NO] autorelease];
  /* In the order of +frequencies. */
  e = [[NSArray arrayWithObjects: NSLocalizedString(@"Every 15 Minutes", @""),
                                  NSLocalizedString(@"Every Hour", @""),
                                  NSLocalizedString(@"Every Day", @""),
                                  NSLocalizedString(@"Every Week", @""), nil] objectEnumerator];
  while ((title = [e nextObject]) != nil)
    {
      [_frequencyPopUp addItemWithTitle: title];
    }
  [_frequencyPopUp setTarget: self];
  [_frequencyPopUp setAction: @selector(controlsChanged:)];
  [content addSubview: _frequencyPopUp];

  top -= METRICS_SPACE_8 + METRICS_TEXT_INPUT_FIELD_HEIGHT;
  [content addSubview: [self labelWithTitle: NSLocalizedString(@"At:", @"")
                                      frame: NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, top - 2,
                                                        LabelWidth,
                                                        METRICS_TEXT_INPUT_FIELD_HEIGHT)]];
  _timeField = [[[NSTextField alloc]
                  initWithFrame: NSMakeRect(fieldX, top, 60, METRICS_TEXT_INPUT_FIELD_HEIGHT)]
                 autorelease];
  [_timeField setToolTip: NSLocalizedString(@"The time of day, as HH:MM", @"")];
  [content addSubview: _timeField];

  top -= METRICS_SPACE_8 + METRICS_TEXT_INPUT_FIELD_HEIGHT;
  [content addSubview: [self labelWithTitle: NSLocalizedString(@"Keep them for:", @"")
                                      frame: NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, top - 2,
                                                        LabelWidth,
                                                        METRICS_TEXT_INPUT_FIELD_HEIGHT)]];
  _keepPopUp = [[[NSPopUpButton alloc]
                  initWithFrame: NSMakeRect(fieldX, top, PopUpWidth,
                                            METRICS_TEXT_INPUT_FIELD_HEIGHT)
                      pullsDown: NO] autorelease];
  /* In the order of +keepDayChoices. */
  e = [[NSArray arrayWithObjects: NSLocalizedString(@"1 Week", @""),
                                  NSLocalizedString(@"2 Weeks", @""),
                                  NSLocalizedString(@"30 Days", @""),
                                  NSLocalizedString(@"90 Days", @""), nil] objectEnumerator];
  while ((title = [e nextObject]) != nil)
    {
      [_keepPopUp addItemWithTitle: title];
    }
  [content addSubview: _keepPopUp];

  top -= METRICS_SPACE_12 + CheckHeight;
  _thinButton = [self checkWithTitle: NSLocalizedString(@"After two days, keep one snapshot a day", @"")
                               frame: NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, top, inner,
                                                 CheckHeight)];
  [content addSubview: _thinButton];
  top -= METRICS_SPACE_8 + CheckHeight;
  _beforeButton = [self checkWithTitle: NSLocalizedString(@"Take a snapshot before each system update", @"")
                                 frame: NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, top, inner,
                                                   CheckHeight)];
  [content addSubview: _beforeButton];
  top -= METRICS_SPACE_8 + CheckHeight;
  _lowButton = [self checkWithTitle: NSLocalizedString(@"Remove the oldest when the disk is almost full", @"")
                              frame: NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, top, inner,
                                                CheckHeight)];
  [content addSubview: _lowButton];

  top -= METRICS_SPACE_12 + StatusHeight;
  _statusField = [self labelWithTitle: @""
                                frame: NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, top, inner,
                                                  StatusHeight)];
  [_statusField setAlignment: NSLeftTextAlignment];
  [_statusField setFont: [NSFont systemFontOfSize: [NSFont smallSystemFontSize]]];
  [content addSubview: _statusField];

  x = SheetWidth - METRICS_CONTENT_SIDE_MARGIN - METRICS_BUTTON_MIN_WIDTH;
  button = [self buttonWithTitle: NSLocalizedString(@"Save", @"")
                          action: @selector(save:)
                           frame: NSMakeRect(x, buttonY, METRICS_BUTTON_MIN_WIDTH,
                                             METRICS_BUTTON_HEIGHT)];
  [button setKeyEquivalent: @"\r"];
  [content addSubview: button];
  x -= METRICS_BUTTON_HORIZ_INTERSPACE + METRICS_BUTTON_MIN_WIDTH;
  button = [self buttonWithTitle: NSLocalizedString(@"Cancel", @"")
                          action: @selector(cancel:)
                           frame: NSMakeRect(x, buttonY, METRICS_BUTTON_MIN_WIDTH,
                                             METRICS_BUTTON_HEIGHT)];
  [button setKeyEquivalent: @"\e"];
  [content addSubview: button];
  [content addSubview: [self buttonWithTitle: NSLocalizedString(@"Snapshot Now", @"")
                                      action: @selector(snapshotNow:)
                                       frame: NSMakeRect(METRICS_CONTENT_SIDE_MARGIN, buttonY,
                                                         METRICS_BUTTON_MIN_WIDTH + 20,
                                                         METRICS_BUTTON_HEIGHT)]];
}

- (void)showStatus
{
  NSDictionary *status = [_schedule status];
  NSDate *latest = GWRewindDateFromSnapshotName([status objectForKey: @"latest"]);
  NSString *text = @"";

  if (status != nil)
    {
      NSString *used = [NSString stringWithFormat: @"%.1f MB",
                                   [[status objectForKey: @"used"] doubleValue] / 1048576.0];

      if (latest != nil)
        {
          NSDateFormatter *f = [[[NSDateFormatter alloc] init] autorelease];

          [f setDateStyle: NSDateFormatterMediumStyle];
          [f setTimeStyle: NSDateFormatterShortStyle];
          text = [NSString stringWithFormat:
                             NSLocalizedString(@"%@ snapshots, the latest from %@, using %@.", @""),
                           [status objectForKey: @"count"], [f stringFromDate: latest], used];
        }
      else
        {
          text = [NSString stringWithFormat: NSLocalizedString(@"%@ snapshots, using %@.", @""),
                                             [status objectForKey: @"count"], used];
        }
    }
  [_statusField setStringValue: text];
}

- (void)updateEnabledControls
{
  BOOL on = ([_enabledButton state] == NSOnState);
  NSString *frequency = [[GWRewindSchedule frequencies]
                          objectAtIndex: [_frequencyPopUp indexOfSelectedItem]];

  [_frequencyPopUp setEnabled: on];
  /* The time of day only means something for daily and weekly ones. */
  [_timeField setEnabled: on && ([frequency isEqual: @"daily"] || [frequency isEqual: @"weekly"])];
  [_keepPopUp setEnabled: on];
  [_thinButton setEnabled: on];
  [_beforeButton setEnabled: on];
  [_lowButton setEnabled: on];
}

- (void)controlsChanged:(id)sender
{
  [self updateEnabledControls];
}

- (void)beginForHome:(NSString *)home onWindow:(NSWindow *)window
{
  if (_sheet == nil)
    {
      [self buildSheet];
    }
  ASSIGN(_schedule, [[[GWRewindSchedule alloc] initWithHome: home] autorelease]);

  [_enabledButton setState: [_schedule isEnabled] ? NSOnState : NSOffState];
  [_frequencyPopUp selectItemAtIndex: [[GWRewindSchedule frequencies]
                                        indexOfObject: [_schedule frequency]]];
  [_timeField setStringValue: [_schedule time]];
  [_keepPopUp selectItemAtIndex: [[GWRewindSchedule keepDayChoices]
                                   indexOfObject: [NSNumber numberWithInt:
                                                              [_schedule keepDays]]]];
  [_thinButton setState: [_schedule thinsOut] ? NSOnState : NSOffState];
  [_beforeButton setState: [_schedule snapshotsBeforeUpdate] ? NSOnState : NSOffState];
  [_lowButton setState: [_schedule removesOldestWhenLow] ? NSOnState : NSOffState];
  [self updateEnabledControls];
  [self showStatus];

  [NSApp beginSheet: _sheet
     modalForWindow: window
      modalDelegate: nil
     didEndSelector: NULL
        contextInfo: NULL];
}

- (void)endSheet
{
  [NSApp endSheet: _sheet];
  [_sheet orderOut: self];
}

- (void)reportError:(NSError *)error
{
  NSRunAlertPanel(NSLocalizedString(@"Rewind", @""), @"%@", NSLocalizedString(@"OK", @""), nil,
                  nil, [error localizedDescription]);
}

- (void)save:(id)sender
{
  NSError *error = nil;

  [_schedule setEnabled: [_enabledButton state] == NSOnState];
  [_schedule setFrequency: [[GWRewindSchedule frequencies]
                             objectAtIndex: [_frequencyPopUp indexOfSelectedItem]]];
  [_schedule setTime: [[_timeField stringValue]
                        stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]]];
  [_schedule setKeepDays: [[[GWRewindSchedule keepDayChoices]
                             objectAtIndex: [_keepPopUp indexOfSelectedItem]] intValue]];
  [_schedule setThinsOut: [_thinButton state] == NSOnState];
  [_schedule setSnapshotsBeforeUpdate: [_beforeButton state] == NSOnState];
  [_schedule setRemovesOldestWhenLow: [_lowButton state] == NSOnState];

  /* A bad time keeps the sheet up, so what was typed can be fixed. */
  if ([_schedule writeWithError: &error] == NO)
    {
      [self reportError: error];
      return;
    }
  [self endSheet];
}

- (void)cancel:(id)sender
{
  [self endSheet];
}

- (void)snapshotNow:(id)sender
{
  NSError *error = nil;

  if ([_schedule requestSnapshotNowWithError: &error] == NO)
    {
      [self reportError: error];
      return;
    }
  /* The job runs every minute; say so rather than leave the user waiting
   * for something to appear at once. */
  [_statusField setStringValue:
                  NSLocalizedString(@"A snapshot will be taken within a minute.", @"")];
}

@end
