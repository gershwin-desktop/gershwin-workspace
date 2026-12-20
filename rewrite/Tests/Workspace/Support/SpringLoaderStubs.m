/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The operations layer as far as the spring-loader reaches it: the package
 * test.  Nothing else of the class is used by the code under test. */

#import "GWOperations.h"

#pragma clang diagnostic ignored "-Wincomplete-implementation"
@implementation GWOperations
+ (BOOL)isPackage:(NSString *)path
{
  return [[path pathExtension] isEqualToString:@"app"];
}
@end
