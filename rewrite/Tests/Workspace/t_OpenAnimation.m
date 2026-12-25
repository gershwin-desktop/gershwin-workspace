/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-PLAT-311: the open-item animation plays only when it can: never
 * without a window, for an empty rectangle, with no picture, or when the
 * user asked for reduced motion; and it starts exactly on the icon, in a
 * flipped content view (the Desktop's) as in a scrolled folder window. */

#import "../Platform/ApplicationTestSupport.h"
#include "GWOpenAnimation.m"
#import "Testing.h"

@interface FlippedView : NSView
@end

@implementation FlippedView
- (BOOL)isFlipped
{
  return YES;
}
@end

/* The overlay the animation put on the window of view. */
static NSView *Overlay(NSView *view)
{
  for (NSView *each in [[[view window] contentView] subviews]) {
    if ([each isKindOfClass:[GWOpenAnimationView class]]) {
      return each;
    }
  }
  return nil;
}

/* Where the animation starts, in the window's coordinates, against where
 * the icon is; and the overlay is taken off again. */
static BOOL StartsOnIcon(NSRect rect, NSView *view, NSString **seen)
{
  NSImage *icon = [[[NSImage alloc] initWithSize:NSMakeSize(64, 64)] autorelease];
  GWAnimateOpening(icon, rect, view);
  NSView *overlay = Overlay(view);
  if (overlay == nil) {
    *seen = @"no overlay";
    return NO;
  }
  NSRect start = [overlay convertRect:[[overlay valueForKey:@"_start"] rectValue] toView:nil];
  NSRect want = [view convertRect:rect toView:nil];
  [overlay removeFromSuperview];
  *seen = [NSString stringWithFormat:@"starts at %@, the icon is at %@", NSStringFromRect(start),
                                     NSStringFromRect(want)];
  return fabs(NSMinX(start) - NSMinX(want)) < 0.5 && fabs(NSMinY(start) - NSMinY(want)) < 0.5 &&
         fabs(NSWidth(start) - NSWidth(want)) < 0.5 && fabs(NSHeight(start) - NSHeight(want)) < 0.5;
}

/* The settings the user's own defaults cannot override: the argument
 * domain is in memory and is read first. */
static void SetArguments(NSDictionary *values)
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];

  [defaults removeVolatileDomainForName:NSArgumentDomain];
  [defaults setVolatileDomain:values forName:NSArgumentDomain];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-PLAT-311 reduced motion")
  SetArguments(@{});
  PASS(!GWReducedMotion(), "motion is allowed by default");
  SetArguments(@{ @"GSReduceMotion" : @"YES" });
  PASS(GWReducedMotion(), "the reduce motion setting stops it");
  SetArguments(@{ @"GSWindowAnimationEnabled" : @"NO" });
  PASS(GWReducedMotion(), "so does turning window animations off");
  SetArguments(@{ @"GSWindowAnimationEnabled" : @"YES" });
  PASS(!GWReducedMotion(), "window animations turned on allow it");
  SetArguments(@{});
  END_SET("S-PLAT-311 reduced motion")

  START_SET("S-PLAT-311 nothing plays without a window")
  {
    NSView *view = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100)] autorelease];
    NSImage *icon = [[[NSImage alloc] initWithSize:NSMakeSize(32, 32)] autorelease];

    GWAnimateOpening(icon, NSMakeRect(10, 10, 32, 32), view);
    PASS([[view subviews] count] == 0, "a view outside any window gets no overlay");
    GWAnimateOpening(icon, NSMakeRect(10, 10, 32, 32), nil);
    PASS(YES, "no view at all is quietly ignored");
  }
  END_SET("S-PLAT-311 nothing plays without a window")

  START_SET("S-PLAT-311 the animation starts on the icon")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  NSString *seen = nil;
  /* The Desktop: its icon view is the window's flipped content view. */
  NSWindow *desk = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 400, 300)
                                               styleMask:NSBorderlessWindowMask
                                                 backing:NSBackingStoreBuffered
                                                   defer:NO];
  FlippedView *icons = [[[FlippedView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300)] autorelease];
  [desk setContentView:icons];
  PASS(StartsOnIcon(NSMakeRect(330, 20, 48, 48), icons, &seen),
       "on a flipped content view, near its top (%s)", [seen UTF8String]);
  /* A folder window: a flipped icon view scrolled down in a scroll view
   * that does not fill the plain content view. */
  NSWindow *folder = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 400, 300)
                                                 styleMask:NSTitledWindowMask
                                                   backing:NSBackingStoreBuffered
                                                     defer:NO];
  NSScrollView *scroll =
      [[[NSScrollView alloc] initWithFrame:NSMakeRect(30, 20, 300, 200)] autorelease];
  [scroll setHasVerticalScroller:YES];
  FlippedView *document =
      [[[FlippedView alloc] initWithFrame:NSMakeRect(0, 0, 280, 1000)] autorelease];
  [scroll setDocumentView:document];
  [[folder contentView] addSubview:scroll];
  [[scroll contentView] scrollToPoint:NSMakePoint(0, 500)];
  [scroll reflectScrolledClipView:[scroll contentView]];
  PASS(StartsOnIcon(NSMakeRect(40, 560, 48, 48), document, &seen),
       "in a scrolled, flipped icon view (%s)", [seen UTF8String]);
  /* A list row's small icon in an unflipped view. */
  NSView *plain = [[[NSView alloc] initWithFrame:NSMakeRect(10, 230, 200, 40)] autorelease];
  [[folder contentView] addSubview:plain];
  PASS(StartsOnIcon(NSMakeRect(4, 12, 16, 16), plain, &seen),
       "on a small icon in an unflipped view (%s)", [seen UTF8String]);
  END_SET("S-PLAT-311 the animation starts on the icon")

  [pool release];
  return 0;
}
