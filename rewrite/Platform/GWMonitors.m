/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWMonitors.h"
#import "GWWindowServer.h"

@implementation GWMonitors {
  GWWindowServer *_server;
  NSInteger _primary;
}

- (instancetype)initWithWindowServer:(GWWindowServer *)server scale:(CGFloat)scale
{
  self = [super init];
  if (self != nil) {
    _server = server;
    _scale = scale > 0 ? scale : 1;
    [self refresh];
  }
  return self;
}

- (void)refresh
{
  NSInteger primary = -1;

  _rootSize = [_server rootSize];
  _monitors = [[_server monitorRectsWithPrimaryIndex:&primary] copy];
  _primary = primary;
}

- (NSRect)primaryRootFrame
{
  NSUInteger count = [_monitors count];
  NSRect rects[count > 0 ? count : 1];
  NSUInteger i;
  NSInteger index;

  for (i = 0; i < count; i++) {
    rects[i] = [[_monitors objectAtIndex:i] rectValue];
  }
  index = GWPrimaryMonitorIndex(rects, count, _primary);
  if (index < 0) {
    return NSMakeRect(0, 0, _rootSize.width, _rootSize.height);
  }
  return rects[index];
}

- (NSRect)primaryScreenFrame
{
  return [self screenRectForRootRect:[self primaryRootFrame]];
}

- (NSRect)desktopScreenFrame
{
  return NSMakeRect(0, 0, _rootSize.width / _scale, _rootSize.height / _scale);
}

- (NSRect)rootRectForScreenRect:(NSRect)screenRect
{
  return GWRootRectFromScreenRect(screenRect, _rootSize.height, _scale);
}

- (NSRect)screenRectForRootRect:(NSRect)rootRect
{
  return GWScreenRectFromRootRect(rootRect, _rootSize.height, _scale);
}

- (NSRect)monitorForRootRect:(NSRect)rootRect
{
  NSRect best = [self primaryRootFrame];
  CGFloat bestArea = 0;

  for (NSValue *value in _monitors) {
    NSRect overlap = NSIntersectionRect([value rectValue], rootRect);
    CGFloat area = overlap.size.width * overlap.size.height;
    if (area > bestArea) {
      bestArea = area;
      best = [value rectValue];
    }
  }
  return best;
}

@end
