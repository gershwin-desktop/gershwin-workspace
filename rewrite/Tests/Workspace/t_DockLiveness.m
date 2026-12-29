/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Whether a launched application is still alive, how long the answer is
 * kept, the name a tile falls back to and the rediscovery of an
 * application by its window class (S-DOCK-023, S-DOCK-057, S-PLAT-504). */

#import "GWDockLiveness.h"
#import "Testing.h"

@interface FakeWindow : NSObject
@property (nonatomic, copy) NSString *windowClass;
@property (nonatomic, copy) NSString *windowInstance;
@property (nonatomic) int pid;
@property (nonatomic) BOOL skipsTaskbar;
@end

@implementation FakeWindow
@synthesize windowClass, windowInstance, pid, skipsTaskbar;
@end

static FakeWindow *Window(NSString *windowClass, int pid)
{
  FakeWindow *window = [[FakeWindow new] autorelease];
  window.windowClass = windowClass;
  window.pid = pid;
  return window;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSSet *tree = [NSSet setWithObjects:@100, @101, nil];
  NSSet *noOne = [NSSet set];
  NSDictionary *names = @{@7 : @"bash", @8 : @"VeryLongApplicationName"};

  START_SET("Q-B-0161 a launcher's children keep the launch alive")
  PASS(GWLaunchIsAlive(
           tree,
           ^BOOL(int pid) {
             return pid == 101;
           },
           99, @"Edit", names),
       "a live child keeps the launch alive although the launcher is gone");
  PASS(!GWLaunchIsAlive(
           tree,
           ^BOOL(int pid) {
             return NO;
           },
           99, @"Edit", names),
       "a launch whose processes are all gone is dead after the grace period");
  END_SET("Q-B-0161 a launcher's children keep the launch alive")

  START_SET("Q-B-0161 grace period, then the name")
  PASS(GWLaunchIsAlive(
           noOne,
           ^BOOL(int pid) {
             return NO;
           },
           GWLaunchGraceInterval - 0.1, @"Edit", names),
       "a launch that left no process is given a grace period");
  PASS(!GWLaunchIsAlive(
           noOne,
           ^BOOL(int pid) {
             return NO;
           },
           GWLaunchGraceInterval, @"Edit", names),
       "after it, a launch no process of the user is named for is dead");
  PASS(GWLaunchIsAlive(
           noOne,
           ^BOOL(int pid) {
             return NO;
           },
           GWLaunchGraceInterval, @"bash", names),
       "after it, a process of the user with the application's name keeps it alive");
  PASS(GWProcessNameMatches(@"VeryLongApplica", @"VeryLongApplicationName"),
       "the name is matched on the 15 characters the kernel keeps");
  PASS(!GWProcessNameMatches(@"VeryLongApplicb", @"VeryLongApplicationName") &&
           !GWProcessNameMatches(@"", @"") && !GWProcessNameMatches(@"bash", nil),
       "other names, and no name, do not match");
  END_SET("Q-B-0161 grace period, then the name")

  START_SET("Q-B-0129 answers are kept for half a second")
  GWLivenessCache *cache = [[GWLivenessCache new] autorelease];
  __block int loads = 0;
  id (^load)(void) = ^id {
    return @(++loads);
  };
  PASS_EQUAL([cache valueAt:10 load:load], @1, "the first question reads");
  PASS_EQUAL([cache valueAt:10.4 load:load], @1, "a question within half a second does not");
  PASS_EQUAL([cache valueAt:10.5 load:load], @2, "one after half a second reads again");
  PASS(loads == 2, "and nothing else was read");
  END_SET("Q-B-0129 answers are kept for half a second")

  START_SET("Q-B-0182 the name of a tile is never empty")
  PASS_EQUAL(GWDockApplicationName(@"Edit", @"/Apps/Other.app", @"x"), @"Edit",
             "a given name is used");
  PASS_EQUAL(GWDockApplicationName(@"", @"/Apps/Edit.app", @"x"), @"Edit",
             "an empty name falls back to the bundle name");
  PASS_EQUAL(GWDockApplicationName(nil, @"/usr/bin/tool", @"tool"), @"tool",
             "a path that does not end in .app falls back to the process name");
  PASS_EQUAL(GWDockApplicationName(nil, nil, @"Workspace"), @"Workspace",
             "a sudo re-exec with no bundle is named by its process");
  PASS(GWDockApplicationName(nil, nil, nil) == nil, "with nothing to go by there is no name");
  END_SET("Q-B-0182 the name of a tile is never empty")

  START_SET("Q-B-0163 an application is found again by its window class")
  NSArray *classes = @[ @"edit" ];
  NSArray *windows = @[ Window(@"Other", 5), Window(@"Edit", 200) ];
  PASS(GWRediscoveredProcess(
           100,
           ^BOOL(int pid) {
             return pid == 100;
           },
           windows, classes) == 100,
       "while the recorded process lives it stays the application's process");
  PASS(GWRediscoveredProcess(
           100,
           ^BOOL(int pid) {
             return pid == 200;
           },
           windows, classes) == 200,
       "once it is gone the process of a window of the class takes its place");
  PASS(GWRediscoveredProcess(
           100,
           ^BOOL(int pid) {
             return NO;
           },
           windows, classes) == 0,
       "a window of a process that has ended does not count");
  PASS(GWRediscoveredProcess(
           100,
           ^BOOL(int pid) {
             return YES;
           },
           @[ Window(@"Other", 5) ], @[ @"edit" ]) == 100,
       "a live recorded process is not looked up again");
  PASS(GWRediscoveredProcess(
           100,
           ^BOOL(int pid) {
             return pid == 5;
           },
           @[ Window(@"Other", 5) ], classes) == 0,
       "no window of the class: the application has ended");
  END_SET("Q-B-0163 an application is found again by its window class")

  START_SET("S-DOCK-070 a wrapper's program is followed by a process of its windows")
  NSSet *programs = [NSSet setWithObjects:@300, @200, nil];
  PASS(GWLivingProcess(programs,
                       ^BOOL(int pid) {
                         return YES;
                       }) == 200,
       "the lowest process of the program's windows is the one to follow");
  PASS(GWLivingProcess(programs,
                       ^BOOL(int pid) {
                         return pid == 300;
                       }) == 300,
       "a process that has ended is not followed");
  PASS(GWLivingProcess(programs,
                       ^BOOL(int pid) {
                         return NO;
                       }) == 0,
       "with none alive there is nothing to follow");
  PASS(GWLivingProcess(nil,
                       ^BOOL(int pid) {
                         return YES;
                       }) == 0,
       "a tile with no windows known has nothing to follow");
  END_SET("S-DOCK-070 a wrapper's program is followed by a process of its windows")

  [pool release];
  return 0;
}
