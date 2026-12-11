/* GWProgressEstimate.h
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* How far a long-running operation got and how long it will still take,
 * from the amounts it reports as it goes (bytes for a copy, items for a
 * deletion). The progress window shows what this says, so the rate is
 * smoothed: an estimate that jumps with every buffer reads as noise. */
@interface GWProgressEstimate : NSObject {
  double _total;
  double _done;
  NSTimeInterval _start;
  NSTimeInterval _sampleTime;
  double _sampleDone;
  double _rate;
}

- (id)initWithTotal:(double)total startTime:(NSTimeInterval)start;

- (double)total;

- (double)done;

/* Amounts never go back: a retry after an error must not make the bar
 * jump backwards. */
- (void)setDone:(double)done atTime:(NSTimeInterval)now;

/* Negative while there is not enough to go on yet. */
- (NSTimeInterval)secondsRemaining;

/* "About 5 seconds", "About a minute", "About 3 hours". */
+ (NSString *)descriptionOfSecondsRemaining:(NSTimeInterval)seconds;

/* "1.2 GB of 4.5 GB - About 30 seconds", the time left out while it is
 * unknown (negative). */
+ (NSString *)descriptionOfBytes:(double)done
                         ofTotal:(double)total
                secondsRemaining:(NSTimeInterval)seconds;

@end
