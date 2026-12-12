/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* A privileged helper succeeds by its exit status. sudo refusing the
 * password, or a helper that is killed, writes no "ERROR:" line, and such
 * a run must not be reported as a disk that was written. Stopping ends the
 * helper rather than leaving it writing as root in the background. */

#import <Foundation/Foundation.h>

#import "Testing.h"

#include "ISOWrite/GWHelperTask.m"

static NSTask *shell(NSString *script)
{
  NSTask *task = [[NSTask new] autorelease];

  [task setLaunchPath:@"/bin/sh"];
  [task setArguments:[NSArray arrayWithObjects:@"-c", script, nil]];
  return task;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSMutableArray *lines = [NSMutableArray array];
  void (^collect)(NSString *) = ^(NSString *line) {
    [lines addObject:line];
  };
  BOOL (^never)(void) = ^BOOL(void) {
    return NO;
  };
  NSString *error = nil;
  NSDate *start;
  BOOL ok;

  ok = [GWHelperTask runTask:shell(@"echo 'PROGRESS: 50.0% (1 / 2 bytes)' >&2; printf 'SUCCESS: do"
                                   @"ne' >&2; exit 0")
                 lineHandler:collect
                  shouldStop:never
                       error:&error];
  PASS(ok, "a helper that exits with 0 succeeded");
  PASS_EQUAL(lines,
             ([NSArray arrayWithObjects:@"PROGRESS: 50.0% (1 / 2 bytes)", @"SUCCESS: done", nil]),
             "every line it writes is handed on, the last one without a newline too");

  error = nil;
  ok = [GWHelperTask runTask:shell(@"echo 'sudo: no password was provided' >&2; exit 1")
                 lineHandler:collect
                  shouldStop:never
                       error:&error];
  PASS(ok == NO, "a helper that exits with 1 and no ERROR line failed");
  PASS_EQUAL(error, @"sudo: no password was provided", "its last line says why");

  error = nil;
  ok = [GWHelperTask
          runTask:shell(@"echo 'ERROR: Write failed: No space' >&2; echo more >&2; exit 1")
      lineHandler:collect
       shouldStop:never
            error:&error];
  PASS(ok == NO && [error isEqual:@"Write failed: No space"], "an ERROR line is the reason");

  error = nil;
  ok = [GWHelperTask runTask:shell(@"kill -9 $$")
                 lineHandler:collect
                  shouldStop:never
                       error:&error];
  PASS(ok == NO && [error length] > 0, "a helper that is killed failed, with a reason");

  error = @"unchanged";
  start = [NSDate date];
  ok = [GWHelperTask runTask:shell(@"exec sleep 30")
                 lineHandler:collect
                  shouldStop:^BOOL(void) {
                    return [start timeIntervalSinceNow] < -0.5;
                  }
                       error:&error];
  PASS(ok == NO, "a stopped helper did not succeed");
  PASS([start timeIntervalSinceNow] > -10, "stopping ends the helper instead of waiting for it");
  PASS(error == nil, "a stop is not an error");

  ok = [GWHelperTask runTask:shell(@"exit 0") lineHandler:collect shouldStop:never error:NULL];
  PASS(ok, "a helper that says nothing and exits with 0 succeeded");

  [arp release];
  return 0;
}
