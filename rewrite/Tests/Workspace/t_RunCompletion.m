/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Tools > Run... completion and targets (S-DESK-048, Q-C-0002 to Q-C-0005,
 * Q-C-0011, Q-C-0012). */

#import "GWRunCompletion.h"
#import "Testing.h"

static NSTimeInterval Now = 100;

static void Make(NSString *path, BOOL directory, BOOL executable)
{
  NSFileManager *files = [NSFileManager defaultManager];
  if (directory) {
    [files createDirectoryAtPath:path
        withIntermediateDirectories:YES
                         attributes:nil
                              error:NULL];
  }
  else {
    [files createFileAtPath:path
                   contents:[NSData data]
                 attributes:@{NSFilePosixPermissions : @(executable ? 0755 : 0644)}];
  }
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:@"t_RunCompletion"];
  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  NSString *apps = [root stringByAppendingPathComponent:@"Applications"];
  NSString *bin = [root stringByAppendingPathComponent:@"bin"];
  Make([apps stringByAppendingPathComponent:@"Zebra Draw.app"], YES, NO);
  Make([apps stringByAppendingPathComponent:@"Zeta.app"], YES, NO);
  Make([apps stringByAppendingPathComponent:@"Zap.app"], YES, NO);
  Make(bin, YES, NO);
  Make([bin stringByAppendingPathComponent:@"zsh-tool"], NO, YES);
  Make([bin stringByAppendingPathComponent:@"zdata"], NO, NO);
  Make([root stringByAppendingPathComponent:@"folder/inner"], YES, NO);
  NSArray *appFolders = @[ apps ];
  NSArray *pathFolders = @[ bin ];
  GWListingCache *cache = [[GWListingCache alloc] initWithClock:^NSTimeInterval {
    return Now;
  }];

  START_SET("Q-C-0003 Q-C-0005 command completion")
  PASS_EQUAL(GWRunCompletionSuffix(@"Z", NO, appFolders, pathFolders, cache), @"ap",
             "application names come first, in name order, without .app");
  PASS_EQUAL(GWRunCompletionSuffix(@"Zebra D", NO, appFolders, pathFolders, cache), @"raw",
             "a name with a space completes as typed");
  PASS(GWRunCompletionSuffix(@"zs", NO, appFolders, pathFolders, cache) == nil,
       "PATH is not searched while typing");
  PASS_EQUAL(GWRunCompletionSuffix(@"zs", YES, appFolders, pathFolders, cache), @"h-tool",
             "an explicit Tab searches PATH");
  PASS(GWRunCompletionSuffix(@"zd", YES, appFolders, pathFolders, cache) == nil,
       "PATH entries that are not executable are not offered");
  PASS(GWRunCompletionSuffix(@"Zap", NO, appFolders, pathFolders, cache) == nil,
       "a complete name has nothing to add");
  PASS(GWRunCompletionSuffix(@"Z ", NO, appFolders, pathFolders, cache) == nil,
       "nothing after a space");
  PASS(GWRunCompletionSuffix(@"", NO, appFolders, pathFolders, cache) == nil, "nothing for no text");
  PASS_EQUAL(GWRunCompletionSuffix([root stringByAppendingString:@"/fol"], NO, appFolders,
                                   pathFolders, cache),
             @"der", "a path completes like a folder");
  PASS_EQUAL(GWRunCompletionSuffix([@"cat " stringByAppendingString:
                                        [root stringByAppendingString:@"/fol"]],
                                   NO, appFolders, pathFolders, cache),
             @"der", "so does a path in the arguments");
  END_SET("Q-C-0003 Q-C-0005 command completion")

  START_SET("Q-C-0002 listing cache")
  Make([apps stringByAppendingPathComponent:@"Zzz.app"], YES, NO);
  PASS(GWRunCompletionSuffix(@"Zz", NO, appFolders, pathFolders, cache) == nil,
       "a listing is reused within its lifetime");
  Now += GWListingCacheLifetime + 1;
  PASS_EQUAL(GWRunCompletionSuffix(@"Zz", NO, appFolders, pathFolders, cache), @"z",
             "and read again once the lifetime is over");
  END_SET("Q-C-0002 listing cache")

  START_SET("Q-C-0011 Q-C-0012 targets")
  GWRunTarget *url = GWRunTargetForLine(@"https://example.org/no/such/file", appFolders);
  PASS(url != nil && url.kind == GWRunTargetURL, "a URL is a target without a file check");
  PASS_EQUAL(url.location, @"https://example.org/no/such/file", "its text is kept");
  GWRunTarget *app = GWRunTargetForLine(@"Zebra Draw one", appFolders);
  PASS(app != nil && app.kind == GWRunTargetApplication, "an application name with a space");
  PASS_EQUAL(app.location, [apps stringByAppendingPathComponent:@"Zebra Draw.app"],
             "the longest resolving prefix is the program");
  PASS_EQUAL(app.arguments, @[ @"one" ], "the rest are arguments");
  GWRunTarget *program = GWRunTargetForLine(@"/bin/sh -c true", appFolders);
  PASS(program != nil && program.kind == GWRunTargetExecutable, "a path to a program");
  PASS_EQUAL(program.arguments, (@[ @"-c", @"true" ]), "its arguments follow");
  PASS(GWRunTargetForLine(@"no-such-program-q0012 x", appFolders) == nil, "an unknown name is none");
  END_SET("Q-C-0011 Q-C-0012 targets")

  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
