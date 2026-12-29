/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDockLiveness.h"
#import "GWDockWindowMatch.h"

const NSTimeInterval GWLaunchGraceInterval = 5;
const NSTimeInterval GWLivenessCacheInterval = 0.5;

/* Characters of a process name the kernel keeps. */
static const NSUInteger KernelNameLength = 15;

BOOL GWProcessNameMatches(NSString *processName, NSString *name)
{
  if ([processName length] == 0 || [name length] == 0) {
    return NO;
  }
  NSString *kept =
      [name length] > KernelNameLength ? [name substringToIndex:KernelNameLength] : name;
  return [processName isEqualToString:kept];
}

BOOL GWLaunchIsAlive(NSSet *processes, BOOL (^isRunning)(int pid), NSTimeInterval age,
                     NSString *name, NSDictionary *ownNames)
{
  for (NSNumber *pid in processes) {
    if (isRunning([pid intValue])) {
      return YES;
    }
  }
  if (age < GWLaunchGraceInterval) {
    return YES;
  }
  for (NSString *processName in [ownNames allValues]) {
    if (GWProcessNameMatches(processName, name)) {
      return YES;
    }
  }
  return NO;
}

NSString *GWDockApplicationName(NSString *name, NSString *path, NSString *processName)
{
  if ([name length] > 0) {
    return name;
  }
  if ([[path pathExtension] isEqualToString:@"app"]) {
    return [[path lastPathComponent] stringByDeletingPathExtension];
  }
  return [processName length] > 0 ? processName : nil;
}

int GWRediscoveredProcess(int recorded, BOOL (^isRunning)(int pid), NSArray *windows,
                          NSArray *classes)
{
  if (isRunning(recorded)) {
    return recorded;
  }
  int found = GWProcessOfWindowNamed(windows, classes);
  return found > 0 && isRunning(found) ? found : 0;
}

int GWLivingProcess(NSSet *pids, BOOL (^isRunning)(int pid))
{
  for (NSNumber *pid in [[pids allObjects] sortedArrayUsingSelector:@selector(compare:)]) {
    if ([pid intValue] > 0 && isRunning([pid intValue])) {
      return [pid intValue];
    }
  }
  return 0;
}

@implementation GWLivenessCache {
  id _value;
  NSTimeInterval _readAt;
  BOOL _filled;
}

- (id)valueAt:(NSTimeInterval)now load:(id (^)(void))load
{
  if (!_filled || now - _readAt >= GWLivenessCacheInterval) {
    _value = load();
    _readAt = now;
    _filled = YES;
  }
  return _value;
}

@end
