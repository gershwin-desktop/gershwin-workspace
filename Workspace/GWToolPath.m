/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWToolPath.h"

#include <paths.h>
#include <stdlib.h>

NSString *GWPathOfTool(NSString *name)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  const char *pathValue = getenv("PATH");
  NSMutableArray *dirs = [NSMutableArray array];
  NSString *dir;

  if ([name length] == 0 || [name rangeOfString: @"/"].location != NSNotFound) {
    return nil;
  }
  if (pathValue != NULL) {
    [dirs addObjectsFromArray: [[NSString stringWithUTF8String: pathValue]
                                componentsSeparatedByString: @":"]];
  }
  [dirs addObjectsFromArray: [@_PATH_STDPATH componentsSeparatedByString: @":"]];
  for (dir in dirs) {
    NSString *candidate;

    /* An empty entry means the current directory to a shell; a tool run
     * on the user's behalf is never taken from there. */
    if ([dir isAbsolutePath] == NO) {
      continue;
    }
    candidate = [dir stringByAppendingPathComponent: name];
    if ([fm isExecutableFileAtPath: candidate]) {
      return candidate;
    }
  }
  return nil;
}
