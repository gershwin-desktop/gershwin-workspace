/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Q-B-0025: percent escapes in a file URI are the exact bytes of the
 * name, which need not be UTF-8, so no name is changed or lost. */

#import "GWServices.h"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Q-B-0025 file URIs are decoded byte for byte")
  {
    NSString *latin = GWPathFromFileURI(@"file:///tmp/caf%E9", nil);
    NSString *first = GWPathFromFileURI(@"file:///tmp/x%80", nil);
    NSString *second = GWPathFromFileURI(@"file:///tmp/x%81", nil);

    PASS_EQUAL(GWPathFromFileURI(@"file:///tmp/caf%C3%A9", nil),
               ([NSString stringWithFormat:@"/tmp/caf%C", (unichar)0xE9]),
               "valid UTF-8 bytes give that text");
    PASS(latin != nil && [latin hasPrefix:@"/tmp/caf"] && [latin length] == 9,
         "a lone byte that is not UTF-8 still gives one character, not nothing");
    PASS(first != nil && second != nil && ![first isEqual:second],
         "different invalid bytes give different names, so no two files merge");
    PASS_EQUAL(GWPathFromFileURI(@"file:///tmp/a%2Fb", nil), @"/tmp/a/b",
               "an escaped slash is one byte like any other");
    PASS_EQUAL(GWPathFromFileURI(@"file:///tmp/100%", nil), @"/tmp/100%",
               "a percent sign without two hex digits stays as it is");
    PASS_EQUAL(GWPathFromFileURI(@"file:///tmp/a%zzb", nil), @"/tmp/a%zzb",
               "so does one followed by other characters");
    PASS_EQUAL(GWPathFromFileURI(@"file://localhost/tmp/a%20b", nil), @"/tmp/a b",
               "an optional host part is dropped before decoding");
  }
  END_SET("Q-B-0025 file URIs are decoded byte for byte")

  [pool release];
  return 0;
}
