/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_FSNTextCellMeasuresOnce - a label that may wrap measures its name once
 * when it is set, and laying it out reuses that measure: measuring lays the
 * text out, and an icon view builds a label for every item it shows. */

#import "FSNTextCell.h"
#import "Testing.h"
#import <AppKit/AppKit.h>
#import <objc/runtime.h>

static NSUInteger measures = 0;

@implementation NSString (CountedMeasure)
- (NSSize)countedSizeWithAttributes:(NSDictionary *)attributes
{
  measures++;
  return [self countedSizeWithAttributes:attributes];
}
@end

static void swapMeasure(void)
{
  method_exchangeImplementations(
      class_getInstanceMethod([NSString class], @selector(sizeWithAttributes:)),
      class_getInstanceMethod([NSString class], @selector(countedSizeWithAttributes:)));
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  FSNTextCell *cell;
  NSArray *lines;

  [NSApplication sharedApplication];
  cell = [[FSNTextCell new] autorelease];
  [cell setFont:[NSFont systemFontOfSize:12]];
  [cell setWrapsTitle:YES];

  swapMeasure();
  [cell setStringValue:@"Notes"];
  lines = [cell titleLinesForWidth:200];
  swapMeasure();
  PASS([lines isEqual:[NSArray arrayWithObject:@"Notes"]], "a name that fits stays on one line");
  PASS(measures == 1, "the name is measured once (%lu)", (unsigned long)measures);

  /* An icon sets its label's font, then its name, then asks how wide it
   * is; the font alone is not worth measuring the old title for. */
  measures = 0;
  cell = [[FSNTextCell new] autorelease];
  swapMeasure();
  [cell setFont:[NSFont systemFontOfSize:12]];
  [cell setStringValue:@"Notes"];
  [cell uncutTitleLenght];
  swapMeasure();
  PASS(measures == 1, "a label given a font and a name is measured once (%lu)",
       (unsigned long)measures);
  [cell setWrapsTitle:YES];

  measures = 0;
  [cell setStringValue:@"A rather long name for an icon"];
  swapMeasure();
  lines = [cell titleLinesForWidth:60];
  swapMeasure();
  PASS([lines count] == 2, "a name too wide still goes on two lines");

  [arp release];
  return 0;
}
