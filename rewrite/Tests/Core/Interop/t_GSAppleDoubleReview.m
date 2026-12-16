/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GSAppleDoubleReview - regressions found when the "._" code was reviewed
 * for reuse in GWCore (T-041). */

#import "GSAppleDouble.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];

  START_SET("an attribute name too long for its record is not stored")
  {
    /* The record keeps the name length in one byte, NUL included. */
    NSString *longName = [@"" stringByPaddingToLength:300 withString:@"a" startingAtIndex:0];
    NSString *limit = [@"" stringByPaddingToLength:254 withString:@"b" startingAtIndex:0];
    NSData *v = [@"v" dataUsingEncoding:NSUTF8StringEncoding];
    GSAppleDouble *ad = [[GSAppleDouble new] autorelease];
    GSAppleDouble *back;

    [ad setXattr:v forKey:longName];
    [ad setXattr:v forKey:limit];
    [ad setXattr:v forKey:@"user.short"];
    back = [[[GSAppleDouble alloc] initWithData:[ad appleDoubleData]] autorelease];
    PASS([[back extendedAttributes] count] == 2, "two attributes read back");
    PASS_EQUAL([[back extendedAttributes] objectForKey:@"user.short"], v,
               "the attribute after it is intact");
    PASS_EQUAL([[back extendedAttributes] objectForKey:limit], v, "a name of 254 bytes still fits");
    back = [[[GSAppleDouble alloc] initWithData:[ad appleDoubleDataInVolumeLayout]] autorelease];
    PASS_EQUAL([[back extendedAttributes] objectForKey:@"user.short"], v, "the volume layout too");
  }
  END_SET("an attribute name too long for its record is not stored")

  [arp release];
  return 0;
}
