/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* wopen: opens files, folders and applications in the running Workspace
 * (S-PLAT-730).  The rules are GWOpenCommandRun's; this only connects to
 * the application and prints. */

#import "GWOpenCommand.h"
#include <stdio.h>

/* A Workspace that hangs must not hang the shell with it. */
static const NSTimeInterval AnswerTimeout = 20;

int main(void)
{
  @autoreleasepool {
    NSArray *arguments = [[NSProcessInfo processInfo] arguments];
    arguments = [arguments subarrayWithRange:NSMakeRange(1, [arguments count] - 1)];
    NSMutableString *output = [NSMutableString string];
    NSMutableString *errors = [NSMutableString string];
    int status = GWOpenCommandRun(
        arguments, [[NSFileManager defaultManager] currentDirectoryPath],
        ^id<GWOpenRequests>(void) {
          /* The name of the application's services on this host, which
           * both the shipping application and WorkspaceNext serve. */
          NSConnection *connection = [NSConnection connectionWithRegisteredName:@"Workspace"
                                                                           host:nil];
          [connection setRequestTimeout:AnswerTimeout];
          [connection setReplyTimeout:AnswerTimeout];
          NSDistantObject *proxy = [connection rootProxy];
          [proxy setProtocolForProxy:@protocol(GWOpenRequests)];
          return (id<GWOpenRequests>)proxy;
        },
        output, errors);
    fputs([output UTF8String], stdout);
    fputs([errors UTF8String], stderr);
    return status;
  }
}
