/* SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 *
 * The word index every text-bearing extractor hands to mdextractor:
 * a counted set of the words worth searching for plus the total word
 * count, under the "wset" and "wcount" keys mdextractor stores.
 * Each extractor is a separate bundle, so this is header-only.
 */

#ifndef EXTRACTOR_WORDS_H
#define EXTRACTOR_WORDS_H

#include <string.h>
#include <Foundation/Foundation.h>

/* Shorter words are too common to search for, longer ones are noise. */
#define EXTRACTOR_WORD_MIN 4
#define EXTRACTOR_WORD_MAX 39

/* The largest file an extractor reads whole into memory. */
#define EXTRACTOR_MAX_FILE_SIZE 600000

/* Whether mdextractor could read the file's first bytes, its test data,
 * and the file is small enough to read whole. */
static inline BOOL ExtractorCanReadWhole(NSData *testdata, NSDictionary *attributes)
{
  return (testdata != nil) && ([attributes fileSize] < EXTRACTOR_MAX_FILE_SIZE);
}

/* Text never holds a NUL byte; binary data almost always does early on. */
static inline BOOL ExtractorTestDataIsText(NSData *testdata)
{
  return memchr([testdata bytes], 0, [testdata length]) == NULL;
}

/* Everything that is not part of a word. */
static inline NSCharacterSet *ExtractorWordSeparators(void)
{
  static NSCharacterSet *separators = nil;

  if (separators == nil) {
    NSMutableCharacterSet *set = [NSMutableCharacterSet new];

    [set formUnionWithCharacterSet: [NSCharacterSet controlCharacterSet]];
    [set formUnionWithCharacterSet: [NSCharacterSet illegalCharacterSet]];
    [set formUnionWithCharacterSet: [NSCharacterSet punctuationCharacterSet]];
    [set formUnionWithCharacterSet: [NSCharacterSet symbolCharacterSet]];
    [set formUnionWithCharacterSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    [set formUnionWithCharacterSet: [NSCharacterSet decimalDigitCharacterSet]];
    [set formUnionWithCharacterSet:
           [NSCharacterSet characterSetWithCharactersInString: @"+-=<>&@$*%#\"\'^`|~_/\\"]];
    separators = [set copy];
    [set release];
  }

  return separators;
}

/* The words from the scanner's location to its end. */
static inline NSDictionary *ExtractorWordsFromScanner(NSScanner *scanner)
{
  NSCharacterSet *separators = ExtractorWordSeparators();
  SEL scanSel = @selector(scanUpToCharactersFromSet:intoString:);
  BOOL (*scanImp)(id, SEL, NSCharacterSet *, NSString **)
    = (BOOL (*)(id, SEL, NSCharacterSet *, NSString **))[scanner methodForSelector: scanSel];
  NSCountedSet *wordset = [NSCountedSet set];
  unsigned long wcount = 0;
  NSString *word;

  [scanner setCharactersToBeSkipped: separators];

  while ([scanner isAtEnd] == NO) {
    if (scanImp(scanner, scanSel, separators, &word)) {
      NSUInteger wl = [word length];

      if ((wl >= EXTRACTOR_WORD_MIN) && (wl <= EXTRACTOR_WORD_MAX)) {
        [wordset addObject: word];
      }
      wcount++;
    }
  }

  return [NSDictionary dictionaryWithObjectsAndKeys:
                         wordset, @"wset",
                       [NSNumber numberWithUnsignedLong: wcount], @"wcount", nil];
}

static inline NSDictionary *ExtractorWordsFromString(NSString *text)
{
  return ExtractorWordsFromScanner([NSScanner scannerWithString: text]);
}

#endif // EXTRACTOR_WORDS_H
