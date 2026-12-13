/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWPreferencePane.h"

NSString *GWPreferencePanePath(NSString *name, NSArray *libraryDirectories)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *bundle = [name stringByAppendingPathExtension:@"prefPane"];

  for (NSString *library in libraryDirectories) {
    NSString *path = [[library stringByAppendingPathComponent:@"Bundles"]
        stringByAppendingPathComponent:bundle];
    BOOL isDir = NO;

    if ([fm fileExistsAtPath:path isDirectory:&isDir] && isDir) {
      return path;
    }
  }
  return nil;
}

NSArray *GWLibraryDirectories(void)
{
  return NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSAllDomainsMask, YES);
}
