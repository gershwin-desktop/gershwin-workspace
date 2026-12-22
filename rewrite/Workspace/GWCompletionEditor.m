/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWCompletionEditor.h"

/* Long enough that a fast typist sees no flicker, short enough to feel
 * immediate (Q-C-0008). */
static const NSTimeInterval SuggestionDelay = 0.15;

@implementation GWCompletionEditor {
  NSTimer *_timer;
}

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

- (void)stopSuggesting
{
  [_timer invalidate];
  _timer = nil;
  self.suggestion = nil;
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

#pragma mark - Typing

- (void)didChangeText
{
  [super didChangeText];
  [self stopSuggesting];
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
  if (_suggestionProvider != nil && [self caretAtEnd]) {
    self.suggestion = _suggestionProvider([self string], NO);
  }
}

- (void)keyDown:(NSEvent *)event
{
  NSString *keys = [event charactersIgnoringModifiers];
  unichar key = [keys length] == 1 ? [keys characterAtIndex:0] : 0;
  if (key == 0x1b && _cancelHandler != nil) {
    _cancelHandler();
    return;
  }
  if (key == NSRightArrowFunctionKey && [self acceptSuggestion]) {
    return;
  }
  /* A field editor ends the editing on Tab before -insertTab: is asked. */
  if (key == NSTabCharacter && ([event modifierFlags] & NSShiftKeyMask) == 0) {
    [self insertTab:nil];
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
  if ([self acceptSuggestion]) {
    return;
  }
  /* Tab asks for the answer at once, whatever the pause has not shown. */
  NSString *rest = _suggestionProvider != nil && [self caretAtEnd]
                       ? _suggestionProvider([self string], YES)
                       : nil;
  if ([rest length] > 0) {
    self.suggestion = rest;
    [self acceptSuggestion];
    return;
  }
  [super insertTab:sender];
}

- (void)cancelOperation:(id)sender
{
  if (_cancelHandler != nil) {
    _cancelHandler();
  }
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
