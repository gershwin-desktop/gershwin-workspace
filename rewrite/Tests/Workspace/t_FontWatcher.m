/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The font watcher: the two-second debounce, one run at a time, the tool's
 * environment and a real folder watch with a stand-in tool
 * (S-SHELL-280 to S-SHELL-289, Q-B-0077, Q-B-0078). */

#import "GWFontWatcher.h"
#import "Testing.h"
#import <AppKit/AppKit.h>
#include <sys/stat.h>
#include <unistd.h>

static int Updates;

static BOOL WaitFor(BOOL (*condition)(void), NSTimeInterval limit)
{
  NSDate *end = [NSDate dateWithTimeIntervalSinceNow:limit];
  while (!condition() && [end timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  }
  return condition();
}

static BOOL OneUpdate(void)
{
  return Updates >= 1;
}

static BOOL Never(void)
{
  return NO;
}

static NSString *Slurp(NSString *path)
{
  return [NSString stringWithContentsOfFile:path encoding:NSUTF8StringEncoding error:NULL];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("font watcher")

  /* The schedule, with the clock in the test's hand. */
  GWFontCacheSchedule *s = [[GWFontCacheSchedule alloc] initWithDelay:2];
  PASS([s secondsUntilRunAt:0] < 0, "nothing pending, nothing to wait for")
  [s noteChangeInFolder:@"/b" at:10];
  PASS([s secondsUntilRunAt:10] == 2, "a change waits two seconds")
  [s noteChangeInFolder:@"/a" at:11.5];
  PASS([s secondsUntilRunAt:12] == 1.5, "a further change starts the wait over")
  PASS([s beginRunAt:13] == nil, "no run before the quiet time has passed")
  NSArray *folders = [s beginRunAt:13.5];
  PASS([folders isEqual:(@[ @"/a", @"/b" ])], "the run scans the changed folders, sorted")
  PASS([s isRunning] && ![s hasPendingChanges], "the folders are taken by the run")
  [s noteChangeInFolder:@"/a" at:14];
  [s noteChangeInFolder:@"/a" at:15];
  PASS([s secondsUntilRunAt:100] < 0 && [s beginRunAt:100] == nil,
       "no second run while one is active")
  [s endRun];
  PASS([s secondsUntilRunAt:15.5] == 1.5, "after the run, the debounce of the later change counts")
  PASS([[s beginRunAt:17] isEqual:@[ @"/a" ]], "exactly one more run for the changes meanwhile")
  [s endRun];
  PASS([s beginRunAt:99] == nil, "and nothing after that")
  PASS(GWFontCacheDelay == 2.0, "the delay is two seconds")

  /* The environment. */
  NSDictionary *environment = GWFontToolEnvironment(@{ @"HOME" : @"/old", @"PATH" : @"/bin" },
                                                    @"/Users/me", @"/System/Library/Preferences");
  PASS([environment[@"HOME"] isEqual:@"/Users/me"], "HOME is the user's home")
  PASS([environment[@"FONTCONFIG_PATH"] isEqual:@"/System/Library/Preferences"],
       "the font configuration comes from the system preferences")
  PASS([environment[@"PATH"] isEqual:@"/bin"], "the rest is kept")

  /* A real watch with a stand-in tool that records what it is given. */
  NSFileManager *files = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString
                                         stringWithFormat:@"t_FontWatcher-%d", (int)getpid()]];
  NSString *fonts = [root stringByAppendingPathComponent:@"Fonts"];
  NSString *log = [root stringByAppendingPathComponent:@"log"];
  NSString *tool = [root stringByAppendingPathComponent:@"tool"];
  [files createDirectoryAtPath:fonts withIntermediateDirectories:YES attributes:nil error:NULL];
  NSString *script = [NSString stringWithFormat:@"#!/bin/sh\necho \"$@ $HOME $FONTCONFIG_PATH\" "
                                                @">> '%@'\nsleep 0.3\n",
                                                log];
  [script writeToFile:tool atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  chmod([tool fileSystemRepresentation], 0755);

  GWFontWatcher *watcher = [[GWFontWatcher alloc] init];
  watcher.folders = @[ fonts, [root stringByAppendingPathComponent:@"absent"] ];
  watcher.delay = 0.4;
  watcher.toolPath = tool;
  watcher.environment = GWFontToolEnvironment(@{}, @"/h", @"/c");
  watcher.didUpdate = ^{
    Updates++;
  };
  PASS([watcher start], "the folder that exists is watched, the absent one waited for")
  for (int i = 0; i < 3; i++) {
    [@"x" writeToFile:[fonts stringByAppendingPathComponent:[NSString stringWithFormat:@"f%d", i]]
           atomically:NO
             encoding:NSUTF8StringEncoding
                error:NULL];
    WaitFor(Never, 0.1);
  }
  PASS(Updates == 0, "no run during the burst")
  PASS(WaitFor(OneUpdate, 5), "one run ends and the update is announced")
  WaitFor(Never, 1.0);
  PASS(Updates == 1, "a burst makes one run")
  NSString *record = Slurp(log);
  NSString *expected = [NSString stringWithFormat:@"%@ /h /c\n", fonts];
  PASS([record isEqual:expected], "the tool got the changed folder and the environment")
  [watcher stop];

  /* A missing tool: no run, no update. */
  Updates = 0;
  GWFontWatcher *none = [[GWFontWatcher alloc] init];
  none.folders = @[ fonts ];
  none.delay = 0.2;
  none.toolPath = [root stringByAppendingPathComponent:@"nope"];
  none.didUpdate = ^{
    Updates++;
  };
  [none start];
  [@"y" writeToFile:[fonts stringByAppendingPathComponent:@"g"]
         atomically:NO
           encoding:NSUTF8StringEncoding
              error:NULL];
  WaitFor(Never, 1.5);
  PASS(Updates == 0, "a tool that cannot start announces nothing")
  [none stop];

  /* A Fonts folder that appears later, with a font in it already, in a
   * domain whose Library folder is absent as well. */
  Updates = 0;
  NSString *domain = [root stringByAppendingPathComponent:@"domain"];
  NSString *late = [domain stringByAppendingPathComponent:@"Library/Fonts"];
  [files removeItemAtPath:log error:NULL];
  GWFontWatcher *later = [[GWFontWatcher alloc] init];
  later.folders = @[ late ];
  later.delay = 0.3;
  later.toolPath = tool;
  later.environment = GWFontToolEnvironment(@{}, @"/h", @"/c");
  later.didUpdate = ^{
    Updates++;
  };
  PASS([later start], "an absent folder is watched through its nearest existing ancestor")
  WaitFor(Never, 0.5);
  PASS(Updates == 0, "nothing runs while the folder is absent")
  [files createDirectoryAtPath:[domain stringByAppendingPathComponent:@"Library"]
      withIntermediateDirectories:YES
                       attributes:nil
                            error:NULL];
  WaitFor(Never, 0.5);
  PASS(Updates == 0, "the Library folder alone starts nothing")
  [files createDirectoryAtPath:late withIntermediateDirectories:YES attributes:nil error:NULL];
  [@"z" writeToFile:[late stringByAppendingPathComponent:@"first"]
         atomically:NO
           encoding:NSUTF8StringEncoding
              error:NULL];
  PASS(WaitFor(OneUpdate, 5), "the new Fonts folder is scanned")
  WaitFor(Never, 1.0);
  PASS(Updates == 1, "once")
  expected = [NSString stringWithFormat:@"%@ /h /c\n", late];
  PASS([Slurp(log) isEqual:expected], "the tool got the new folder")
  Updates = 0;
  [@"w" writeToFile:[late stringByAppendingPathComponent:@"second"]
         atomically:NO
           encoding:NSUTF8StringEncoding
              error:NULL];
  PASS(WaitFor(OneUpdate, 5), "the new folder is watched from then on")
  [later stop];

  [files removeItemAtPath:root error:NULL];
  END_SET("font watcher")
  [pool release];
  return 0;
}
