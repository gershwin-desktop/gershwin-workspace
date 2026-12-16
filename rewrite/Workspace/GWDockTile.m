/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDockTile.h"
#import <GWPlatform/GWPlatform.h>

GWLaunchState GWNextLaunchState(GWLaunchState state, GWLaunchEvent event)
{
  switch (event) {
    case GWLaunchEventRequest:
      /* A running application is only activated; a launch already under
       * way is not started twice. */
      return state == GWLaunchStateIdle ? GWLaunchStateLaunching : state;
    case GWLaunchEventDidLaunch:
      return GWLaunchStateRunning;
    case GWLaunchEventEnded:
      return GWLaunchStateIdle;
  }
  return state;
}

void GWDockMagnifiedLengths(const CGFloat *restCentres, NSUInteger count, CGFloat restLength,
                            CGFloat largeLength, CGFloat spread, CGFloat pointer, CGFloat progress,
                            CGFloat *lengths)
{
  CGFloat growth = MAX(0, largeLength - restLength) * MIN(MAX(progress, 0), 1);
  for (NSUInteger i = 0; i < count; i++) {
    CGFloat distance = fabs(pointer - restCentres[i]) / restLength;
    CGFloat weight = 0;
    if (distance < spread) {
      /* A raised cosine: full size under the pointer, smoothly down to the
       * rest size at the edge of the region. */
      weight = (1 + cos(M_PI * distance / spread)) / 2;
    }
    lengths[i] = restLength + round(growth * weight);
  }
}

CGFloat GWDockGrowthBefore(const CGFloat *restStarts, const CGFloat *lengths, NSUInteger count,
                           CGFloat restLength, CGFloat pointer)
{
  CGFloat before = 0;
  for (NSUInteger i = 0; i < count; i++) {
    CGFloat share = (pointer - restStarts[i]) / restLength;
    before += (lengths[i] - restLength) * MIN(MAX(share, 0), 1);
  }
  return round(before);
}

@implementation GWDockTile

- (instancetype)initWithKind:(GWDockTileKind)kind name:(NSString *)name path:(NSString *)path
{
  self = [super init];
  if (self != nil) {
    _kind = kind;
    _name = [name copy];
    _path = [path copy];
    _indicators = [[GWDockIndicators alloc] init];
  }
  return self;
}

- (BOOL)running
{
  return _launchState == GWLaunchStateRunning;
}

- (BOOL)handleLaunchEvent:(GWLaunchEvent)event
{
  GWLaunchState next = GWNextLaunchState(_launchState, event);
  if (event == GWLaunchEventRequest && next == GWLaunchStateLaunching &&
      _launchState != GWLaunchStateLaunching) {
    _launchStarted = [NSDate date];
  }
  if (next == GWLaunchStateIdle) {
    [(GWProcessWatch *)_processWatch cancel];
    _processWatch = nil;
    _pid = 0;
    _launchStarted = nil;
  }
  if (next == _launchState) {
    return NO;
  }
  _launchState = next;
  return YES;
}

- (BOOL)matchesApplicationName:(NSString *)name path:(NSString *)path
{
  if (_kind != GWDockTileApplication) {
    return NO;
  }
  if (path != nil && _path != nil &&
      [[path stringByResolvingSymlinksInPath]
          isEqualToString:[_path stringByResolvingSymlinksInPath]]) {
    return YES;
  }
  NSString *mine = GWNormalizedApplicationName(_name);
  if (name != nil && [GWNormalizedApplicationName(name) isEqualToString:mine]) {
    return YES;
  }
  /* Another copy of the same application, by its bundle's name. */
  NSString *bundle = [[path lastPathComponent] stringByDeletingPathExtension];
  return bundle != nil && [GWNormalizedApplicationName(bundle) isEqualToString:mine];
}

@end
