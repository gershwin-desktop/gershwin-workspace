/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-or-later
 */

#import "GWConflictPanel.h"
#import "AppearanceMetrics.h"

#include <math.h>

@implementation GWConflictPanel

static NSTextField *wrappingLabel(NSString *text, NSFont *font, CGFloat width, CGFloat *height)
{
  NSTextField *label =
      [[[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, width, 10)] autorelease];

  [label setStringValue:text];
  [label setFont:font];
  [label setEditable:NO];
  [label setSelectable:YES];
  [label setBezeled:NO];
  [label setBordered:NO];
  [label setDrawsBackground:NO];
  [[label cell] setWraps:YES];
  /* The cell measures a single line here, whatever its width. */
  *height = ceil([text boundingRectWithSize:NSMakeSize(width, 10000)
                                    options:NSStringDrawingUsesLineFragmentOrigin
                                 attributes:[NSDictionary dictionaryWithObject:font
                                                                        forKey:NSFontAttributeName]]
                     .size.height);
  return label;
}

- (void)dealloc
{
  [_panel release];
  [super dealloc];
}

- (void)choose:(id)sender
{
  _choice = [sender tag];
  [NSApp stopModal];
}

- (void)buildWithQuestion:(NSString *)question
              explanation:(NSString *)explanation
                  choices:(NSArray *)choices
                   titles:(NSArray *)titles
          applyToAllTitle:(NSString *)applyToAllTitle
               stopChoice:(NSInteger)stopChoice
{
  NSFont *buttonFont = METRICS_FONT_SYSTEM_REGULAR_13;
  NSMutableArray *buttons = [NSMutableArray array];
  CGFloat buttonsWidth = 0;
  CGFloat width;
  CGFloat textWidth;
  CGFloat questionHeight;
  CGFloat explanationHeight;
  CGFloat textBlock;
  CGFloat height;
  CGFloat x;
  CGFloat y;
  NSTextField *questionLabel;
  NSTextField *explanationLabel;
  NSImageView *icon;
  NSView *content;
  NSUInteger i;

  for (i = 0; i < [titles count]; i++) {
    NSButton *button = [[[NSButton alloc] initWithFrame:NSZeroRect] autorelease];
    CGFloat w;

    [button setTitle:[titles objectAtIndex:i]];
    [button setFont:buttonFont];
    [button setButtonType:NSMomentaryPushInButton];
    [button setBezelStyle:NSRoundedBezelStyle];
    [button setTag:(NSInteger)i];
    [button setTarget:self];
    [button setAction:@selector(choose:)];
    if (i == 0) {
      [button setKeyEquivalent:@"\r"];
    }
    else if ([[choices objectAtIndex:i] integerValue] == stopChoice) {
      [button setKeyEquivalent:@"\e"];
    }
    w = MAX(METRICS_BUTTON_MIN_WIDTH,
            ceil([[button title]
                     sizeWithAttributes:[NSDictionary dictionaryWithObject:buttonFont
                                                                    forKey:NSFontAttributeName]]
                     .width) +
                2 * METRICS_SPACE_12);
    [button setFrameSize:NSMakeSize(w, METRICS_BUTTON_HEIGHT)];
    [buttons addObject:button];
    buttonsWidth += w;
  }
  buttonsWidth += METRICS_BUTTON_HORIZ_INTERSPACE * ([buttons count] - 1);

  /* Five buttons in some languages outgrow the usual alert width. */
  width = MAX(METRICS_WIN_MIN_WIDTH, buttonsWidth + 2 * METRICS_CONTENT_SIDE_MARGIN);
  textWidth = width - METRICS_TEXT_LEFT - METRICS_CONTENT_SIDE_MARGIN;
  questionLabel = wrappingLabel(question, METRICS_FONT_SYSTEM_BOLD_13, textWidth, &questionHeight);
  explanationLabel =
      wrappingLabel(explanation, METRICS_FONT_SYSTEM_REGULAR_11, textWidth, &explanationHeight);
  textBlock = questionHeight + METRICS_TITLE_MESSAGE_GAP + explanationHeight + METRICS_SPACE_12 +
              METRICS_RADIO_BUTTON_SIZE;
  height = METRICS_ICON_TOP + MAX(METRICS_ICON_SIDE, textBlock) + METRICS_SPACE_20 +
           METRICS_BUTTON_HEIGHT + METRICS_CONTENT_BOTTOM_MARGIN;

  _panel = [[NSPanel alloc] initWithContentRect:NSMakeRect(0, 0, width, height)
                                      styleMask:NSTitledWindowMask
                                        backing:NSBackingStoreBuffered
                                          defer:NO];
  [_panel setTitle:@""];
  [_panel setReleasedWhenClosed:NO];
  content = [_panel contentView];

  icon = [[[NSImageView alloc]
      initWithFrame:NSMakeRect(METRICS_ICON_LEFT, height - METRICS_ICON_TOP - METRICS_ICON_SIDE,
                               METRICS_ICON_SIDE, METRICS_ICON_SIDE)] autorelease];
  [icon setImage:[NSApp applicationIconImage]];
  [icon setImageScaling:NSImageScaleProportionallyUpOrDown];
  [content addSubview:icon];

  y = height - METRICS_ICON_TOP - questionHeight;
  [questionLabel setFrame:NSMakeRect(METRICS_TEXT_LEFT, y, textWidth, questionHeight)];
  [content addSubview:questionLabel];
  y -= METRICS_TITLE_MESSAGE_GAP + explanationHeight;
  [explanationLabel setFrame:NSMakeRect(METRICS_TEXT_LEFT, y, textWidth, explanationHeight)];
  [content addSubview:explanationLabel];
  y -= METRICS_SPACE_12 + METRICS_RADIO_BUTTON_SIZE;
  _applyToAll = [[[NSButton alloc]
      initWithFrame:NSMakeRect(METRICS_TEXT_LEFT, y, textWidth, METRICS_RADIO_BUTTON_SIZE)]
      autorelease];
  [_applyToAll setButtonType:NSSwitchButton];
  [_applyToAll setTitle:applyToAllTitle];
  [_applyToAll setState:NSOffState];
  [content addSubview:_applyToAll];

  /* The default at the right edge, the others leftwards in their order:
   * Replace never sits next to the default. */
  x = width - METRICS_CONTENT_SIDE_MARGIN;
  for (i = 0; i < [buttons count]; i++) {
    NSButton *button = [buttons objectAtIndex:i];

    x -= NSWidth([button frame]);
    [button setFrameOrigin:NSMakePoint(x, METRICS_CONTENT_BOTTOM_MARGIN)];
    [content addSubview:button];
    x -= METRICS_BUTTON_HORIZ_INTERSPACE;
  }
  [_panel setDefaultButtonCell:[[buttons objectAtIndex:0] cell]];
  [_panel center];
}

+ (NSInteger)runWithQuestion:(NSString *)question
                 explanation:(NSString *)explanation
                     choices:(NSArray *)choices
                      titles:(NSArray *)titles
             applyToAllTitle:(NSString *)applyToAllTitle
                  stopChoice:(NSInteger)stopChoice
                     allFlag:(NSInteger)allFlag
{
  GWConflictPanel *panel = [[self new] autorelease];
  NSInteger answer;

  if ([choices count] == 0 || [choices count] != [titles count]) {
    [NSException raise:NSInvalidArgumentException format:@"Each conflict choice needs one title"];
  }
  [panel buildWithQuestion:question
               explanation:explanation
                   choices:choices
                    titles:titles
           applyToAllTitle:applyToAllTitle
                stopChoice:stopChoice];
  [NSApp runModalForWindow:panel->_panel];
  [panel->_panel orderOut:nil];
  answer = [[choices objectAtIndex:(NSUInteger)panel->_choice] integerValue];
  if ([panel->_applyToAll state] == NSOnState) {
    answer |= allFlag;
  }
  return answer;
}

@end
