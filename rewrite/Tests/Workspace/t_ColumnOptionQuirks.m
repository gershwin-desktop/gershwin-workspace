/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Quirk cards about the column view options: Q-A-0207 (one global set in
 * the defaults, named by what the options mean) and Q-A-0209 (text size held
 * to 10-16, 12 when never set). */

#import "GWViewOptionsPanel.h"
#import <GWCore/GWSort.h>
#import "Testing.h"

/* Defaults the test sets are volatile: they stay in the argument domain and
 * are never written to the user's own file. */
static void SetArguments(NSDictionary *values)
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  [defaults removeVolatileDomainForName:NSArgumentDomain];
  [defaults setVolatileDomain:values forName:NSArgumentDomain];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Q-A-0209 column text size clamped to 10-16, default 12")
  SetArguments(@{});
  PASS([[GWColumnViewOptions() objectForKey:@"textSize"] doubleValue] == 12,
       "never set, the text size is 12")
  SetArguments(@{ @"GWColumnViewTextSize" : @8 });
  PASS([[GWColumnViewOptions() objectForKey:@"textSize"] doubleValue] == 10, "below 10 reads as 10")
  SetArguments(@{ @"GWColumnViewTextSize" : @40 });
  PASS([[GWColumnViewOptions() objectForKey:@"textSize"] doubleValue] == 16, "above 16 reads as 16")
  SetArguments(@{ @"GWColumnViewTextSize" : @14 });
  PASS([[GWColumnViewOptions() objectForKey:@"textSize"] doubleValue] == 14, "14 stays 14")
  END_SET("Q-A-0209 column text size clamped to 10-16, default 12")

  START_SET("Q-A-0207 column view options: one global set in defaults")
  SetArguments(@{});
  NSDictionary *plain = GWColumnViewOptions();
  PASS([[plain objectForKey:@"showsIcons"] boolValue] &&
           [[plain objectForKey:@"showsIconPreview"] boolValue] &&
           [[plain objectForKey:@"showsPreviewColumn"] boolValue],
       "icons, icon preview and the preview column are on when never set")
  PASS([[plain objectForKey:@"sortKey"] integerValue] == GWSortByName, "the order is by name")
  PASS_EQUAL([plain objectForKey:@"arrangement"], @"dnam",
             "S-VIEW-211 and Arrange by shows Name, not None")
  /* Each option has its own key; the Finder's own names for two of them are
   * swapped, so the keys here say what they mean. */
  SetArguments(@{
    @"GWColumnViewShowIcons" : @NO,
    @"GWColumnViewShowPreviewColumn" : @YES,
    @"GWColumnViewShowIconPreview" : @NO,
    @"GWColumnViewArrangeBy" : @"phys"
  });
  NSDictionary *set = GWColumnViewOptions();
  PASS(![[set objectForKey:@"showsIcons"] boolValue] &&
           ![[set objectForKey:@"showsIconPreview"] boolValue] &&
           [[set objectForKey:@"showsPreviewColumn"] boolValue] &&
           [[set objectForKey:@"sortKey"] integerValue] == GWSortBySize,
       "every option is read from the key that names it")
  SetArguments(@{ @"GWColumnViewShowIcons" : @NO });
  PASS(![[GWColumnViewOptions() objectForKey:@"showsIcons"] boolValue] &&
           [[GWColumnViewOptions() objectForKey:@"showsPreviewColumn"] boolValue],
       "one key set leaves the other options at their defaults")
  END_SET("Q-A-0207 column view options: one global set in defaults")

  START_SET("Q-A-0208 S-VIEW-209 a setter writes only its own typed key, once, only on change")
  SetArguments(@{});
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  [defaults removeObjectForKey:@"GWColumnViewTextSize"];
  [defaults removeObjectForKey:@"GWColumnViewShowIcons"];
  __block int notices = 0;
  id token = [[NSNotificationCenter defaultCenter]
      addObserverForName:GWColumnViewOptionsDidChangeNotification
                  object:nil
                   queue:nil
              usingBlock:^(NSNotification *note) {
                notices++;
              }];
  GWSetColumnViewDefault(@"GWColumnViewTextSize", @14);
  PASS(notices == 1 && [[defaults objectForKey:@"GWColumnViewTextSize"] isEqual:@14],
       "a change is written typed and announced once")
  PASS([defaults objectForKey:@"GWColumnViewShowIcons"] == nil, "no other key is written")
  GWSetColumnViewDefault(@"GWColumnViewTextSize", @14);
  PASS(notices == 1, "the same value again announces nothing")
  [defaults removeObjectForKey:@"GWColumnViewTextSize"];
  [[NSNotificationCenter defaultCenter] removeObserver:token];
  END_SET("Q-A-0208 S-VIEW-209 a setter writes only its own typed key, once, only on change")

  START_SET("S-VIEW-209 S-VIEW-211 column width and Arrange By codes")
  SetArguments(@{});
  PASS([[GWColumnViewOptions() objectForKey:@"columnWidth"] doubleValue] == 205,
       "columns are 205 wide when never set")
  SetArguments(@{ @"GWColumnViewWidth" : @260 });
  PASS([[GWColumnViewOptions() objectForKey:@"columnWidth"] doubleValue] == 260,
       "the width is read from its own key")
  NSDictionary *codes = @{
    @"dnam" : @(GWSortByName),
    @"modd" : @(GWSortByDateModified),
    @"ascd" : @(GWSortByDateCreated),
    @"phys" : @(GWSortBySize),
    @"kipl" : @(GWSortByKind),
    @"labl" : @(GWSortByLabel)
  };
  for (NSString *code in codes) {
    SetArguments(@{ @"GWColumnViewArrangeBy" : code });
    PASS([[GWColumnViewOptions() objectForKey:@"sortKey"] isEqual:[codes objectForKey:code]],
         "%s arranges as its sort key", [code UTF8String])
  }
  SetArguments(@{ @"GWColumnViewArrangeBy" : @"none" });
  PASS([[GWColumnViewOptions() objectForKey:@"sortKey"] integerValue] == GWSortByName,
       "none falls back to name order")
  END_SET("S-VIEW-209 S-VIEW-211 column width and Arrange By codes")

  SetArguments(@{});
  [pool release];
  return 0;
}
