/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWGoToFolderPanel.h"

#import "GWCompletionEditor.h"

#import <GWPlatform/GWShellPaths.h>

static const CGFloat Margin = 20;
static const CGFloat PanelWidth = 460;
static const CGFloat FieldHeight = 22;
static const CGFloat ButtonHeight = 24;
static const CGFloat ButtonWidth = 80;

@interface GWGoToFolderPanel () <NSWindowDelegate>
@end

@implementation GWGoToFolderPanel {
  NSPanel *_panel;
  NSTextField *_field;
  GWCompletionEditor *_editor;
  NSString *_base;
  NSString *_result;
  BOOL _running;
}

+ (NSString *)runWithBase:(NSString *)base
{
  GWGoToFolderPanel *dialog = [[GWGoToFolderPanel alloc] initWithBase:base];
  return [dialog run];
}

- (instancetype)initWithBase:(NSString *)base
{
  self = [super init];
  if (self != nil) {
    _base = [base copy];
    [self buildPanel];
  }
  return self;
}

- (void)buildPanel
{
  CGFloat height = Margin + 18 + 8 + FieldHeight + Margin + ButtonHeight + Margin;
  _panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, PanelWidth, height)
                                      styleMask:NSTitledWindowMask
                                        backing:NSBackingStoreBuffered
                                          defer:NO];
  [_panel setTitle:@"Go to Folder"];
  [_panel setReleasedWhenClosed:NO];
  [_panel setDelegate:self];
  NSView *content = [_panel contentView];

  CGFloat y = height - Margin - 18;
  NSTextField *label =
      [[NSTextField alloc] initWithFrame:NSMakeRect(Margin, y, PanelWidth - 2 * Margin, 18)];
  [label setStringValue:@"Go to the folder:"];
  [label setEditable:NO];
  [label setSelectable:NO];
  [label setBezeled:NO];
  [label setDrawsBackground:NO];
  [content addSubview:label];

  y -= 8 + FieldHeight;
  _field = [[NSTextField alloc]
      initWithFrame:NSMakeRect(Margin, y, PanelWidth - 2 * Margin, FieldHeight)];
  [_field setTarget:self];
  [_field setAction:@selector(confirm:)];
  [[_field cell] setScrollable:YES];
  [content addSubview:_field];

  NSButton *go = [[NSButton alloc] initWithFrame:NSMakeRect(PanelWidth - Margin - ButtonWidth,
                                                            Margin, ButtonWidth, ButtonHeight)];
  [go setTitle:@"Go"];
  [go setTarget:self];
  [go setAction:@selector(confirm:)];
  [content addSubview:go];

  NSButton *cancel =
      [[NSButton alloc] initWithFrame:NSMakeRect(PanelWidth - Margin - 2 * ButtonWidth - 12, Margin,
                                                 ButtonWidth, ButtonHeight)];
  [cancel setTitle:@"Cancel"];
  [cancel setTarget:self];
  [cancel setAction:@selector(cancel:)];
  [cancel setKeyEquivalent:@"\e"];
  [content addSubview:cancel];

  _editor = [[GWCompletionEditor alloc] initWithFrame:NSZeroRect];
  [_editor setFieldEditor:YES];
  __weak GWGoToFolderPanel *weakSelf = self;
  _editor.cancelHandler = ^{
    [weakSelf cancel:nil];
  };
  NSString *base = _base;
  _editor.suggestionProvider = ^NSString *(NSString *typed, BOOL explicitTab) {
    return GWFolderCompletionSuffix(typed, base);
  };
  [_panel setInitialFirstResponder:_field];
}

- (NSString *)run
{
  [_panel center];
  [_panel makeKeyAndOrderFront:nil];
  [_panel makeFirstResponder:_field];
  _running = YES;
  [NSApp runModalForWindow:_panel];
  _running = NO;
  [_editor stopSuggesting];
  [_panel orderOut:nil];
  return _result;
}

- (id)windowWillReturnFieldEditor:(NSWindow *)window toObject:(id)object
{
  return object == _field ? _editor : nil;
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
  _result = nil;
  [self finish];
}

- (void)confirm:(id)sender
{
  if (!_running) {
    return;
  }
  NSString *path = GWGoToFolderPath([_field stringValue], _base);
  if (path != nil && [[NSFileManager defaultManager] fileExistsAtPath:path]) {
    _result = path;
    [self finish];
    return;
  }
  /* Refused in place: an alert on top of a modal dialog would be a
   * second modal panel (Q-C-0010). */
  NSBeep();
  [_panel makeFirstResponder:_field];
  [_editor setSelectedRange:NSMakeRange([[_editor string] length], 0)];
}

@end
