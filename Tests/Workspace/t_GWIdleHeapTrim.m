/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GWIdleHeapTrim.m - Workspace hands freed heap memory back once the user
 * has stopped working with it for a while: not while windows keep being
 * updated, and once per quiet spell, not once per update. */

#import "GWIdleHeapTrim.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

@interface TrimCounter : NSObject {
@public
  int trims;
}
- (void)trim;
@end

@implementation TrimCounter
- (void)trim
{
  trims++;
}
@end

static void RunFor(NSTimeInterval seconds)
{
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:seconds]];
}

static void Update(void)
{
  [[NSNotificationCenter defaultCenter] postNotificationName:NSApplicationDidUpdateNotification
                                                      object:nil];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  TrimCounter *counter = [TrimCounter new];
  GWIdleHeapTrim *idleTrim = [[GWIdleHeapTrim alloc] initWithDelay:0.3
                                                            target:counter
                                                            action:@selector(trim)];

  RunFor(0.5);
  PASS(counter->trims == 0, "nothing is trimmed before anything happened");

  Update();
  RunFor(0.15);
  Update();
  RunFor(0.15);
  Update();
  RunFor(0.15);
  PASS(counter->trims == 0, "nothing is trimmed while windows keep being updated");

  RunFor(0.4);
  PASS(counter->trims == 1, "a quiet spell after the updates trims once");

  RunFor(0.5);
  PASS(counter->trims == 1, "and only once until something happens again");

  Update();
  RunFor(0.5);
  PASS(counter->trims == 2, "the next quiet spell trims again");

  Update();
  [idleTrim invalidate];
  RunFor(0.5);
  PASS(counter->trims == 2, "an invalidated trimmer trims nothing it had scheduled");

  Update();
  RunFor(0.5);
  PASS(counter->trims == 2, "and no longer follows the updates");

  [idleTrim release];

  [counter release];
  [arp release];
  return 0;
}
