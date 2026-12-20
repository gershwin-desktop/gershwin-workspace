/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Tools > Run... reads its line without a shell (S-DESK-048, T-039). */

#import "GWRunCompletion.h"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-DESK-048 the command line")
  NSArray *words = GWRunCommandWords(@"  app  one \"two words\" ~ $HOME ");
  NSArray *expected = @[ @"app", @"one", @"two words", @"~", @"$HOME" ];
  PASS_EQUAL(words, expected, "words split at spaces, quotes keep a word, nothing expands");
  PASS_EQUAL(GWRunCommandWords(@"a \"\" b"), (@[ @"a", @"", @"b" ]), "\"\" is an empty word");
  PASS(GWRunCommandWords(@"   ") == nil, "an empty line runs nothing");
  PASS(GWRunCommandWords(@"a \"b") == nil, "an open quote runs nothing");
  NSString *sh = GWRunCommandExecutable(@"sh");
  PASS([sh hasPrefix:@"/"] && [[sh lastPathComponent] isEqualToString:@"sh"],
       "a bare name is found on PATH");
  PASS(GWRunCommandExecutable(@"no-such-program-t039") == nil, "an unknown name finds nothing");
  PASS_EQUAL(GWRunCommandExecutable(@"/bin/sh"), @"/bin/sh", "a path is taken as it is");
  END_SET("S-DESK-048 the command line")

  [pool release];
  return 0;
}
