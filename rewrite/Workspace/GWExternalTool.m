/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import <GWCoreServices/GWTaskLaunch.h>

#import "GWExternalTool.h"

NSString *GWFindTool(NSString *name)
{
  NSString *search = [[[NSProcessInfo processInfo] environment] objectForKey:@"PATH"];
  for (NSString *folder in [search ?: @"/usr/bin:/bin" componentsSeparatedByString:@":"]) {
    /* A relative entry would find a program by the current folder, which is
     * whatever folder Workspace happens to run in (Q-B-0059). */
    NSString *path = [folder stringByAppendingPathComponent:name];
    if ([folder isAbsolutePath] && [[NSFileManager defaultManager] isExecutableFileAtPath:path]) {
      return path;
    }
  }
  return nil;
}

BOOL GWRunTool(NSString *tool, NSArray *arguments, NSTimeInterval limit)
{
  NSTask *task = [[NSTask alloc] init];
  [task setLaunchPath:tool];
  [task setArguments:arguments];
  [task setStandardOutput:[NSFileHandle fileHandleWithNullDevice]];
  [task setStandardError:[NSFileHandle fileHandleWithNullDevice]];
  /* Callers run this on worker threads that may end first (S-OPS-708). */
  if (!GWLaunchTask(task, NULL)) {
    return NO;
  }
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:limit];
  while ([task isRunning] && [deadline timeIntervalSinceNow] > 0) {
    [NSThread sleepForTimeInterval:0.05];
  }
  if ([task isRunning]) {
    [task terminate];
    [task waitUntilExit];
    return NO;
  }
  return [task terminationStatus] == 0;
}
