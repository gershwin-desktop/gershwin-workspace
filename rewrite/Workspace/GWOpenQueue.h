/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The files that wait for an application which is still starting
 * (S-SHELL-150 to S-SHELL-155).  Opening several documents at once hands
 * them over one at a time: the first starts the application, the others
 * come while its process lives but cannot be asked yet.  They wait here, in
 * one queue per application, and go over in the order they came once it
 * answers; they are given up, with a log line, when the process ends or
 * never answers.
 *
 * The queue only keeps the order and makes the decisions; the launcher
 * asks the system and runs the rounds on a main-run-loop timer.  Main
 * thread only. */

#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, GWOpenKind) {
  GWOpenKindFile = 0,
  /* A file the application may delete when done (-GSTempPath). */
  GWOpenKindTempFile,
  /* An address (-GSOpenURL); the target is the address. */
  GWOpenKindURL
};

typedef NS_ENUM(NSInteger, GWOpenTargetState) {
  /* Listed as running: it can be asked. */
  GWOpenTargetReady = 0,
  /* Its process lives and has not answered yet: keep waiting. */
  GWOpenTargetStarting,
  /* Its process ended. */
  GWOpenTargetEnded,
  /* Its process lives but has not answered for longer than the limit: a
   * program that never will, such as a plain X11 program in a bundle. */
  GWOpenTargetSilent
};

/* How long a process may take to answer after its start. */
extern const NSTimeInterval GWOpenQueueLimit;
/* How often the waiting applications are looked at. */
extern const NSTimeInterval GWOpenQueueInterval;

/* listed: the application is listed as running; alive: the process the
 * launcher started for it still runs; sinceStart: seconds since then. */
GWOpenTargetState GWOpenTargetStateOf(BOOL listed, BOOL alive, NSTimeInterval sinceStart);

@interface GWQueuedOpen : NSObject
+ (instancetype)openOfKind:(GWOpenKind)kind
                    target:(NSString *)target
               application:(NSString *)application;
@property (nonatomic, readonly) GWOpenKind kind;
/* The path, or the address of an URL. */
@property (nonatomic, readonly, copy) NSString *target;
/* The application as the caller named it, for the handover. */
@property (nonatomic, readonly, copy) NSString *application;
@end

@interface GWOpenQueue : NSObject

/* Appends to the queue of the application (a bundle path). */
- (void)addOpen:(GWQueuedOpen *)open forApplication:(NSString *)bundle;

/* YES while files wait for the application: a new one must join them, or
 * it would overtake them. */
- (BOOL)isWaitingForApplication:(NSString *)bundle;

- (BOOL)isEmpty;

/* One round: each application with files is looked at once, in the order
 * its first file came.  A ready one gets its files through deliver, in
 * order; one that ended or stays silent loses them through giveUp; the
 * others keep them.  A queue is taken out before it is handed over, so a
 * file added meanwhile waits for the next round.  YES while files wait. */
- (BOOL)serviceWithState:(GWOpenTargetState (^)(NSString *bundle))state
                 deliver:(void (^)(GWQueuedOpen *open))deliver
                  giveUp:(void (^)(NSString *bundle, NSArray *opens, GWOpenTargetState why))giveUp;

@end

/* The log line of files given up: the application, why, and every file in
 * the order they came. */
NSString *GWOpenQueueGiveUpMessage(NSString *bundle, NSArray *opens, GWOpenTargetState why);
