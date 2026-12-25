/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDockHiddenWindows.h"

/* The windows of one Hide are minimized in one go and reach the window
 * manager's list within milliseconds; its minimize flight takes 0.4 s, and
 * a tile made while the window flies still catches it. */
const NSTimeInterval GWDockHideSettleInterval = 0.15;

@implementation GWDockHiddenWindows {
  NSMutableSet *_putAway;
  /* Windows the Dock's Hide put away that the window manager has not
   * listed yet. */
  NSMutableSet *_expected;
  /* Newly listed windows waiting to be decided: window -> when listed. */
  NSMutableDictionary *_waiting;
  /* The list as last seen, so that only a newly listed window is judged. */
  NSArray *_listed;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _putAway = [NSMutableSet set];
    _expected = [NSMutableSet set];
    _waiting = [NSMutableDictionary dictionary];
    _listed = @[];
    _processesPutAway = [NSSet set];
  }
  return self;
}

- (void)noteWindows:(NSArray *)windows
{
  [_putAway addObjectsFromArray:windows];
  [_expected addObjectsFromArray:windows];
}

- (void)addPutAwayWindows:(NSArray *)windows
{
  [_putAway addObjectsFromArray:windows];
}

- (NSSet *)windows
{
  return [_putAway copy];
}

- (NSTimeInterval)nextDecision
{
  NSTimeInterval next = 0;
  for (NSNumber *since in [_waiting allValues]) {
    NSTimeInterval due = [since doubleValue] + GWDockHideSettleInterval;
    if (next == 0 || due < next) {
      next = due;
    }
  }
  return next;
}

/* The waiting windows of a process are decided together, once the last of
 * them has waited its while: a Hide is two or more windows at once that
 * leave the process none on the screen. */
- (void)decideWaitingAt:(NSTimeInterval)now
              processOf:(int (^)(NSNumber *window))processOf
           showsWindows:(BOOL (^)(int pid))showsWindows
{
  NSMutableDictionary *byProcess = [NSMutableDictionary dictionary];
  NSMutableDictionary *latest = [NSMutableDictionary dictionary];
  for (NSNumber *window in [_waiting allKeys]) {
    NSNumber *pid = @(processOf(window));
    NSMutableArray *windows = [byProcess objectForKey:pid];
    if (windows == nil) {
      windows = [NSMutableArray array];
      [byProcess setObject:windows forKey:pid];
    }
    [windows addObject:window];
    NSNumber *since = [_waiting objectForKey:window];
    if ([since doubleValue] > [[latest objectForKey:pid] doubleValue]) {
      [latest setObject:since forKey:pid];
    }
  }
  NSMutableSet *putAway = [NSMutableSet set];
  for (NSNumber *pid in byProcess) {
    if (now < [[latest objectForKey:pid] doubleValue] + GWDockHideSettleInterval) {
      continue;
    }
    NSArray *windows = [byProcess objectForKey:pid];
    BOOL hide = [pid intValue] > 0 && [windows count] >= 2 && !showsWindows([pid intValue]);
    for (NSNumber *window in windows) {
      [_waiting removeObjectForKey:window];
      if ([_expected containsObject:window]) {
        /* The Dock's Hide: it knows. */
        [_expected removeObject:window];
        [putAway addObject:pid];
      }
      else if (hide) {
        [_putAway addObject:window];
        [putAway addObject:pid];
      }
      else {
        [_putAway removeObject:window];
      }
    }
  }
  _processesPutAway = [putAway copy];
}

- (NSArray *)miniaturesToShow:(NSArray *)show
                       listed:(NSArray *)listed
                          now:(NSTimeInterval)now
                    processOf:(int (^)(NSNumber *window))processOf
                 showsWindows:(BOOL (^)(int pid))showsWindows
{
  for (NSNumber *window in listed) {
    if (![_listed containsObject:window]) {
      [_waiting setObject:@(now) forKey:window];
    }
  }
  /* A window that left the list before it was decided was restored at
   * once: nothing came of it. */
  for (NSNumber *window in [_waiting allKeys]) {
    if (![listed containsObject:window]) {
      [_waiting removeObjectForKey:window];
    }
  }
  _listed = [listed copy];
  [self decideWaitingAt:now processOf:processOf showsWindows:showsWindows];
  NSMutableArray *kept = [NSMutableArray array];
  for (NSNumber *window in show) {
    if (![_putAway containsObject:window] && [_waiting objectForKey:window] == nil) {
      [kept addObject:window];
    }
  }
  return kept;
}

- (NSArray *)windowsAmong:(NSArray *)windows
{
  NSMutableArray *found = [NSMutableArray array];
  for (NSNumber *window in windows) {
    if ([_putAway containsObject:window]) {
      [found addObject:window];
    }
  }
  return found;
}

- (void)forgetWindows:(NSArray *)windows
{
  for (NSNumber *window in windows) {
    [_putAway removeObject:window];
    [_expected removeObject:window];
  }
}

- (void)keepOnlyWindowsIn:(NSArray *)existing
{
  NSSet *alive = [NSSet setWithArray:existing];
  for (NSNumber *window in [_putAway allObjects]) {
    if (![alive containsObject:window]) {
      [_putAway removeObject:window];
      [_expected removeObject:window];
    }
  }
}

@end
