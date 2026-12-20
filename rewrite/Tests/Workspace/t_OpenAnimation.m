/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-PLAT-311: the open-item animation plays only when it can: never
 * without a window, for an empty rectangle, with no picture, or when the
 * user asked for reduced motion. */

#include "GWOpenAnimation.m"
#import "Testing.h"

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

  [pool release];
  return 0;
}
