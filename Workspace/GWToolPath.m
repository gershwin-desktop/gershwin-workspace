/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWToolPath.h"

#include <stdlib.h>

#if defined(_WIN32)
/* Windows separates PATH with semicolons and has no standard directories
 * of its own outside PATH; its programs carry the .exe suffix. */
static NSString *const GWPathSeparator = @";";
static NSString *const GWStandardPath = @"";
static NSString *const GWExecutableSuffix = @".exe";
#else
#include <paths.h>
static NSString *const GWPathSeparator = @":";
static NSString *const GWStandardPath = @_PATH_STDPATH;
static NSString *const GWExecutableSuffix = @"";
#endif

NSString *GWPathOfTool(NSString *name)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  const char *pathValue = getenv("PATH");
  NSMutableArray *dirs = [NSMutableArray array];
  NSString *file;
  NSString *dir;

  if ([name length] == 0 || [name rangeOfString: @"/"].location != NSNotFound) {
    return nil;
  }
  file = [name stringByAppendingString: GWExecutableSuffix];
  if (pathValue != NULL) {
    [dirs addObjectsFromArray: [[NSString stringWithUTF8String: pathValue]
                                componentsSeparatedByString: GWPathSeparator]];
  }
  [dirs addObjectsFromArray: [GWStandardPath componentsSeparatedByString: GWPathSeparator]];
  for (dir in dirs) {
    NSString *candidate;

    /* An empty entry means the current directory to a shell; a tool run
     * on the user's behalf is never taken from there. */
    if ([dir isAbsolutePath] == NO) {
      continue;
    }
    candidate = [dir stringByAppendingPathComponent: file];
    if ([fm isExecutableFileAtPath: candidate]) {
      return candidate;
    }
  }
  return nil;
}
