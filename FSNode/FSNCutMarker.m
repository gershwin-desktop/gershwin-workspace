/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import "FSNCutMarker.h"

NSString *FSNCutMarkerDidChangeNotification = @"FSNCutMarkerDidChangeNotification";

/* Only the main thread draws and handles menu commands, so no lock. */
static NSSet *cutPaths = nil;

@implementation FSNCutMarker

+ (void)markPathsCut:(NSArray *)paths
{
  [cutPaths release];
  cutPaths = [[NSSet alloc] initWithArray: paths];
  [[NSNotificationCenter defaultCenter]
    postNotificationName: FSNCutMarkerDidChangeNotification object: nil];
}

+ (void)clear
{
  if (cutPaths == nil)
    {
      return;
    }
  [cutPaths release];
  cutPaths = nil;
  [[NSNotificationCenter defaultCenter]
    postNotificationName: FSNCutMarkerDidChangeNotification object: nil];
}

+ (BOOL)isPathCut:(NSString *)path
{
  return path != nil && cutPaths != nil && [cutPaths containsObject: path];
}

+ (BOOL)hasCutPaths
{
  return cutPaths != nil;
}

@end
