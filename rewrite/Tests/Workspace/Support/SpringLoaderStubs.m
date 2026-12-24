/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The operations layer as far as the spring-loader reaches it: the package
 * test.  Nothing else of the class is used by the code under test.  The
 * drag's key watch is a switch the test sets: whether Space was typed. */

#import "GWDragEscape.h"
#import "GWOperations.h"

BOOL GWTestSpaceTapped;

BOOL GWDragTakeSpaceTap(void)
{
  BOOL tapped = GWTestSpaceTapped;
  GWTestSpaceTapped = NO;
  return tapped;
}

#pragma clang diagnostic ignored "-Wincomplete-implementation"
@implementation GWOperations
+ (BOOL)isPackage:(NSString *)path
{
  return [[path pathExtension] isEqualToString:@"app"];
}
@end
