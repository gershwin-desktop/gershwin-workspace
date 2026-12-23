/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Rules of the desktop that are plain functions of numbers: a stored icon
 * position of (0, 0) or (-1, -1) means none (S-DESK-021) and the desktop's
 * points follow the scale factor, below 1.0 too (S-DESK-009). */

#import "GWLayoutHost.h"
#import "Testing.h"
#import <GWCore/GWSettings.h>
#import <GWPlatform/GWGeometry.h>

/* Defaults that live in memory only, so a test never touches the user's. */
@interface MemoryDefaults : NSUserDefaults {
  NSMutableDictionary *_store;
}
@end

@implementation MemoryDefaults
- (id)objectForKey:(NSString *)key
{
  return [_store objectForKey:key];
}
- (void)setObject:(id)value forKey:(NSString *)key
{
  if (_store == nil) {
    _store = [[NSMutableDictionary alloc] init];
  }
  [_store setObject:value forKey:key];
}
@end

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-DESK-021 a stored position of (0, 0) or (-1, -1) means none")
  /* The desktop cannot scroll; its icons are 48 points and the usable area
   * starts at the menu bar's lower edge. */
  NSRect usable = NSMakeRect(0, 22, 1280, 700);
  PASS(GWUsablePosition(NSMakePoint(0, 0), 48, usable, NO) == nil,
       "(0, 0) is no place: the icon is placed by the grid");
  PASS(GWUsablePosition(NSMakePoint(-1, -1), 48, usable, NO) == nil, "(-1, -1) is no place either");
  NSValue *kept = GWUsablePosition(NSMakePoint(300, 200), 48, usable, NO);
  PASS(kept != nil && NSEqualPoints([kept pointValue], NSMakePoint(300, 200)),
       "a stored position of an icon that lies whole inside is kept");
  END_SET("S-DESK-021 a stored position of (0, 0) or (-1, -1) means none")

  START_SET("S-DESK-009 desktop points follow the scale factor")
  /* The toolkit scales a window's content, not its frame: a rectangle of
   * points is the screen's device pixels divided by the factor. */
  NSRect points = NSMakeRect(0, 0, 100, 50);
  PASS(NSEqualRects(GWScaledRect(points, 2), NSMakeRect(0, 0, 200, 100)),
       "at 2.0 a point is two device pixels");
  PASS(NSEqualRects(GWScaledRect(points, 0.5), NSMakeRect(0, 0, 50, 25)),
       "a factor below 1.0 is honoured: a point is half a pixel");
  PASS(NSEqualRects(GWScaledRect(NSMakeRect(0, 0, 50, 25), 1 / 0.5), points),
       "and device pixels divided by the factor are points again");
  MemoryDefaults *defaults = [[[MemoryDefaults alloc] init] autorelease];
  GWSettings *settings = [[[GWSettings alloc] initWithDefaults:defaults] autorelease];
  PASS(settings.scaleFactor == 1.0, "no setting reads as 1.0");
  [defaults setObject:@"0.5" forKey:@"GSScaleFactor"];
  PASS(settings.scaleFactor == 0.5, "a stored factor below 1.0 is read as it is");
  [defaults setObject:@"2" forKey:@"GSScaleFactor"];
  PASS(settings.scaleFactor == 2.0, "a changed factor is read on the next use, not cached");
  END_SET("S-DESK-009 desktop points follow the scale factor")

  [pool release];
  return 0;
}
