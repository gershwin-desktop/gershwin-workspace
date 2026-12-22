/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Files for an application that is still starting wait in its queue and
 * are handed over in the order they came, or given up with a log line
 * (S-SHELL-150 to S-SHELL-155). */

#import "GWLauncher.h"
#import "GWOpenQueue.h"
#import "Testing.h"
#import <AppKit/AppKit.h>
#include <sys/stat.h>
#include <unistd.h>

static NSMutableArray *Logged;

static BOOL WaitFor(BOOL (*condition)(void), NSTimeInterval limit)
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow:limit];
  while (!condition() && [end timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  }
  return condition();
}

static BOOL Never(void)
{
  return NO;
}

static BOOL SomethingLogged(void)
{
  return [Logged count] > 0;
}

static NSString *Slurp(NSString *path)
{
  NSString *text = [NSString stringWithContentsOfFile:path
                                             encoding:NSUTF8StringEncoding
                                                error:NULL];
  return [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static void WriteExecutable(NSString *path, NSString *text)
{
  [[NSFileManager defaultManager] createDirectoryAtPath:[path stringByDeletingLastPathComponent]
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  [text writeToFile:path atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  chmod([path fileSystemRepresentation], 0755);
}

static GWQueuedOpen *File(NSString *path, NSString *application)
{
  return [GWQueuedOpen openOfKind:GWOpenKindFile target:path application:application];
}

static NSArray *Targets(NSArray *opens)
{
  NSMutableArray *names = [NSMutableArray array];
  for (GWQueuedOpen *open in opens) {
    [names addObject:open.target];
  }
  return names;
}

int main(void)
{
  @autoreleasepool {
    START_SET("state of an application (S-SHELL-150, S-SHELL-153)")
    PASS(GWOpenTargetStateOf(YES, YES, 1) == GWOpenTargetReady, "a listed application is asked");
    PASS(GWOpenTargetStateOf(YES, NO, 1) == GWOpenTargetReady,
         "also when it was started by someone else");
    PASS(GWOpenTargetStateOf(NO, YES, 2) == GWOpenTargetStarting,
         "a process that lives and is not listed yet is waited for");
    PASS(GWOpenTargetStateOf(NO, NO, 2) == GWOpenTargetEnded, "one that ended is not");
    PASS(GWOpenTargetStateOf(NO, YES, GWOpenQueueLimit + 1) == GWOpenTargetSilent,
         "nor one that has not answered for longer than the limit");
    PASS(GWOpenQueueLimit >= 25 && GWOpenQueueLimit <= 35, "the limit is about 30 s");
    PASS(GWOpenQueueInterval > 0.1 && GWOpenQueueInterval < 0.3, "rounds come about every 0.2 s");
    END_SET("state of an application (S-SHELL-150, S-SHELL-153)")

    START_SET("order (S-SHELL-151)")
    GWOpenQueue *queue = [[GWOpenQueue alloc] init];
    NSMutableArray *delivered = [NSMutableArray array];
    NSMutableArray *dropped = [NSMutableArray array];
    __block GWOpenTargetState x = GWOpenTargetStarting, y = GWOpenTargetStarting;
    GWOpenTargetState (^state)(NSString *) = ^GWOpenTargetState(NSString *bundle) {
      return [bundle isEqual:@"/A/X.app"] ? x : y;
    };
    void (^deliver)(GWQueuedOpen *) = ^(GWQueuedOpen *open) {
      [delivered addObject:open.target];
    };
    void (^giveUp)(NSString *, NSArray *, GWOpenTargetState) =
        ^(NSString *bundle, NSArray *opens, GWOpenTargetState why) {
          [dropped addObject:@[ bundle, Targets(opens), @(why) ]];
        };
    PASS([queue isEmpty] && ![queue isWaitingForApplication:@"/A/X.app"], "a new queue is empty");
    [queue addOpen:File(@"/d/b", @"X") forApplication:@"/A/X.app"];
    [queue addOpen:File(@"/d/c", @"X") forApplication:@"/A/X.app"];
    [queue addOpen:File(@"/d/z", @"Y") forApplication:@"/A/Y.app"];
    PASS([queue isWaitingForApplication:@"/A/X.app"] && [queue isWaitingForApplication:@"/A/Y.app"],
         "each application has its own queue");
    PASS([queue serviceWithState:state deliver:deliver giveUp:giveUp] && [delivered count] == 0 &&
             [dropped count] == 0,
         "nothing is handed over while the application starts");
    [queue addOpen:File(@"/d/d", @"X") forApplication:@"/A/X.app"];
    x = GWOpenTargetReady;
    PASS([queue serviceWithState:state deliver:deliver giveUp:giveUp],
         "files of another application still wait");
    PASS([delivered isEqual:(@[ @"/d/b", @"/d/c", @"/d/d" ])],
         "once it answers, the files go over in the order they came, late ones last (%s)",
         [[delivered description] UTF8String]);
    PASS(![queue isWaitingForApplication:@"/A/X.app"], "and its queue is empty");
    y = GWOpenTargetEnded;
    PASS(![queue serviceWithState:state deliver:deliver giveUp:giveUp] && [queue isEmpty],
         "a queue whose application ended is given up");
    PASS([dropped count] == 1 && [[[dropped firstObject] objectAtIndex:0] isEqual:@"/A/Y.app"] &&
             [[[dropped firstObject] objectAtIndex:1] isEqual:@[ @"/d/z" ]] &&
             [[[dropped firstObject] objectAtIndex:2] integerValue] == GWOpenTargetEnded,
         "with its files and the reason (%s)", [[dropped description] UTF8String]);

    /* A file that comes while the queue is handed over waits for the next
     * round: it is neither lost nor handed over twice. */
    [delivered removeAllObjects];
    [queue addOpen:File(@"/d/e", @"X") forApplication:@"/A/X.app"];
    __block BOOL added = NO;
    void (^deliverAndAdd)(GWQueuedOpen *) = ^(GWQueuedOpen *open) {
      [delivered addObject:open.target];
      if (!added) {
        added = YES;
        [queue addOpen:File(@"/d/f", @"X") forApplication:@"/A/X.app"];
      }
    };
    PASS([queue serviceWithState:state deliver:deliverAndAdd giveUp:giveUp],
         "a file added while handing over waits for the next round");
    PASS(![queue serviceWithState:state deliver:deliverAndAdd giveUp:giveUp],
         "which empties the queue");
    PASS([delivered isEqual:(@[ @"/d/e", @"/d/f" ])], "each file arrives once, in order (%s)",
         [[delivered description] UTF8String]);
    x = GWOpenTargetSilent;
    [queue addOpen:File(@"/d/g", @"X") forApplication:@"/A/X.app"];
    [queue serviceWithState:state deliver:deliver giveUp:giveUp];
    PASS([[[dropped lastObject] objectAtIndex:2] integerValue] == GWOpenTargetSilent,
         "an application that never answers loses its files too");
    END_SET("order (S-SHELL-151)")

    START_SET("log line (S-SHELL-153)")
    NSArray *opens = @[ File(@"/d/one.txt", @"X"), File(@"/d/two.txt", @"X") ];
    NSString *ended = GWOpenQueueGiveUpMessage(@"/A/Wine Thing.app", opens, GWOpenTargetEnded);
    NSString *silent = GWOpenQueueGiveUpMessage(@"/A/Wine Thing.app", opens, GWOpenTargetSilent);
    PASS([ended rangeOfString:@"Wine Thing"].location != NSNotFound &&
             [ended rangeOfString:@"/d/one.txt"].location != NSNotFound &&
             [ended rangeOfString:@"/d/two.txt"].location != NSNotFound,
         "the log names the application and every file (%s)", [ended UTF8String]);
    PASS([ended rangeOfString:@"ended"].location != NSNotFound &&
             [silent rangeOfString:@"30"].location != NSNotFound,
         "and why (%s)", [silent UTF8String]);
    END_SET("log line (S-SHELL-153)")

    START_SET("launcher (S-SHELL-150, S-SHELL-153, S-SHELL-155)")
    Logged = [NSMutableArray array];
    [GWLauncher setQueueLogHandler:^(NSString *line) {
      [Logged addObject:line];
    }];
    NSString *dir = [NSTemporaryDirectory()
        stringByAppendingPathComponent:[NSString
                                           stringWithFormat:@"t_OpenQueue-%d", (int)getpid()]];
    NSString *app = [dir stringByAppendingPathComponent:@"Wombat.app"];
    NSString *starts = [dir stringByAppendingPathComponent:@"starts.txt"];
    /* Never registers, ends after five seconds. */
    WriteExecutable(
        [app stringByAppendingPathComponent:@"Wombat"],
        [NSString stringWithFormat:@"#!/bin/sh\necho \"$@\" >> '%@'\nsleep 5\n", starts]);
    PASS([GWLauncher openFile:@"/tmp/first.txt" withApplication:app],
         "the first file starts the application");
    PASS([GWLauncher openFile:@"/tmp/second.txt" withApplication:app] &&
             [GWLauncher openFile:@"/tmp/third.txt" withApplication:app],
         "files that follow while it starts are accepted");
    PASS([GWLauncher launchApplication:app], "so is a plain launch");
    WaitFor(Never, 0.5);
    PASS([Slurp(starts) isEqualToString:@"-GSFilePath /tmp/first.txt"],
         "one copy starts, with the first file (%s)", [Slurp(starts) UTF8String]);
    PASS([Logged count] == 0, "nothing is given up while it lives (%s)",
         [[Logged description] UTF8String]);
    PASS(WaitFor(SomethingLogged, 10), "once it ends without answering, the files are given up");
    NSString *line = [Logged firstObject];
    PASS([line rangeOfString:@"Wombat"].location != NSNotFound &&
             [line rangeOfString:@"/tmp/second.txt"].location != NSNotFound &&
             [line rangeOfString:@"/tmp/third.txt"].location != NSNotFound &&
             [line rangeOfString:@"second"].location < [line rangeOfString:@"third"].location &&
             [line rangeOfString:@"first"].location == NSNotFound,
         "in one log line that names them in order (%s)", [line UTF8String]);

    /* A temporary file starts the application with the argument of the
     * system's own launch for one (S-SHELL-155). */
    [[NSFileManager defaultManager] removeItemAtPath:starts error:NULL];
    PASS([GWLauncher openTempFile:@"/tmp/temp.txt" withApplication:app],
         "a temporary file opens in an application that is not running");
    PASS([GWLauncher openTempFile:@"/tmp/temp2.txt" withApplication:app],
         "a second one waits for it");
    WaitFor(Never, 0.5);
    PASS([Slurp(starts) isEqualToString:@"-GSTempPath /tmp/temp.txt"],
         "which starts once, with the temporary file argument (%s)", [Slurp(starts) UTF8String]);
    [Logged removeAllObjects];
    PASS(WaitFor(SomethingLogged, 10) &&
             [[Logged firstObject] rangeOfString:@"/tmp/temp2.txt"].location != NSNotFound,
         "and the waiting one is given up with the process");
    [GWLauncher setQueueLogHandler:nil];
    [[NSFileManager defaultManager] removeItemAtPath:dir error:NULL];
    END_SET("launcher (S-SHELL-150, S-SHELL-153, S-SHELL-155)")
  }
  return 0;
}
