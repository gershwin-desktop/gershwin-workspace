/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNTextCellCutsAtEnd.m - a name too long for its room is shortened in
 * the middle, so its end and extension stay; a kind, a comment or a
 * description reads from its start and is shortened at the end. */

#import "FSNTextCell.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

static CGFloat wide(FSNTextCell *cell, NSString *s)
{
  return [s sizeWithAttributes:[NSDictionary dictionaryWithObject:[cell font]
                                                           forKey:NSFontAttributeName]]
      .width;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  FSNTextCell *cell;
  NSString *cut;

  [NSApplication sharedApplication];
  cell = [[FSNTextCell alloc] init];

  cut = [cell cutTitle:@"Plain Text Document" toFitWidth:wide(cell, @"Plain Text Docu")];
  PASS([cut hasPrefix:@"Plain"] && [cut hasSuffix:@"ment"],
       "a name is shortened in the middle (%s)", [cut UTF8String]);

  PASS([cut rangeOfString:@"\u2026"].length == 1 && [cut rangeOfString:@"..."].length == 0,
       "the cut is marked with one ellipsis character, not three periods (%s)",
       [cut UTF8String]);

  [cell setCutsAtEnd:YES];
  cut = [cell cutTitle:@"Plain Text Document" toFitWidth:wide(cell, @"Plain Text Docu")];
  PASS([cut hasPrefix:@"Plain Text"] && [cut hasSuffix:@"ment"] == NO &&
           wide(cell, cut) <= wide(cell, @"Plain Text Docu"),
       "other text keeps its start and is shortened at the end (%s)", [cut UTF8String]);
  cut = [cell cutTitle:@"Plain Text Document" toFitWidth:1];
  PASS([cut isEqualToString:@"\u2026"], "text with no room left at all is only the ellipsis (%s)",
       [cut UTF8String]);

  [cell release];
  [arp release];
  return 0;
}
