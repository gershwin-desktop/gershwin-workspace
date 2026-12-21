/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWRunPanel.h"
#import "GWPanelMetrics.h"

#import "GWCompletionEditor.h"
#import "GWRunCompletion.h"

static const CGFloat PanelWidth = 500;
static const CGFloat LabelHeight = 18;
static const CGFloat ButtonWidth = 100;
/* The panel's top keeps this far below the menu bar. */
static const CGFloat BelowMenuBar = 14;
static const CGFloat MenuBarHeight = 22;

@interface GWRunPanel () <NSWindowDelegate>
@end

@implementation GWRunPanel {
  NSPanel *_panel;
  NSTextField *_field;
  GWCompletionEditor *_editor;
  GWListingCache *_listings;
  BOOL _running;
}

+ (void)run
{
  GWRunPanel *dialog = [[GWRunPanel alloc] init];
  [dialog buildPanel];
  [dialog runModal];
}

- (NSButton *)buttonTitled:(NSString *)title action:(SEL)action x:(CGFloat)x
{
  NSButton *button = [[NSButton alloc]
      initWithFrame:NSMakeRect(x, GWPanelMargin, ButtonWidth, GWPanelButtonHeight)];
  [button setTitle:title];
  [button setTarget:self];
  [button setAction:action];
  [[_panel contentView] addSubview:button];
  return button;
}

- (void)buildPanel
{
  CGFloat height = GWPanelMargin + LabelHeight + 8 + GWPanelFieldHeight + GWPanelMargin +
                   GWPanelButtonHeight + GWPanelMargin;
  _panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, PanelWidth, height)
                                      styleMask:NSTitledWindowMask
                                        backing:NSBackingStoreBuffered
                                          defer:NO];
  /* The question says what it is; the title bar carries no text. */
  [_panel setTitle:@""];
  [_panel setReleasedWhenClosed:NO];
  [_panel setDelegate:self];

  CGFloat y = height - GWPanelMargin - LabelHeight;
  NSTextField *label = [[NSTextField alloc]
      initWithFrame:NSMakeRect(GWPanelMargin, y, PanelWidth - 2 * GWPanelMargin, LabelHeight)];
  [label setStringValue:@"Type the command to execute:"];
  [label setEditable:NO];
  [label setSelectable:NO];
  [label setBezeled:NO];
  [label setDrawsBackground:NO];
  [[_panel contentView] addSubview:label];

  y -= 8 + GWPanelFieldHeight;
  _field = [[NSTextField alloc]
      initWithFrame:NSMakeRect(GWPanelMargin, y, PanelWidth - 2 * GWPanelMargin,
                               GWPanelFieldHeight)];
  [_field setTarget:self];
  [_field setAction:@selector(start:)];
  [[_field cell] setScrollable:YES];
  [[_panel contentView] addSubview:_field];

  NSButton *run = [self buttonTitled:@"Run"
                              action:@selector(start:)
                                   x:PanelWidth - GWPanelMargin - ButtonWidth];
  [run setKeyEquivalent:@"\r"];
  NSButton *cancel = [self buttonTitled:@"Cancel"
                                 action:@selector(cancel:)
                                      x:PanelWidth - GWPanelMargin - 2 * ButtonWidth - GWPanelGap];
  [cancel setKeyEquivalent:@"\e"];
  [_panel setInitialFirstResponder:_field];

  /* Listings are reused for a few seconds, so typing does not rescan. */
  _listings = [[GWListingCache alloc]
      initWithClock:^NSTimeInterval {
        return [NSDate timeIntervalSinceReferenceDate];
      }];
  _editor = [[GWCompletionEditor alloc] initWithFrame:NSZeroRect];
  [_editor setFieldEditor:YES];
  __weak GWRunPanel *weakSelf = self;
  _editor.cancelHandler = ^{
    [weakSelf cancel:nil];
  };
  _editor.suggestionProvider = ^NSString *(NSString *typed, BOOL explicitTab) {
    GWRunPanel *panel = weakSelf;
    return panel == nil ? nil
                        : GWRunCompletionSuffix(typed, explicitTab, GWRunApplicationFolders(),
                                                GWRunPathFolders(), panel->_listings);
  };
}

- (id)windowWillReturnFieldEditor:(NSWindow *)window toObject:(id)object
{
  return object == _field ? _editor : nil;
}

- (void)runModal
{
  /* Centred near the top of the screen, under the menu bar, where the
   * progress window also opens (S-OPS-202). */
  NSRect screen = [[NSScreen mainScreen] frame];
  NSRect frame = [_panel frame];
  [_panel
      setFrameOrigin:NSMakePoint(floor(NSMidX(screen) - NSWidth(frame) / 2),
                                 NSMaxY(screen) - MenuBarHeight - BelowMenuBar - NSHeight(frame))];
  [_panel makeKeyAndOrderFront:nil];
  [_panel makeFirstResponder:_field];
  _running = YES;
  [NSApp runModalForWindow:_panel];
  [_editor stopSuggesting];
  [_panel orderOut:nil];
}

- (void)finish
{
  if (_running) {
    _running = NO;
    [NSApp stopModal];
  }
}

- (void)cancel:(id)sender
{
  [self finish];
}

- (void)start:(id)sender
{
  if (!_running) {
    return;
  }
  GWRunTarget *target = GWRunTargetForLine([_field stringValue], GWRunApplicationFolders());
  if ([self open:target]) {
    [self finish];
    return;
  }
  /* Refused in place, so the line can be corrected. */
  NSBeep();
  [_panel makeFirstResponder:_field];
}

/* YES when the target was started. */
- (BOOL)open:(GWRunTarget *)target
{
  if (target == nil) {
    return NO;
  }
  NSWorkspace *workspace = [NSWorkspace sharedWorkspace];
  if (target.kind == GWRunTargetURL) {
    NSURL *url = [NSURL URLWithString:target.location];
    return url != nil && [workspace openURL:url];
  }
  if (target.kind == GWRunTargetApplication) {
    return [workspace launchApplication:target.location];
  }
  NSTask *task = [[NSTask alloc] init];
  [task setLaunchPath:target.location];
  [task setArguments:target.arguments];
  [task setCurrentDirectoryPath:NSHomeDirectory()];
  @try {
    [task launch];
    return YES;
  }
  @catch (NSException *exception) {
    NSLog(@"Run: %@ did not start: %@", target.location, [exception reason]);
    return NO;
  }
}

@end
