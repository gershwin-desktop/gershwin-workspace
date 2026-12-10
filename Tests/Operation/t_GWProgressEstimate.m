/* t_GWProgressEstimate.m - what the progress window says about how far an
 * operation got and how long it will still take.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import "GWProgressEstimate.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  Class c = [GWProgressEstimate class];
  GWProgressEstimate *e;

  PASS([c descriptionOfSecondsRemaining:-1.0] == nil, "no estimate, no text");
  PASS_EQUAL([c descriptionOfSecondsRemaining:1.0], @"About 5 seconds",
             "a few seconds read as five");
  PASS_EQUAL([c descriptionOfSecondsRemaining:12.0], @"About 15 seconds",
             "seconds go up in steps of five");
  PASS_EQUAL([c descriptionOfSecondsRemaining:70.0], @"About a minute",
             "a little over a minute is a minute");
  PASS_EQUAL([c descriptionOfSecondsRemaining:600.0], @"About 10 minutes", "minutes are rounded");
  PASS_EQUAL([c descriptionOfSecondsRemaining:4000.0], @"About an hour",
             "a little over an hour is an hour");
  PASS_EQUAL([c descriptionOfSecondsRemaining:9000.0], @"About 3 hours", "hours are rounded");

  e = [[GWProgressEstimate alloc] initWithTotal:100.0 startTime:0.0];
  [e setDone:10.0 atTime:1.0];
  PASS([e secondsRemaining] < 0.0, "no estimate in the first seconds");
  [e setDone:20.0 atTime:2.0];
  [e setDone:30.0 atTime:3.0];
  PASS([e secondsRemaining] > 6.9 && [e secondsRemaining] < 7.1,
       "ten units a second leave seven seconds for seventy units");
  [e setDone:5.0 atTime:4.0];
  PASS([e done] == 30.0, "the amount done never goes back");
  [e setDone:500.0 atTime:5.0];
  PASS([e done] == 100.0, "the amount done stops at the total");
  [e release];

  PASS_EQUAL([c descriptionOfBytes:671000000.0 ofTotal:4700000000.0 secondsRemaining:-1.0],
             @"671 MB of 4.7 GB", "bytes without a time while the time is unknown");
  PASS_EQUAL([c descriptionOfBytes:1200000000.0 ofTotal:4700000000.0 secondsRemaining:20.0],
             @"1.2 GB of 4.7 GB - About 20 seconds", "bytes and the time left");

  [arp release];
  return 0;
}
