/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWSidebarCell.h"
#import "FSNFunctions.h"
#import <GNUstepGUI/GSTheme.h>

@implementation GWSidebarCell

- (instancetype)initAsHeader:(BOOL)header
{
  self = [super init];
  if (self) {
    [self setLeaf:YES];
    [self setEditable:NO];
    if (header) {
      [self setFont:[NSFont boldSystemFontOfSize:11]];
    }
    else {
      [self setFont:[NSFont systemFontOfSize:11]];
    }
  }
  return self;
}

- (void)dealloc
{
  [_textColor release];
  [super dealloc];
}

- (id)copyWithZone:(NSZone *)zone
{
  GWSidebarCell *copy = [super copyWithZone:zone];

  /* The copy shares the color, so it must own a reference of its own. */
  copy->_textColor = [_textColor retain];
  return copy;
}

- (void)takeTextColorForHeader:(BOOL)header selected:(BOOL)selected inView:(NSView *)view
{
  if (header) {
    [self setTextColor:[NSColor controlShadowColor]];
  }
  else if (selected) {
    [self setTextColor:FSNSelectionPlateTextColor(FSNSelectionIsActive(view))];
  }
  else {
    [self setTextColor:[NSColor controlTextColor]];
  }
}

- (void)setTextColor:(NSColor *)color
{
  ASSIGN(_textColor, color);
}

/* The room between a place's icon and its name; NSBrowserCell leaves only
 * 4 points, which crowded the name against the icon. */
static const CGFloat GWSidebarIconTextGap = 7;

/* NSBrowserCell's own inset of the icon from the cell's edge. */
static const CGFloat GWSidebarIconInset = 2;

- (void)drawInteriorWithFrame:(NSRect)frame inView:(NSView *)view
{
  NSImage *image = [self image];
  NSRect imageRect;
  NSRect textFrame;

  if (image == nil) {
    [super drawInteriorWithFrame:frame inView:view];
    return;
  }
  imageRect.size = [image size];
  imageRect.origin.x = NSMinX(frame) + GWSidebarIconInset;
  imageRect.origin.y = MAX(NSMidY(frame) - NSHeight(imageRect) / 2, 0);
  imageRect = [view centerScanRect:imageRect];
  [image drawInRect:imageRect
            fromRect:NSZeroRect
           operation:NSCompositeSourceOver
            fraction:1.0
      respectFlipped:YES
               hints:nil];

  /* The name, drawn as NSBrowserCell draws one without an icon, which sets
   * it in by the same inset again. */
  textFrame = frame;
  textFrame.origin.x = NSMaxX(imageRect) + GWSidebarIconTextGap - GWSidebarIconInset;
  textFrame.size.width = NSMaxX(frame) - NSMinX(textFrame);
  [[GSTheme theme] drawBrowserInteriorWithFrame:textFrame
                                       withCell:self
                                         inView:view
                                      withImage:nil
                                 alternateImage:nil
                                  isHighlighted:[self isHighlighted]
                                          state:[self state]
                                         isLeaf:[self isLeaf]];
}

/* NSBrowserCell draws its title in the color this returns. */
- (NSColor *)textColor
{
  return _textColor ? _textColor : [super textColor];
}

@end
