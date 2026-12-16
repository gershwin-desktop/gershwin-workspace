/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWViewOptionsPanel.h"
#import "GWViewerWindowController.h"

static const CGFloat PanelHeight = 300;

static NSArray *OptionalColumns(void)
{
  return @[
    @"dateModified", @"dateCreated", @"size", @"kind", @"label", @"version", @"comments",
    @"dateLastOpened"
  ];
}

@implementation GWViewOptionsPanel {
  __weak GWViewerWindowController *_viewer;
  NSTextField *_heading;
  NSView *_controls;
}

+ (instancetype)sharedPanel
{
  static GWViewOptionsPanel *shared;
  if (shared == nil) {
    shared = [[self alloc]
        initWithContentRect:NSMakeRect(600, 300, 220, PanelHeight)
                  styleMask:NSTitledWindowMask | NSClosableWindowMask | NSResizableWindowMask
                    backing:NSBackingStoreBuffered
                      defer:NO];
  }
  return shared;
}

- (instancetype)initWithContentRect:(NSRect)rect
                          styleMask:(NSUInteger)style
                            backing:(NSBackingStoreType)backing
                              defer:(BOOL)defer
{
  self = [super initWithContentRect:rect styleMask:style backing:backing defer:defer];
  if (self != nil) {
    [self setTitle:@"View Options"];
    [self setReleasedWhenClosed:NO];
    [self setFloatingPanel:YES];
    [self setBecomesKeyOnlyIfNeeded:YES];
    /* Only the width is adjustable (S-VIEW-308). */
    NSRect frame = [self frame];
    [self setMinSize:NSMakeSize(160, NSHeight(frame))];
    [self setMaxSize:NSMakeSize(600, NSHeight(frame))];
    _heading = [[NSTextField alloc] initWithFrame:NSMakeRect(10, PanelHeight - 28, 200, 20)];
    [_heading setEditable:NO];
    [_heading setBordered:NO];
    [_heading setDrawsBackground:NO];
    [_heading setAutoresizingMask:NSViewWidthSizable | NSViewMinYMargin];
    [[self contentView] addSubview:_heading];
  }
  return self;
}

- (NSButton *)checkbox:(NSString *)title
                    at:(CGFloat)y
                 state:(BOOL)on
                action:(SEL)action
                   tag:(NSInteger)tag
{
  NSButton *box = [[NSButton alloc] initWithFrame:NSMakeRect(10, y, 200, 20)];
  [box setButtonType:NSSwitchButton];
  [box setTitle:title];
  [box setState:on ? NSOnState : NSOffState];
  [box setTarget:self];
  [box setAction:action];
  [box setTag:tag];
  [_controls addSubview:box];
  return box;
}

- (NSSlider *)slider:(NSString *)title
                  at:(CGFloat)y
                 min:(double)min
                 max:(double)max
               value:(double)value
              action:(SEL)action
{
  NSTextField *label = [[NSTextField alloc] initWithFrame:NSMakeRect(10, y + 20, 200, 16)];
  [label setStringValue:title];
  [label setEditable:NO];
  [label setBordered:NO];
  [label setDrawsBackground:NO];
  [_controls addSubview:label];
  NSSlider *slider = [[NSSlider alloc] initWithFrame:NSMakeRect(10, y, 190, 20)];
  [slider setMinValue:min];
  [slider setMaxValue:max];
  [slider setDoubleValue:value];
  [slider setTarget:self];
  [slider setAction:action];
  [slider setAutoresizingMask:NSViewWidthSizable];
  [_controls addSubview:slider];
  return slider;
}

- (void)followViewer:(GWViewerWindowController *)viewer
{
  _viewer = viewer;
  [_controls removeFromSuperview];
  _controls = [[NSView alloc]
      initWithFrame:NSMakeRect(0, 0, NSWidth([[self contentView] bounds]), PanelHeight - 36)];
  [_controls setAutoresizingMask:NSViewWidthSizable];
  [[self contentView] addSubview:_controls];
  if (viewer == nil) {
    [_heading setStringValue:@""];
    return;
  }
  [_heading setStringValue:[[viewer window] title]];
  NSString *type = viewer.viewType;
  CGFloat y = PanelHeight - 80;
  if ([type isEqualToString:@"icon"]) {
    NSString *icons = GWViewRecordIcons;
    [self slider:@"Icon size"
              at:y
             min:16
             max:128
           value:[[viewer viewOption:@"iconSize" ofRecord:icons] doubleValue]
          action:@selector(iconSizeChanged:)];
    y -= 46;
    [self slider:@"Grid spacing"
              at:y
             min:1
             max:100
           value:[[viewer viewOption:@"gridSpacing" ofRecord:icons] doubleValue]
          action:@selector(gridSpacingChanged:)];
    y -= 46;
    [self slider:@"Text size"
              at:y
             min:10
             max:16
           value:[[viewer viewOption:@"textSize" ofRecord:icons] doubleValue]
          action:@selector(iconTextSizeChanged:)];
    y -= 28;
    [self checkbox:@"Label on right"
                at:y
             state:![[viewer viewOption:@"labelOnBottom" ofRecord:icons] boolValue]
            action:@selector(labelPositionChanged:)
               tag:0];
    y -= 22;
    [self checkbox:@"Show item info"
                at:y
             state:[[viewer viewOption:@"showItemInfo" ofRecord:icons] boolValue]
            action:@selector(itemInfoChanged:)
               tag:0];
    y -= 22;
    [self checkbox:@"Snap to grid"
                at:y
             state:[[viewer viewOption:@"arrangeBy" ofRecord:icons] isEqual:@"grid"]
            action:@selector(snapChanged:)
               tag:0];
    return;
  }
  if ([type isEqualToString:@"list"] || [type isEqualToString:@"flow"]) {
    NSString *list = GWViewRecordList;
    [self slider:@"Text size"
              at:y
             min:10
             max:16
           value:[[viewer viewOption:@"textSize" ofRecord:list] doubleValue]
          action:@selector(listTextSizeChanged:)];
    y -= 28;
    [self checkbox:@"Use relative dates"
                at:y
             state:[[viewer viewOption:@"useRelativeDates" ofRecord:list] boolValue]
            action:@selector(relativeDatesChanged:)
               tag:0];
    y -= 26;
    NSArray *shown = [viewer visibleListColumns];
    NSInteger tag = 0;
    for (NSString *column in OptionalColumns()) {
      [self checkbox:column
                  at:y
               state:[shown containsObject:column]
              action:@selector(columnToggled:)
                 tag:tag++];
      y -= 20;
    }
  }
}

#pragma mark - Actions

- (void)iconSizeChanged:(NSSlider *)sender
{
  [_viewer setViewOption:@(round([sender doubleValue]))
                  forKey:@"iconSize"
                ofRecord:GWViewRecordIcons];
}

- (void)gridSpacingChanged:(NSSlider *)sender
{
  [_viewer setViewOption:@(round([sender doubleValue]))
                  forKey:@"gridSpacing"
                ofRecord:GWViewRecordIcons];
}

- (void)iconTextSizeChanged:(NSSlider *)sender
{
  [_viewer setViewOption:@(round([sender doubleValue]))
                  forKey:@"textSize"
                ofRecord:GWViewRecordIcons];
}

- (void)labelPositionChanged:(NSButton *)sender
{
  [_viewer setViewOption:@([sender state] != NSOnState)
                  forKey:@"labelOnBottom"
                ofRecord:GWViewRecordIcons];
}

- (void)itemInfoChanged:(NSButton *)sender
{
  [_viewer setViewOption:@([sender state] == NSOnState)
                  forKey:@"showItemInfo"
                ofRecord:GWViewRecordIcons];
}

- (void)snapChanged:(NSButton *)sender
{
  [_viewer setViewOption:[sender state] == NSOnState ? @"grid" : @"none"
                  forKey:@"arrangeBy"
                ofRecord:GWViewRecordIcons];
}

- (void)listTextSizeChanged:(NSSlider *)sender
{
  [_viewer setViewOption:@(round([sender doubleValue]))
                  forKey:@"textSize"
                ofRecord:GWViewRecordList];
}

- (void)relativeDatesChanged:(NSButton *)sender
{
  [_viewer setViewOption:@([sender state] == NSOnState)
                  forKey:@"useRelativeDates"
                ofRecord:GWViewRecordList];
}

- (void)columnToggled:(NSButton *)sender
{
  NSMutableArray *shown = [[_viewer visibleListColumns] mutableCopy];
  NSString *column = [OptionalColumns() objectAtIndex:(NSUInteger)[sender tag]];
  if ([sender state] == NSOnState) {
    [shown addObject:column];
  }
  else {
    [shown removeObject:column];
  }
  [_viewer setVisibleListColumns:shown];
}

@end
