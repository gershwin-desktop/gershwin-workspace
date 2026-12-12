/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_HtmlExtractorMeta - the HTML extractor indexes a page's description,
 * keywords and author from its <meta> tags, and a <meta> tag written the
 * HTML way, ending in ">" rather than "/>", does not swallow the text of
 * the page after it. */

#include "HtmlExtractor.m"
#import "Testing.h"

static NSString *text;

static NSDictionary *stripped(NSString *html)
{
  NSMutableString *out = [NSMutableString string];
  NSMutableDictionary *meta = [NSMutableDictionary dictionary];

  strip([html UTF8String], out, meta);
  text = out;
  return meta;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSDictionary *meta;
  NSString *keywords = [[NSArray arrayWithObjects:@"sea", @"coast", @"cliffs", nil] description];
  NSString *authors = [[NSArray arrayWithObject:@"Ann Lee"] description];

  meta = stripped(@"<html><head><title>Coast</title>"
                  @"<meta name=\"description\" content=\"Views of the sea\">"
                  @"<meta name=\"keywords\" content=\"sea, coast ,, cliffs\">"
                  @"<meta name=\"author\" content=\"Ann Lee\">"
                  @"</head><body><p>Waves break on the rocks below the path.</p>"
                  @"</body></html>\n\n\n\n");
  PASS_EQUAL([meta objectForKey:@"GSMDItemTitle"], @"Coast", "the title is indexed");
  PASS_EQUAL([meta objectForKey:@"GSMDItemDescription"], @"Views of the sea",
             "the description is indexed");
  PASS_EQUAL([meta objectForKey:@"GSMDItemKeywords"], keywords,
             "the keywords are indexed one by one");
  PASS_EQUAL([meta objectForKey:@"GSMDItemAuthors"], authors, "the author is indexed");
  PASS([text rangeOfString:@"Waves break on the rocks"].location != NSNotFound,
       "the text after a tag ending in > is kept");

  meta = stripped(@"<html><head><META NAME='Description' CONTENT='Quiet &amp; calm'/>"
                  @"<meta http-equiv=\"refresh\" content=\"5\"/>"
                  @"</head><body>Still water here. Salt &amp; pepper.</body></html>\n\n\n\n");
  PASS_EQUAL([meta objectForKey:@"GSMDItemDescription"], @"Quiet & calm",
             "upper case, single quotes and entities are read");
  PASS([meta count] == 1, "a tag that names no indexed field adds nothing");
  PASS([text rangeOfString:@"Still water here"].location != NSNotFound,
       "the text after self-closing tags is kept");
  PASS([text rangeOfString:@"Salt & pepper"].location != NSNotFound,
       "entities in the text are read");

  [arp release];
  return 0;
}
