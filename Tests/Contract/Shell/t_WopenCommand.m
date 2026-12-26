/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_WopenCommand.m - the wopen command opens folders in the running
 * application, relative paths from the shell's folder, and says what it
 * could not open (Operations.md S-PLAT-730 to S-PLAT-733). */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"

/* The tool built in the tree of the application under test, else the one
 * on the PATH. */
static NSString *Wopen(void)
{
  NSString *app = [[[NSProcessInfo processInfo] environment] objectForKey: @"WTP_APP_PATH"];
  NSString *tree = [[[[app stringByDeletingLastPathComponent] stringByDeletingLastPathComponent]
                      stringByDeletingLastPathComponent]
                     stringByAppendingPathComponent: @"Tools/obj/wopen"];

  return [[NSFileManager defaultManager] isExecutableFileAtPath: tree] ? tree : @"wopen";
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client = [WTPClient connectWithTimeout: 10.0];

  START_SET("S-PLAT-730 wopen")
    NSString *root = ShFixture(@"wopen");
    NSString *one = [root stringByAppendingPathComponent: @"one"];
    NSString *two = [root stringByAppendingPathComponent: @"two"];
    NSString *out;
    int status = -1;

    if (client == nil)
      {
        SKIP("no application answers the test protocol")
      }
    [[NSFileManager defaultManager] createDirectoryAtPath: one withIntermediateDirectories: YES
                                               attributes: nil error: NULL];
    [[NSFileManager defaultManager] createDirectoryAtPath: two withIntermediateDirectories: YES
                                               attributes: nil error: NULL];
    out = ShSh([NSString stringWithFormat: @"cd '%@' && '%@' one 2>&1", root, Wopen()], &status);
    PASS(status == 0 && ShViewerFor(client, one, 8.0) != nil,
         "S-PLAT-730 a relative folder opens in its window (%s)", [out UTF8String])
    ShCloseViewersUnder(client, root);

    out = ShSh([NSString stringWithFormat: @"'%@' '%@' '%@' 2>&1", Wopen(), one, two], &status);
    PASS(ShViewerFor(client, one, 8.0) != nil, "S-PLAT-730 the first of two folders opens")
    /* The shipping wopen opens only its first argument. */
    WTP_PASS_FIXED(ShViewerFor(client, two, 8.0) != nil, "S-PLAT-730",
                   "every folder named opens");
    ShCloseViewersUnder(client, root);

    out = ShSh([NSString stringWithFormat: @"'%@' '%@/missing' 2>&1", Wopen(), root], &status);
    /* The shipping wopen says nothing and succeeds. */
    WTP_PASS_FIXED(status == 1 && [out rangeOfString: @"missing: No such file or directory"].location
                                    != NSNotFound,
                   "S-PLAT-732", "a missing path is named and the status is 1 (%s)",
                   [out UTF8String]);
    [[NSFileManager defaultManager] removeItemAtPath: root error: NULL];
  END_SET("S-PLAT-730 wopen")

  [pool release];
  return 0;
}
