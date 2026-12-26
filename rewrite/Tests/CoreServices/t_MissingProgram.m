/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The messages of a helper program that is not installed are known again
 * wherever they are shown (S-SHELL-129). */

#import "GWMissingProgram.h"
#import "Testing.h"

int main(void)
{
  @autoreleasepool {
    START_SET("missing programs (S-SHELL-129)")
    NSString *message =
        GWMissingProgramMessage(@"wtpsshfs", @"Connecting needs %@, which is not installed.");
    PASS_EQUAL(message, @"Connecting needs wtpsshfs, which is not installed.",
               "the message names the program");
    PASS_EQUAL(GWMissingProgramInText(message), @"wtpsshfs", "it is known again as it is");
    PASS_EQUAL(GWMissingProgramInText([NSString
                   stringWithFormat:@"The server \"x\" cannot be connected: %@", message]),
               @"wtpsshfs", "and inside a longer sentence");
    PASS(GWMissingProgramInText(@"Connecting needs wtpsshfs.") == nil &&
             GWMissingProgramInText(@"") == nil && GWMissingProgramInText(nil) == nil,
         "other text names no program");
    GWMissingProgramMessage(@"wtpother", @"%@ is needed.");
    PASS_EQUAL(GWMissingProgramInText(@"wtpother is needed."), @"wtpother",
               "each message names its own program");
    for (int i = 0; i < 100; i++) {
      GWMissingProgramMessage([NSString stringWithFormat:@"wtpmany%d", i], @"%@ is missing.");
    }
    PASS(GWMissingProgramInText(message) == nil, "only the recent messages are remembered");
    PASS_EQUAL(GWMissingProgramInText(@"wtpmany99 is missing."), @"wtpmany99", "the latest is");
    END_SET("missing programs (S-SHELL-129)")
  }
  return 0;
}
