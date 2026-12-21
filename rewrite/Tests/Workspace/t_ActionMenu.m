/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The toolbar's Action menu has the same commands in the same order for
 * every selection, titled by what is selected, and shows no shortcuts
 * (S-VIEW-311).  What each command is enabled for is the window's rule and
 * is read by Tests/Contract/Viewers; the pop-up on the press is a pointer
 * behavior of the live window. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWCommandTable.h"
#import "Testing.h"

/* One line per item, "-" for a separator, "*" after a title that has a
 * key equivalent. */
static NSString *Render(NSMenu *menu)
{
  NSMutableString *out = [NSMutableString string];
  for (NSMenuItem *item in [menu itemArray]) {
    if ([item isSeparatorItem]) {
      [out appendString:@"-\n"];
      continue;
    }
    [out appendFormat:@"%@%@\n", [item title], [[item keyEquivalent] length] > 0 ? @"*" : @""];
  }
  return out;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("the toolbar's Action menu")
  PASS(StartApplicationServer(), "an application can be created");
  NSString *tail = @"-\n"
                   @"Move to Trash\n"
                   @"-\n"
                   @"Get Info\n";
  NSString *rest = @"Duplicate\n"
                   @"Make Alias\n"
                   @"Look Inside\n"
                   @"-\n"
                   @"Copy\n"
                   @"-\n"
                   @"Clean Up\n"
                   @"Show View Options\n";
  NSString *head = @"New Folder\nOpen\n";
  NSString *none = [NSString stringWithFormat:@"%@%@Compress\n%@", head, tail, rest];
  NSString *one = [NSString stringWithFormat:@"%@%@Compress %Ca.txt%C\n%@", head, tail,
                                             (unichar)0x201C, (unichar)0x201D, rest];
  NSString *four = [NSString stringWithFormat:@"%@%@Compress 4 Items\n%@", head, tail, rest];
  NSString *shown0 = Render([GWCommandTable actionMenuForSelectionCount:0 firstName:nil]);
  NSString *shown1 = Render([GWCommandTable actionMenuForSelectionCount:1 firstName:@"a.txt"]);
  NSString *shown4 = Render([GWCommandTable actionMenuForSelectionCount:4 firstName:@"a.txt"]);
  PASS([shown0 isEqual:none], "nothing selected: the fixed list, Compress without a name");
  PASS([shown1 isEqual:one], "one item: Compress names it, in curly quotes");
  PASS([shown4 isEqual:four], "several items: Compress counts them");
  END_SET("the toolbar's Action menu")
  [pool release];
  return 0;
}
