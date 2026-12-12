/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWViewerStatusBar.h"
#import "../AppearanceMetrics.h"
#import <GNUstepGUI/GSTheme.h>
#import <GNUstepGUI/GSToolbarView.h>

@implementation GWViewerStatusBar

/* The resize corner's grow box plus the hairline on top, so the box sits
 * just below the line instead of covering its end. */
+ (CGFloat)preferredHeight
{
  return METRICS_GROW_BOX_SIZE + 1;
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver:self];
  [_text release];
  [super dealloc];
}

/* The theme may draw a toolbar differently in the key or main window, so
 * the bar follows its window's key and main state as the window's toolbar
 * does. */
- (void)viewWillMoveToWindow:(NSWindow *)newWindow
{
  NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
  NSString *names[] = { NSWindowDidBecomeKeyNotification, NSWindowDidResignKeyNotification,
                        NSWindowDidBecomeMainNotification, NSWindowDidResignMainNotification };
  NSUInteger i;

  [super viewWillMoveToWindow:newWindow];
  for (i = 0; i < sizeof(names) / sizeof(names[0]); i++) {
    [nc removeObserver:self name:names[i] object:nil];
    if (newWindow != nil) {
      [nc addObserver:self
             selector:@selector(windowKeyStateChanged:)
                 name:names[i]
               object:newWindow];
    }
  }
}

- (void)windowKeyStateChanged:(NSNotification *)notification
{
  [self setNeedsDisplay:YES];
}

- (void)setText:(NSString *)text
{
  if ([text isEqual:_text]) {
    return;
  }
  ASSIGN(_text, text);
  [self setNeedsDisplay:YES];
}

- (NSString *)text
{
  return _text;
}

- (void)drawRect:(NSRect)rect
{
  NSRect bounds = [self bounds];
  NSMutableParagraphStyle *style = [[[NSMutableParagraphStyle alloc] init] autorelease];
  NSDictionary *attrs;
  NSSize size;
  NSRect line;

  /* The theme's toolbar surface, so the window's bottom edge matches its
   * top; the hairline sets it off from the content above, as the
   * toolbar's sets it off from the content below. */
  [[GSTheme theme] drawToolbarRect:rect frame:bounds borderMask:GSToolbarViewTopBorder];

  [style setAlignment:NSCenterTextAlignment];
  [style setLineBreakMode:NSLineBreakByTruncatingTail];
  attrs = [NSDictionary
      dictionaryWithObjectsAndKeys:METRICS_FONT_SYSTEM_REGULAR_11, NSFontAttributeName,
                                   [NSColor controlTextColor], NSForegroundColorAttributeName,
                                   style, NSParagraphStyleAttributeName, nil];
  size = [_text sizeWithAttributes:attrs];
  /* Centered both ways; the corner's resize handle keeps its room on the
   * right, so the line stays clear of it as it does of the left edge. */
  line = NSMakeRect(NSMinX(bounds) + 16, floor(NSMidY(bounds) - size.height / 2),
                    NSWidth(bounds) - 32, size.height);
  [_text drawInRect:line withAttributes:attrs];
}

@end
