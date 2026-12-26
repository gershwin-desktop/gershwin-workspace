/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* dsutil: reads and changes a folder's store file from a shell
 * (S-VIEW-390).  The rules are GWStoreCommandRun's. */

#import "GWStoreCommand.h"
#include <stdio.h>

int main(void)
{
  @autoreleasepool {
    NSArray *arguments = [[NSProcessInfo processInfo] arguments];
    NSMutableString *output = [NSMutableString string];
    NSMutableString *errors = [NSMutableString string];
    int status =
        GWStoreCommandRun([arguments subarrayWithRange:NSMakeRange(1, [arguments count] - 1)],
                          [[NSFileManager defaultManager] currentDirectoryPath], output, errors);
    fputs([output UTF8String], stdout);
    fputs([errors UTF8String], stderr);
    return status;
  }
}
