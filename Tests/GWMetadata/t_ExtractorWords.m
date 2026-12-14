/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_ExtractorWords - the word index the extractor bundles hand to
 * mdextractor: which words are kept for searching and how many words a
 * text has. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#include "gmds/mdextractor/Extractors/ExtractorWords.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSDictionary *words;
  NSCountedSet *wset;
  NSString *longest = [@"" stringByPaddingToLength: EXTRACTOR_WORD_MAX
                                        withString: @"x"
                                   startingAtIndex: 0];
  NSString *tooLong = [longest stringByAppendingString: @"x"];

  words = ExtractorWordsFromString(@"The quick brown fox, the QUICK fox!");
  wset = [words objectForKey: @"wset"];
  PASS([[words objectForKey: @"wcount"] unsignedLongValue] == 7, "every word is counted");
  PASS([wset countForObject: @"quick"] == 1 && [wset countForObject: @"QUICK"] == 1,
       "words are kept as written");
  PASS([wset countForObject: @"brown"] == 1, "a five-letter word is kept");
  PASS([wset member: @"The"] == nil && [wset member: @"fox"] == nil,
       "words shorter than four letters are counted but not kept");

  words = ExtractorWordsFromString(@"call 555-1234 or mail a+b@example/path_x");
  wset = [words objectForKey: @"wset"];
  PASS([wset member: @"mail"] != nil && [wset member: @"example"] != nil
         && [wset member: @"path"] != nil,
       "digits, symbols and punctuation separate words");
  PASS([[words objectForKey: @"wcount"] unsignedLongValue] == 8,
       "separators alone are not words");

  words = ExtractorWordsFromString([NSString stringWithFormat: @"%@ %@", longest, tooLong]);
  wset = [words objectForKey: @"wset"];
  PASS([wset member: longest] != nil && [wset member: tooLong] == nil,
       "words longer than the maximum are counted but not kept");

  words = ExtractorWordsFromString(@"");
  PASS([[words objectForKey: @"wset"] count] == 0
         && [[words objectForKey: @"wcount"] unsignedLongValue] == 0,
       "an empty text still yields a word index");

  {
    NSDictionary *small = [NSDictionary dictionaryWithObject: [NSNumber numberWithInt: 10]
                                                      forKey: NSFileSize];
    NSDictionary *large = [NSDictionary
      dictionaryWithObject: [NSNumber numberWithInt: EXTRACTOR_MAX_FILE_SIZE]
                    forKey: NSFileSize];
    NSData *text = [NSData dataWithBytes: "plain" length: 5];
    NSData *binary = [NSData dataWithBytes: "pl\0in" length: 5];

    PASS(ExtractorCanReadWhole(text, small), "a small file is read whole");
    PASS(ExtractorCanReadWhole(text, large) == NO, "a large file is not read whole");
    PASS(ExtractorCanReadWhole(nil, small) == NO, "an unreadable file is not read");
    PASS(ExtractorTestDataIsText(text), "bytes without a NUL are text");
    PASS(ExtractorTestDataIsText(binary) == NO, "a NUL marks binary data");
  }

  [pool release];
  return 0;
}
