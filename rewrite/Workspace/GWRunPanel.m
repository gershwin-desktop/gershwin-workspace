/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWRunPanel.h"

#include <unistd.h>

static const CGFloat Margin = 20;
static const CGFloat PanelWidth = 500;
static const CGFloat LabelHeight = 18;
static const CGFloat FieldHeight = 22;
static const CGFloat ButtonHeight = 24;
static const CGFloat ButtonWidth = 100;
static const CGFloat ButtonGap = 12;
/* The panel's top keeps this far below the menu bar. */
static const CGFloat BelowMenuBar = 14;
static const CGFloat MenuBarHeight = 22;

NSArray *GWRunCommandWords(NSString *line)
{
  NSMutableArray *words = [NSMutableArray array];
  NSMutableString *word = nil;
  BOOL quoted = NO;
  for (NSUInteger i = 0; i < [line length]; i++) {
    unichar c = [line characterAtIndex:i];
    if (c == '"') {
      quoted = !quoted;
      /* "" is an empty word, not nothing. */
      word = word ?: [NSMutableString string];
    }
    else if (!quoted && (c == ' ' || c == '\t')) {
      if (word != nil) {
        [words addObject:[word copy]];
        word = nil;
      }
    }
    else {
      word = word ?: [NSMutableString string];
      [word appendFormat:@"%C", c];
    }
  }
  if (word != nil) {
    [words addObject:[word copy]];
  }
  return (quoted || [words count] == 0) ? nil : words;
}

NSString *GWRunCommandExecutable(NSString *word)
{
  if ([word length] == 0) {
    return nil;
  }
  if ([word rangeOfString:@"/"].location != NSNotFound) {
    return access([word fileSystemRepresentation], X_OK) == 0 ? word : nil;
  }
  NSString *path = [[[NSProcessInfo processInfo] environment] objectForKey:@"PATH"];
  for (NSString *folder in [path componentsSeparatedByString:@":"]) {
    if ([folder length] == 0) {
      continue;
    }
    NSString *candidate = [folder stringByAppendingPathComponent:word];
    BOOL directory = NO;
    if ([[NSFileManager defaultManager] fileExistsAtPath:candidate isDirectory:&directory] &&
        !directory && access([candidate fileSystemRepresentation], X_OK) == 0) {
      return candidate;
    }
  }
  return nil;
}

@implementation GWRunPanel {
  NSPanel *_panel;
  NSTextField *_field;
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
  NSButton *button =
      [[NSButton alloc] initWithFrame:NSMakeRect(x, Margin, ButtonWidth, ButtonHeight)];
  [button setTitle:title];
  [button setTarget:self];
  [button setAction:action];
  [[_panel contentView] addSubview:button];
  return button;
}

- (void)buildPanel
{
  CGFloat height = Margin + LabelHeight + 8 + FieldHeight + Margin + ButtonHeight + Margin;
  _panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, PanelWidth, height)
                                      styleMask:NSTitledWindowMask
                                        backing:NSBackingStoreBuffered
                                          defer:NO];
  /* The question says what it is; the title bar carries no text. */
  [_panel setTitle:@""];
  [_panel setReleasedWhenClosed:NO];

  CGFloat y = height - Margin - LabelHeight;
  NSTextField *label = [[NSTextField alloc]
      initWithFrame:NSMakeRect(Margin, y, PanelWidth - 2 * Margin, LabelHeight)];
  [label setStringValue:@"Type the command to execute:"];
  [label setEditable:NO];
  [label setSelectable:NO];
  [label setBezeled:NO];
  [label setDrawsBackground:NO];
  [[_panel contentView] addSubview:label];

  y -= 8 + FieldHeight;
  _field = [[NSTextField alloc]
      initWithFrame:NSMakeRect(Margin, y, PanelWidth - 2 * Margin, FieldHeight)];
  [_field setTarget:self];
  [_field setAction:@selector(start:)];
  [[_field cell] setScrollable:YES];
  [[_panel contentView] addSubview:_field];

  NSButton *run = [self buttonTitled:@"Run"
                              action:@selector(start:)
                                   x:PanelWidth - Margin - ButtonWidth];
  [run setKeyEquivalent:@"\r"];
  NSButton *cancel = [self buttonTitled:@"Cancel"
                                 action:@selector(cancel:)
                                      x:PanelWidth - Margin - 2 * ButtonWidth - ButtonGap];
  [cancel setKeyEquivalent:@"\e"];
  [_panel setInitialFirstResponder:_field];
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
  NSArray *words = GWRunCommandWords([_field stringValue]);
  NSString *executable = words != nil ? GWRunCommandExecutable([words firstObject]) : nil;
  if (executable != nil) {
    NSTask *task = [[NSTask alloc] init];
    [task setLaunchPath:executable];
    [task setArguments:[words subarrayWithRange:NSMakeRange(1, [words count] - 1)]];
    [task setCurrentDirectoryPath:NSHomeDirectory()];
    @try {
      [task launch];
      [self finish];
      return;
    }
    @catch (NSException *exception) {
      NSLog(@"Run: %@ did not start: %@", executable, [exception reason]);
    }
  }
  /* Refused in place, so the line can be corrected. */
  NSBeep();
  [_panel makeFirstResponder:_field];
}

@end
