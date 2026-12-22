/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWFolderModel.h"

NSString *const GWCutSetDidChangeNotification = @"GWCutSetDidChangeNotification";
NSString *const GWCutSetPathsKey = @"paths";

@implementation GWCutSet

@synthesize paths = _paths;

+ (instancetype)sharedCutSet
{
  static GWCutSet *shared;
  if (shared == nil) {
    shared = [[self alloc] init];
  }
  return shared;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _paths = [NSSet set];
  }
  return self;
}

- (void)setPaths:(NSSet *)paths
{
  /* Only items that joined or left the set change on screen. */
  NSMutableSet *affected = [_paths mutableCopy];
  [affected unionSet:paths];
  NSMutableSet *both = [_paths mutableCopy];
  [both intersectSet:paths];
  [affected minusSet:both];
  _paths = [paths copy] ?: [NSSet set];
  if ([affected count] > 0) {
    [[NSNotificationCenter defaultCenter] postNotificationName:GWCutSetDidChangeNotification
                                                        object:self
                                                      userInfo:@{ GWCutSetPathsKey : affected }];
  }
}

- (void)clear
{
  self.paths = nil;
}

- (NSArray *)takePathsForPasteInto:(NSString *)folder
{
  if ([_paths count] == 0) {
    return nil;
  }
  NSString *target = [folder stringByResolvingSymlinksInPath];
  BOOL elsewhere = NO;
  for (NSString *path in _paths) {
    if (![[[path stringByDeletingLastPathComponent] stringByResolvingSymlinksInPath]
            isEqual:target]) {
      elsewhere = YES;
      break;
    }
  }
  if (!elsewhere) {
    return @[];
  }
  NSArray *taken = [_paths allObjects];
  [self clear];
  return taken;
}

@end
