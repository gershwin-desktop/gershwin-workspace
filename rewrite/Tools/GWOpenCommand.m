/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWOpenCommand.h"

static NSString *const Usage =
    @"usage: wopen [--] path ...\n"
    @"Opens each file, folder or application in Workspace, as a double\n"
    @"click opens it.  Relative paths are taken from the current folder.\n";

/* An address such as https://host/page goes to the application as it is;
 * it opens the address in the program that handles it (S-NET-206). */
static BOOL IsAddress(NSString *argument)
{
  NSRange scheme = [argument rangeOfString:@"://"];
  if (scheme.location == NSNotFound || scheme.location == 0) {
    return NO;
  }
  NSCharacterSet *letters = [NSCharacterSet
      characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ"
                                         @"0123456789+-."];
  NSString *name = [argument substringToIndex:scheme.location];
  return [[name stringByTrimmingCharactersInSet:letters] length] == 0;
}

int GWOpenCommandRun(NSArray *arguments, NSString *cwd, id<GWOpenRequests> (^connect)(void),
                     NSMutableString *output, NSMutableString *errors)
{
  NSMutableArray *targets = [NSMutableArray array];
  BOOL optionsEnded = NO;
  for (NSString *argument in arguments) {
    if (!optionsEnded && [argument isEqualToString:@"--"]) {
      optionsEnded = YES;
    }
    else if (!optionsEnded &&
             ([argument isEqualToString:@"-h"] || [argument isEqualToString:@"--help"])) {
      [output appendString:Usage];
      return 0;
    }
    else if (!optionsEnded && [argument length] > 1 && [argument hasPrefix:@"-"]) {
      [errors appendFormat:@"wopen: unknown option %@\n%@", argument, Usage];
      return 1;
    }
    else if (IsAddress(argument)) {
      [targets addObject:argument];
    }
    else {
      /* An empty argument names the current folder, as a relative path
       * with no name in it would. */
      NSString *path =
          [argument isAbsolutePath] ? argument : [cwd stringByAppendingPathComponent:argument];
      [targets addObject:[path stringByStandardizingPath]];
    }
  }
  if ([targets count] == 0) {
    [errors appendString:Usage];
    return 1;
  }
  int status = 0;
  id<GWOpenRequests> workspace = nil;
  BOOL looked = NO;
  for (NSString *target in targets) {
    /* Checked here as well as in the application, so the shell is told
     * which path was wrong. */
    if (!IsAddress(target) && ![[NSFileManager defaultManager] fileExistsAtPath:target]) {
      [errors appendFormat:@"wopen: %@: No such file or directory\n", target];
      status = 1;
      continue;
    }
    if (!looked) {
      looked = YES;
      workspace = connect();
      if (workspace == nil) {
        [errors appendString:@"wopen: Workspace is not running\n"];
        return 1;
      }
    }
    @try {
      if (![workspace application:nil openFile:target]) {
        [errors appendFormat:@"wopen: %@: Workspace did not accept it\n", target];
        status = 1;
      }
    }
    @catch (NSException *exception) {
      [errors
          appendFormat:@"wopen: %@: Workspace did not answer (%@)\n", target, [exception reason]];
      return 1;
    }
  }
  return status;
}
