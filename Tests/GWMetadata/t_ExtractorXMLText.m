/* SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 *
 * t_ExtractorXMLText - the XML, AbiWord and OpenDocument extractors index
 * the text of a document without its markup.
 */

#import <Foundation/Foundation.h>
#import <GNUstepBase/GSXML.h>
#import "Testing.h"
#include "gmds/mdextractor/Extractors/ExtractorXMLText.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *xml = @"<?xml version=\"1.0\"?><doc kind=\"letter\">Dear <b>reader</b>,"
                  @" thanks.</doc>";
  GSXMLParser *parser = [GSXMLParser parserWithData:
                                       [xml dataUsingEncoding: NSUTF8StringEncoding]];
  GSXMLDocument *text;
  NSDictionary *words;
  NSCountedSet *wset;

  PASS([parser parse], "the document parses");
  text = [[parser document] xsltTransform: ExtractorTextStylesheet()];
  PASS(text != nil, "the text stylesheet transforms it");
  words = ExtractorWordsOfText(text);
  wset = [words objectForKey: @"wset"];
  PASS([wset containsObject: @"Dear"] && [wset containsObject: @"reader"]
       && [wset containsObject: @"thanks"], "the words of the text are indexed");
  PASS([wset containsObject: @"letter"] == NO && [wset containsObject: @"kind"] == NO,
       "but not the markup");
  PASS([[words objectForKey: @"wcount"] intValue] == 3, "and counted");
  PASS(ExtractorTextStylesheet() == ExtractorTextStylesheet(), "the stylesheet is parsed once");

  [pool release];
  return 0;
}
