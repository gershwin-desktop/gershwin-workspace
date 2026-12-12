/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWSidebarCell.h"
#import "FSNFunctions.h"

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

/* NSBrowserCell draws its title in the color this returns. */
- (NSColor *)textColor
{
  return _textColor ? _textColor : [super textColor];
}

@end
