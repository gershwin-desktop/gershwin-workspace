/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNTwoLineTitle.m - a name too wide for its icon goes on two lines,
 * broken after a space or a hyphen where one fits, and only the second line
 * is shortened, in its middle, when even two lines are not enough. */

#import "FSNFunctions.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

static NSDictionary *attrs;

static CGFloat wide(NSString *s)
{
  return [s sizeWithAttributes:attrs].width;
}

static BOOL linesFit(NSArray *lines, CGFloat width)
{
  NSUInteger i;

  for (i = 0; i < [lines count]; i++) {
    if (wide([lines objectAtIndex:i]) > width) {
      return NO;
    }
  }
  return YES;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSArray *lines;
  NSString *joined;
  NSArray *expected;
  CGFloat width;

  [NSApplication sharedApplication];
  attrs = [NSDictionary dictionaryWithObject:[NSFont systemFontOfSize:12]
                                      forKey:NSFontAttributeName];

  lines = FSNTwoLineTitle(@"Notes", attrs, wide(@"Notes") + 1);
  PASS([lines isEqual:[NSArray arrayWithObject:@"Notes"]], "a name that fits stays on one line");

  width = wide(@"System Pref");
  lines = FSNTwoLineTitle(@"System Preferences", attrs, width);
  expected = [NSArray arrayWithObjects:@"System", @"Preferences", nil];
  PASS([lines isEqual:expected], "two words go on a line each, the space between them dropped");

  width = wide(@"shared-mime-in");
  lines = FSNTwoLineTitle(@"shared-mime-info-spec", attrs, width);
  expected = [NSArray arrayWithObjects:@"shared-mime-", @"info-spec", nil];
  PASS([lines isEqual:expected], "a hyphenated name breaks after the last hyphen that fits");

  width = wide(@"abcdefgh");
  lines = FSNTwoLineTitle(@"abcdefghijklmnop", attrs, width);
  joined = [lines componentsJoinedByString:@""];
  PASS([lines count] == 2 && [joined isEqualToString:@"abcdefghijklmnop"] && linesFit(lines, width),
       "a name with nowhere to break is broken where the first line is full");

  width = wide(@"Quarterly ");
  lines = FSNTwoLineTitle(@"Quarterly report of the northern region.pdf", attrs, width);
  PASS([lines count] == 2 && [[lines objectAtIndex:0] isEqualToString:@"Quarterly"],
       "the first line is kept whole");
  PASS([[lines objectAtIndex:1] hasSuffix:@".pdf"] &&
           [[lines objectAtIndex:1] rangeOfString:@"…"].length == 1,
       "a second line still too long is shortened in its middle and keeps the extension (%s)",
       [[lines lastObject] UTF8String]);
  PASS(linesFit(lines, width), "both lines fit the width");

  [arp release];
  return 0;
}
