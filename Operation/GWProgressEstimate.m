/* GWProgressEstimate.m
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* FSNFunctions.h uses AppKit types without importing AppKit itself. */
#import <AppKit/AppKit.h>

#import "FSNFunctions.h"
#import "GWProgressEstimate.h"

/* A rate measured over less than this is mostly the page cache filling. */
static const NSTimeInterval GWEstimateSampleInterval = 0.5;
/* Before this much time has passed no estimate is worth showing. */
static const NSTimeInterval GWEstimateWarmUp = 2.0;
/* Weight of the newest sample in the smoothed rate. */
static const double GWEstimateSmoothing = 0.3;

@implementation GWProgressEstimate

- (id)initWithTotal:(double)total startTime:(NSTimeInterval)start
{
  self = [super init];
  if (self) {
    _total = (total > 0.0) ? total : 0.0;
    _start = start;
    _sampleTime = start;
  }
  return self;
}

- (double)total
{
  return _total;
}

- (double)done
{
  return _done;
}

- (void)setDone:(double)done atTime:(NSTimeInterval)now
{
  NSTimeInterval span;
  double rate;

  if (done <= _done) {
    return;
  }
  _done = (done < _total) ? done : _total;
  span = now - _sampleTime;
  if (span < GWEstimateSampleInterval) {
    return;
  }
  rate = (_done - _sampleDone) / span;
  _rate = (_rate > 0.0) ? (_rate + GWEstimateSmoothing * (rate - _rate)) : rate;
  _sampleTime = now;
  _sampleDone = _done;
}

- (NSTimeInterval)secondsRemaining
{
  if (_rate <= 0.0 || (_sampleTime - _start) < GWEstimateWarmUp) {
    return -1.0;
  }
  return (_total - _done) / _rate;
}

/* Where the wording of the remaining time switches to the next coarser
 * unit: each bound sits halfway to the next round value, so a figure is
 * rounded before it is named. */
static const NSTimeInterval GWSecondsStep = 5.0;
static const NSTimeInterval GWSecondsLimit = 55.0;
static const NSTimeInterval GWOneMinuteLimit = 90.0;
static const NSTimeInterval GWMinutesLimit = 3570.0;
static const NSTimeInterval GWOneHourLimit = 5400.0;
static const NSTimeInterval GWSecondsPerMinute = 60.0;
static const NSTimeInterval GWSecondsPerHour = 3600.0;

+ (NSString *)descriptionOfSecondsRemaining:(NSTimeInterval)seconds
{
  unsigned long n;

  if (seconds < 0.0) {
    return nil;
  }
  if (seconds < GWSecondsLimit) {
    /* Seconds in steps of five: a count that changes every second
     * promises a precision the estimate does not have. */
    n = (unsigned long)(GWSecondsStep * ceil(seconds / GWSecondsStep));
    if (n < (unsigned long)GWSecondsStep) {
      n = (unsigned long)GWSecondsStep;
    }
    return [NSString stringWithFormat:NSLocalizedString(@"About %lu seconds", @""), n];
  }
  if (seconds < GWOneMinuteLimit) {
    return NSLocalizedString(@"About a minute", @"");
  }
  if (seconds < GWMinutesLimit) {
    n = (unsigned long)floor((seconds / GWSecondsPerMinute) + 0.5);
    return [NSString stringWithFormat:NSLocalizedString(@"About %lu minutes", @""), n];
  }
  if (seconds < GWOneHourLimit) {
    return NSLocalizedString(@"About an hour", @"");
  }
  n = (unsigned long)floor((seconds / GWSecondsPerHour) + 0.5);
  return [NSString stringWithFormat:NSLocalizedString(@"About %lu hours", @""), n];
}

+ (NSString *)descriptionOfBytes:(double)done
                         ofTotal:(double)total
                secondsRemaining:(NSTimeInterval)seconds
{
  NSString *amount =
      [NSString stringWithFormat:NSLocalizedString(@"%@ of %@", @""),
                                 FSNFinderSizeDescription((unsigned long long)done, nil),
                                 FSNFinderSizeDescription((unsigned long long)total, nil)];
  NSString *time = [self descriptionOfSecondsRemaining:seconds];

  if (time == nil) {
    return amount;
  }
  return [NSString stringWithFormat:@"%@ - %@", amount, time];
}

@end
