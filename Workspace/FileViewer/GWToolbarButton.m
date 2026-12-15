/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWToolbarButton.h"
#import "AppearanceMetrics.h"

CGFloat GWToolbarControlHeight(void)
{
  return METRICS_TEXT_INPUT_FIELD_HEIGHT;
}

@implementation GWToolbarSegments

+ (instancetype)segmentsWithImagesNamed:(NSArray *)imageNames segmentWidth:(CGFloat)width
{
  NSUInteger count = [imageNames count];
  NSUInteger i;
  GWToolbarSegments *segments = [[self alloc]
      initWithFrame:NSMakeRect(0, 0, width * count, GWToolbarControlHeight())];

  [segments setSegmentCount:count];
  for (i = 0; i < count; i++) {
    [segments setImage:[NSImage imageNamed:[imageNames objectAtIndex:i]] forSegment:i];
    [segments setWidth:width forSegment:i];
  }
  return [segments autorelease];
}

/* The toolbar decides the size. */
- (void)sizeToFit
{
}

@end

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
