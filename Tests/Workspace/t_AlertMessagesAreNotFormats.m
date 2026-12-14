/* t_AlertMessagesAreNotFormats.m - no alert panel takes a message built
 * from names as its format: a "%" in a file name, a URL or an error made
 * the panel read arguments that were never passed, and crash.  The
 * message goes in as the argument of "%@" unless it is a literal.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import <Foundation/Foundation.h>
#import "Testing.h"

/* The arguments of the call whose "(" is at open, split at the commas of
 * its own level; strings and nested brackets are kept whole. */
static NSArray *argumentsAt(NSString *source, NSUInteger open)
{
  NSMutableArray *args = [NSMutableArray array];
  NSUInteger start = open + 1;
  NSUInteger depth = 0;
  BOOL inString = NO;
  NSUInteger i;

  for (i = open; i < [source length]; i++) {
    unichar c = [source characterAtIndex:i];

    if (inString) {
      if (c == '\\') {
        i++;
      } else if (c == '"') {
        inString = NO;
      }
    } else if (c == '"') {
      inString = YES;
    } else if (c == '(' || c == '[' || c == '{') {
      depth++;
    } else if (c == ')' || c == ']' || c == '}') {
      depth--;
      if (depth == 0) {
        [args addObject:[source substringWithRange:NSMakeRange(start, i - start)]];
        return args;
      }
    } else if (c == ',' && depth == 1) {
      [args addObject:[source substringWithRange:NSMakeRange(start, i - start)]];
      start = i + 1;
    }
  }
  return args;
}

/* A literal, or a literal looked up for its translation. */
static BOOL isLiteral(NSString *arg)
{
  NSString *a = [arg stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];

  if ([a hasPrefix:@"NSLocalizedString(@\""] || [a hasPrefix:@"_(@\""]) {
    return [a rangeOfString:@"stringWithFormat"].location == NSNotFound;
  }
  return [a hasPrefix:@"@\""];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSArray *functions = @[ @"NSRunAlertPanel(", @"NSRunCriticalAlertPanel(",
                          @"NSRunInformationalAlertPanel(" ];
  NSDirectoryEnumerator *en = [fm enumeratorAtPath:@"../.."];
  NSMutableArray *offenders = [NSMutableArray array];
  NSUInteger checked = 0;
  NSString *file;

  while ((file = [en nextObject]) != nil) {
    NSString *source;
    NSString *function;

    if ([file hasPrefix:@"Tests"] || [file hasPrefix:@".git"]
        || [[file pathExtension] isEqual:@"m"] == NO) {
      continue;
    }
    source = [NSString stringWithContentsOfFile:[@"../.." stringByAppendingPathComponent:file]
                                       encoding:NSUTF8StringEncoding
                                          error:NULL];
    for (function in functions) {
      NSRange r = NSMakeRange(0, [source length]);

      while ((r = [source rangeOfString:function options:0 range:r]).location != NSNotFound) {
        NSUInteger open = NSMaxRange(r) - 1;
        NSArray *args = argumentsAt(source, open);

        checked++;
        if ([args count] == 5 && isLiteral([args objectAtIndex:1]) == NO) {
          [offenders addObject:[NSString stringWithFormat:@"%@:%lu", file,
                                         (unsigned long)[[[source substringToIndex:open]
                                                            componentsSeparatedByString:@"\n"] count]]];
        }
        r = NSMakeRange(NSMaxRange(r), [source length] - NSMaxRange(r));
      }
    }
  }

  /* A sanity floor, well below the count, so merging alert sites stays free. */
  PASS(checked > 50, "the alert panels of the sources were found");
  PASS([offenders count] == 0, "no alert panel takes a built message as its format%s%s",
       [offenders count] ? ": " : "", [[offenders componentsJoinedByString:@" "] UTF8String]);

  [arp release];
  return 0;
}
