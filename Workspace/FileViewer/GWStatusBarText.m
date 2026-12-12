/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWStatusBarText.h"

NSString *GWStatusBarText(NSUInteger items, NSUInteger selected, NSString *available)
{
  NSString *count;

  if (selected > 0) {
    count = [NSString stringWithFormat:NSLocalizedString(@"%lu of %lu selected", @""),
                                       (unsigned long)selected, (unsigned long)items];
  }
  else if (items == 1) {
    count = NSLocalizedString(@"1 item", @"");
  }
  else {
    count = [NSString stringWithFormat:NSLocalizedString(@"%lu items", @""), (unsigned long)items];
  }
  if (available == nil) {
    return count;
  }
  return [NSString stringWithFormat:NSLocalizedString(@"%@, %@ available", @""), count, available];
}
