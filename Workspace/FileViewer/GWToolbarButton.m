/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWToolbarButton.h"

CGFloat GWToolbarControlHeight(void)
{
  static CGFloat height = 0;

  if (height == 0) {
    NSSegmentedControl *control =
        [[NSSegmentedControl alloc] initWithFrame:NSMakeRect(0, 0, 56, 10)];

    [control setSegmentCount:2];
    [control setImage:[NSImage imageNamed:@"GWToolbarBack"] forSegment:0];
    [control setImage:[NSImage imageNamed:@"GWToolbarForward"] forSegment:1];
    [control sizeToFit];
    height = NSHeight([control frame]);
    [control release];
  }
  return height;
}

@implementation GWToolbarButton

+ (instancetype)buttonWithImageNamed:(NSString *)imageName width:(CGFloat)width
{
  GWToolbarButton *button =
      [[self alloc] initWithFrame:NSMakeRect(0, 0, width, GWToolbarControlHeight())];

  [button setButtonType:NSMomentaryPushInButton];
  [button setBezelStyle:NSTexturedRoundedBezelStyle];
  [button setImagePosition:NSImageOnly];
  [button setImage:[NSImage imageNamed:imageName]];
  [button setRefusesFirstResponder:YES];
  return [button autorelease];
}

/* The toolbar decides the size. */
- (void)sizeToFit
{
}

@end

/* A GNUstep pull-down lists its title item as an empty first entry, which
 * a toolbar menu of commands has no use for, so the menu is popped up
 * directly. */
@implementation GWToolbarMenuButton

+ (instancetype)buttonWithImageNamed:(NSString *)imageName width:(CGFloat)width
{
  GWToolbarMenuButton *button = [super buttonWithImageNamed:imageName width:width];

  [button setMenu:[[[NSMenu alloc] initWithTitle:@""] autorelease]];
  return button;
}

- (void)mouseDown:(NSEvent *)event
{
  NSRect bounds = [self bounds];
  NSPoint corner;
  NSEvent *at;

  if ([self isEnabled] == NO || [self menu] == nil)
    return;

  corner = NSMakePoint(NSMinX(bounds), [self isFlipped] ? NSMaxY(bounds) : NSMinY(bounds));
  corner = [self convertPoint:corner toView:nil];
  at = [NSEvent mouseEventWithType:NSLeftMouseDown
                          location:corner
                     modifierFlags:0
                         timestamp:[event timestamp]
                      windowNumber:[[self window] windowNumber]
                           context:nil
                       eventNumber:[event eventNumber]
                        clickCount:1
                          pressure:1.0];

  [self highlight:YES];
  [NSMenu popUpContextMenu:[self menu] withEvent:at forView:self];
  [self highlight:NO];
}

@end
