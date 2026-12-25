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

/* The overlay the animation put on the window of view: over the whole
 * window, beside the content view. */
static NSView *Overlay(NSView *view)
{
  for (NSView *each in [[[[view window] contentView] superview] subviews]) {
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

  START_SET("S-PLAT-311 size, fade and length")
  /* As measured on the old application at scale factors 1 and 1.5: the
   * picture grows to about 4.4 times the icon, fast at first and slowing
   * to a stop, while it fades from fully opaque, slowly at first and at
   * the end, in about 0.27 seconds. */
  PASS(fabs(GWOpenAnimationScale(0) - 1) < 0.01, "it starts at the icon's size");
  PASS(fabs(GWOpenAnimationScale(1) - 4.375) < 0.05, "it ends at about 4.4 times the icon (%g)",
       GWOpenAnimationScale(1));
  PASS(fabs(GWOpenAnimationScale(0.25) - 2.48) < 0.1, "a quarter in, it is about 2.5 times (%g)",
       GWOpenAnimationScale(0.25));
  PASS(fabs(GWOpenAnimationScale(0.5) - 3.53) < 0.1, "half way, it is about 3.5 times (%g)",
       GWOpenAnimationScale(0.5));
  PASS(fabs(GWOpenAnimationScale(0.75) - 4.16) < 0.1,
       "three quarters in, it is about 4.2 times (%g)", GWOpenAnimationScale(0.75));
  PASS(fabs(GWOpenAnimationAlpha(0) - 1) < 0.01, "it starts fully opaque (%g)",
       GWOpenAnimationAlpha(0));
  PASS(fabs(GWOpenAnimationAlpha(0.25) - 0.85) < 0.05, "a quarter in, it is still 0.85 (%g)",
       GWOpenAnimationAlpha(0.25));
  PASS(fabs(GWOpenAnimationAlpha(0.5) - 0.5) < 0.05, "half way, half faded (%g)",
       GWOpenAnimationAlpha(0.5));
  PASS(fabs(GWOpenAnimationAlpha(0.75) - 0.15) < 0.05, "three quarters in, nearly gone (%g)",
       GWOpenAnimationAlpha(0.75));
  PASS(GWOpenAnimationAlpha(1) < 0.01, "it ends invisible (%g)", GWOpenAnimationAlpha(1));
  PASS(fabs(GWOpenAnimationDuration - 0.27) < 0.02, "it plays for about 0.27 seconds (%g)",
       GWOpenAnimationDuration);
  END_SET("S-PLAT-311 size, fade and length")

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

  START_SET("S-PLAT-311 a busy start does not cut the animation short")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  /* The open itself keeps the main thread busy for a moment once the
   * animation is asked for: it then plays from its start all the same. */
  NSWindow *window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 400, 300)
                                                 styleMask:NSTitledWindowMask
                                                   backing:NSBackingStoreBuffered
                                                     defer:NO];
  NSImage *icon = [[[NSImage alloc] initWithSize:NSMakeSize(48, 48)] autorelease];
  GWAnimateOpening(icon, NSMakeRect(100, 100, 48, 48), [window contentView]);
  [NSThread sleepForTimeInterval:GWOpenAnimationDuration * 2];
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
  PASS(Overlay([window contentView]) != nil, "it still plays after the open kept the thread busy");
  /* Busy again half way, as a launch can keep it: the rest is not lost. */
  [NSThread sleepForTimeInterval:GWOpenAnimationDuration * 2];
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.03]];
  PASS(Overlay([window contentView]) != nil, "nor does a pause on the way end it");
  [[NSRunLoop currentRunLoop]
      runUntilDate:[NSDate dateWithTimeIntervalSinceNow:GWOpenAnimationDuration + 0.2]];
  PASS(Overlay([window contentView]) == nil, "and it ends once it has played");
  END_SET("S-PLAT-311 a busy start does not cut the animation short")

  [pool release];
  return 0;
}
