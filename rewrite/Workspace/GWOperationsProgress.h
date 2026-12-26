/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The shared "Progress" window and its rows (S-OPS-201 to S-OPS-209).  A
 * row is a pure reader of an operation's status dictionary and current
 * path (S-OPS-905); it knows nothing of the engine beyond that. */

#import <AppKit/AppKit.h>
#import <GWCore/GWCore.h>

/* The row title of S-OPS-205 for an operation of kind on names, going to
 * destination, with the counters of status (nil while counting). */
NSString *GWProgressTitle(GWOperationKind kind, NSArray *names, NSString *destination,
                          GWOperationStage stage, NSDictionary *status);

/* An operation that is no file operation (writing or erasing a disk,
 * S-ISO-301, S-ISO-505) names its row itself, and may have no Stop. */
@protocol GWProgressRowSource
/* nil for the title of S-OPS-205. */
- (NSString *)progressTitle;
- (BOOL)canStop;
@end

/* The wording of a remaining time (S-OPS-207): "About 30 seconds". */
NSString *GWRemainingTimeText(NSTimeInterval seconds);

/* Rate and remaining time from samples of the work done (S-OPS-207): a
 * rate is taken over at least half a second and smoothed, the newest
 * sample weighing 0.3; nothing is promised in the first two seconds. */
@interface GWProgressEstimate : NSObject
- (void)noteDone:(double)done ofTotal:(double)total atTime:(NSTimeInterval)now;
/* Seconds left, or a negative number when no estimate can be given. */
- (NSTimeInterval)remainingAtTime:(NSTimeInterval)now;
@end

@interface GWOperationsProgress : NSObject

+ (instancetype)sharedProgress;

/* Every operation gets a row: the window is always shown (S-OPS-201,
 * S-PREF-108). */
- (void)addOperation:(GWOperation *)operation;
- (void)updateOperation:(GWOperation *)operation;
- (void)removeOperation:(GWOperation *)operation;

/* The window, or nil before the first row. */
@property (nonatomic, readonly, strong) NSPanel *window;

@end
