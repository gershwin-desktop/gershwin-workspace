/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWGoToFolderPanel.h"

#import <GWPlatform/GWShellPaths.h>

static const CGFloat Margin = 20;
static const CGFloat PanelWidth = 460;
static const CGFloat FieldHeight = 22;
static const CGFloat ButtonHeight = 24;
static const CGFloat ButtonWidth = 80;
/* Long enough that a fast typist sees no flicker, short enough to feel
 * immediate (Q-C-0008). */
static const NSTimeInterval SuggestionDelay = 0.15;

@class GWGoToFolderPanel;

@interface GWGoToFolderPanel () <NSTextFieldDelegate, NSWindowDelegate>
- (void)cancel:(id)sender;
@end

/* The field editor of the path field: it draws the suggestion and takes
 * it over, and the typed text never holds it until then (Q-C-0006). */
@interface GWCompletionEditor : NSTextView
@property (nonatomic, copy) NSString *suggestion;
@property (nonatomic, weak) GWGoToFolderPanel *owner;
- (BOOL)caretAtEnd;
@end

@implementation GWCompletionEditor

- (BOOL)caretAtEnd
{
  NSRange selection = [self selectedRange];
  return selection.length == 0 && selection.location == [[self string] length];
}

- (NSDictionary *)suggestionAttributes
{
  NSFont *font = [self font] ?: [NSFont userFontOfSize:0];
  return @{ NSFontAttributeName : font, NSForegroundColorAttributeName : [NSColor grayColor] };
}

- (void)setSuggestion:(NSString *)suggestion
{
  _suggestion = [suggestion copy];
  /* A field editor sizes itself to its text; the grey rest must fit too
   * or it would be clipped. */
  CGFloat extra = [_suggestion length] > 0
                      ? [_suggestion sizeWithAttributes:[self suggestionAttributes]].width + 4
                      : 0;
  NSFont *font = [self font] ?: [NSFont userFontOfSize:0];
  CGFloat text = [[self string] sizeWithAttributes:@{ NSFontAttributeName : font }].width;
  [self setMinSize:NSMakeSize(text + extra + 2 * [[self textContainer] lineFragmentPadding],
                              [self minSize].height)];
  [self sizeToFit];
  [self setNeedsDisplay:YES];
}

/* Accepting is inserting: the text then holds what was shown. */
- (BOOL)acceptSuggestion
{
  if ([_suggestion length] == 0 || ![self caretAtEnd]) {
    return NO;
  }
  NSString *rest = _suggestion;
  self.suggestion = nil;
  [self insertText:rest];
  return YES;
}

- (void)keyDown:(NSEvent *)event
{
  NSString *keys = [event charactersIgnoringModifiers];
  unichar key = [keys length] == 1 ? [keys characterAtIndex:0] : 0;
  if (key == 0x1b) {
    [_owner cancel:self];
    return;
  }
  if (key == NSRightArrowFunctionKey && [self acceptSuggestion]) {
    return;
  }
  [super keyDown:event];
}

- (void)moveRight:(id)sender
{
  if (![self acceptSuggestion]) {
    [super moveRight:sender];
  }
}

- (void)insertTab:(id)sender
{
  if (![self acceptSuggestion]) {
    [super insertTab:sender];
  }
}

- (void)cancelOperation:(id)sender
{
  [_owner cancel:self];
}

- (void)setSelectedRange:(NSRange)range
                affinity:(NSSelectionAffinity)affinity
          stillSelecting:(BOOL)flag
{
  [super setSelectedRange:range affinity:affinity stillSelecting:flag];
  /* The suggestion shows only while the caret is at the end (Q-C-0007). */
  [self setNeedsDisplay:YES];
}

- (void)drawRect:(NSRect)rect
{
  [super drawRect:rect];
  NSUInteger glyphs = [[self layoutManager] numberOfGlyphs];
  if ([_suggestion length] == 0 || glyphs == 0 || ![self caretAtEnd]) {
    return;
  }
  NSRect last = [[self layoutManager] boundingRectForGlyphRange:NSMakeRange(glyphs - 1, 1)
                                                inTextContainer:[self textContainer]];
  NSPoint origin = [self textContainerOrigin];
  [_suggestion drawAtPoint:NSMakePoint(NSMaxX(last) + origin.x, NSMinY(last) + origin.y)
            withAttributes:[self suggestionAttributes]];
}

@end

@implementation GWGoToFolderPanel {
  NSPanel *_panel;
  NSTextField *_field;
  GWCompletionEditor *_editor;
  NSString *_base;
  NSString *_result;
  NSTimer *_timer;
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
  [_field setDelegate:self];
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
  _editor.owner = self;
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
  [_timer invalidate];
  _timer = nil;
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

#pragma mark - Suggestion

- (void)controlTextDidChange:(NSNotification *)note
{
  _editor.suggestion = nil;
  [_timer invalidate];
  /* The dialog runs modal, so the timer must fire in that mode too. */
  _timer = [NSTimer timerWithTimeInterval:SuggestionDelay
                                   target:self
                                 selector:@selector(suggest:)
                                 userInfo:nil
                                  repeats:NO];
  [[NSRunLoop currentRunLoop] addTimer:_timer forMode:NSDefaultRunLoopMode];
  [[NSRunLoop currentRunLoop] addTimer:_timer forMode:NSModalPanelRunLoopMode];
}

- (void)suggest:(NSTimer *)timer
{
  _timer = nil;
  if (![_editor caretAtEnd]) {
    return;
  }
  _editor.suggestion = GWFolderCompletionSuffix([_editor string], _base);
}

@end
