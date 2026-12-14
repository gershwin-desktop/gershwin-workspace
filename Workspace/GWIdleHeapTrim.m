/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import "GWIdleHeapTrim.h"
#import <AppKit/AppKit.h>

@implementation GWIdleHeapTrim

- (instancetype)initWithDelay:(NSTimeInterval)delay target:(id)target action:(SEL)action
{
  self = [super init];
  if (self != nil) {
    _delay = delay;
    _target = target;
    _action = action;
    /* Any object: the notification is AppKit's, and a test has no NSApp. */
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(applicationDidUpdate:)
                                                 name:NSApplicationDidUpdateNotification
                                               object:nil];
  }
  return self;
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver:self];
  [super dealloc];
}

- (void)applicationDidUpdate:(NSNotification *)notification
{
  [self noteActivity];
}

- (void)noteActivity
{
  /* One pending trim at most: each update replaces it with a later one. */
  [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(trim) object:nil];
  [self performSelector:@selector(trim) withObject:nil afterDelay:_delay];
}

- (void)trim
{
  [_target performSelector:_action];
}

- (void)invalidate
{
  [[NSNotificationCenter defaultCenter] removeObserver:self];
  [NSObject cancelPreviousPerformRequestsWithTarget:self selector:@selector(trim) object:nil];
}

@end
