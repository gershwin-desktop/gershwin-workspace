/* SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 *
 * The text of an XML document without its markup, for the extractors
 * whose documents are XML. Each extractor is a separate bundle, so this
 * is header-only like ExtractorWords.h.
 */

#ifndef EXTRACTOR_XML_TEXT_H
#define EXTRACTOR_XML_TEXT_H

#include <Foundation/Foundation.h>
#include <GNUstepBase/GSXML.h>
#include "ExtractorWords.h"

/* An XSLT stylesheet that keeps only the text nodes of a document.
   It never changes, so it is parsed once per bundle. */
static inline GSXMLDocument *ExtractorTextStylesheet(void)
{
  static GSXMLDocument *stylesheet = nil;

  if (stylesheet == nil) {
    NSString *style = @"<xsl:stylesheet xmlns:xsl=\"http://www.w3.org/1999/XSL/Transform\""
                      @" version=\"1.0\"><xsl:output method=\"text\"/></xsl:stylesheet>";
    GSXMLParser *parser =
      [GSXMLParser parserWithData: [style dataUsingEncoding: NSUTF8StringEncoding]];

    if ([parser parse]) {
      stylesheet = [[parser document] retain];
    }
  }

  return stylesheet;
}

/* The words of a document transformed by ExtractorTextStylesheet, or nil
   when it has no text. The transformed document still describes itself
   with an XML declaration, which is not part of the text. */
static inline NSDictionary *ExtractorWordsOfText(GSXMLDocument *text)
{
  NSString *contents = [text description];
  NSScanner *scanner;

  if ([contents length] == 0) {
    return nil;
  }

  scanner = [NSScanner scannerWithString: contents];
  if ([scanner scanString: @"<?xml" intoString: NULL]
      && [scanner scanUpToString: @"?>" intoString: NULL]) {
    [scanner scanString: @"?>" intoString: NULL];
  }

  return ExtractorWordsFromScanner(scanner);
}

#endif /* EXTRACTOR_XML_TEXT_H */
