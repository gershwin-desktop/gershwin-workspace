/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The view a stack takes, how many items it shows and in which order
 * (S-DOCK-045, S-DOCK-046, Q-B-0187). */

#import "GWDockStack.h"
#import <GWCore/GWCore.h>
#include <unistd.h>
#import "Testing.h"

/* Only the stack's rules are under test; the operations class is stood in
 * for with the one call the stack's menu makes. */
@interface GWOperations : NSObject
+ (BOOL)isPackage:(NSString *)path;
@end
@implementation GWOperations
+ (BOOL)isPackage:(NSString *)path
{
  return NO;
}
@end

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-DOCK-045 stack view codes and the resolved view")
  PASS(GWDockStackAutomatic == 0 && GWDockStackFan == 1 && GWDockStackGrid == 2 &&
           GWDockStackList == 3,
       "the stored codes never change");
  PASS(GWDockStackResolvedView(GWDockStackAutomatic, 12, GWScreenEdgeBottom) == GWDockStackFan,
       "automatic is a fan for up to 12 items on a Dock at the bottom");
  PASS(GWDockStackResolvedView(GWDockStackAutomatic, 13, GWScreenEdgeBottom) == GWDockStackGrid,
       "and a grid for more");
  PASS(GWDockStackResolvedView(GWDockStackAutomatic, 3, GWScreenEdgeRight) == GWDockStackGrid &&
           GWDockStackResolvedView(GWDockStackAutomatic, 3, GWScreenEdgeLeft) == GWDockStackGrid,
       "automatic is a grid beside a Dock on a side");
  PASS(GWDockStackResolvedView(GWDockStackFan, 3, GWScreenEdgeRight) == GWDockStackGrid,
       "a fan needs a Dock at the bottom");
  PASS(GWDockStackResolvedView(GWDockStackFan, 40, GWScreenEdgeBottom) == GWDockStackFan,
       "a chosen fan stays a fan at the bottom");
  PASS(GWDockStackResolvedView(GWDockStackList, 3, GWScreenEdgeRight) == GWDockStackList &&
           GWDockStackResolvedView(GWDockStackGrid, 3, GWScreenEdgeBottom) == GWDockStackGrid,
       "list and grid are kept as chosen");
  PASS(GWDockStackLimit(GWDockStackFan) == 15, "a fan shows at most 15 items");
  PASS(GWDockStackLimit(GWDockStackList) == 60, "a list is a menu of at most 60 items");
  PASS(GWDockStackLimit(GWDockStackGrid) == NSUIntegerMax, "a grid shows all");
  END_SET("S-DOCK-045 stack view codes and the resolved view")

  START_SET("S-DOCK-046 stack items are ordered like a folder window")
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gwstack%d", getpid()]];
  NSFileManager *fm = [NSFileManager defaultManager];
  [fm createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:NULL];
  for (NSString *name in @[ @"file10", @"file2", @"File3", @"alpha" ]) {
    [@"x" writeToFile:[root stringByAppendingPathComponent:name]
           atomically:NO
             encoding:NSUTF8StringEncoding
                error:NULL];
  }
  NSMutableArray *names = [NSMutableArray array];
  for (GWItem *item in GWDockStackItems(root, GWDockStackByName)) {
    [names addObject:item.name];
  }
  NSArray *expected = @[ @"alpha", @"file2", @"File3", @"file10" ];
  PASS([names isEqual:expected], "numbers by value, case ignored");
  [fm removeItemAtPath:root error:NULL];
  END_SET("S-DOCK-046 stack items are ordered like a folder window")

  [pool release];
  return 0;
}
