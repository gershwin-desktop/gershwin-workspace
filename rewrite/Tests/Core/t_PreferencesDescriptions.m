/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Settings described as data (Search.md 3.2, 3.3): read corrections are
 * never written back, writes happen on change, stored forms. */

#import "CoreTestSupport.h"
#import "GWPreferencesDescriptions.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

int main(void)
{
  @autoreleasepool {
    /* Writes land in this tool's own domain, which is removed at the end. */
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSString *domain = [[NSProcessInfo processInfo] processName];
    [defaults removePersistentDomainForName:domain];

    START_SET("table")
    PASS([[[GWPreferencesDescriptions paneNames] firstObject] isEqual:@"Editor"] &&
             [[[GWPreferencesDescriptions paneNames] lastObject] isEqual:@"Sharing"] &&
             [[GWPreferencesDescriptions paneNames] count] == 11,
         "S-PREF-002 eleven panes from Editor to Sharing")
    for (GWSettingDescription *d in [GWPreferencesDescriptions allDescriptions]) {
      PASS([[GWPreferencesDescriptions paneNames] containsObject:d.pane],
           "S-PREF-204 %s belongs to a listed pane", [d.key UTF8String])
    }
    END_SET("table")

    START_SET("reading")
    GWSettingDescription *history = [GWPreferencesDescriptions descriptionForKey:@"history_cache"];
    PASS([[GWPreferencesDescriptions valueOf:history in:defaults] isEqual:@20],
         "an absent key reads as its default")
    [defaults setObject:@2 forKey:@"history_cache"];
    PASS([[GWPreferencesDescriptions valueOf:history in:defaults] isEqual:@20],
         "S-PREF-109 a value under 4 reads as 20")
    PASS([[defaults objectForKey:@"history_cache"] isEqual:@2],
         "S-PREF-202 the correction is not written back")
    GWSettingDescription *delay =
        [GWPreferencesDescriptions descriptionForKey:@"SpringLoadedFoldersDelay"];
    [defaults setObject:@"9.5" forKey:@"SpringLoadedFoldersDelay"];
    PASS([[GWPreferencesDescriptions valueOf:delay in:defaults] doubleValue] == 2.0,
         "S-PREF-105 the delay is clamped to 2.0")
    END_SET("reading")

    START_SET("writing")
    GWSettingDescription *delay =
        [GWPreferencesDescriptions descriptionForKey:@"SpringLoadedFoldersDelay"];
    [GWPreferencesDescriptions setValue:@0.75 of:delay in:defaults];
    PASS([[defaults objectForKey:@"SpringLoadedFoldersDelay"] isEqual:@"0.75"],
         "S-PREF-105 the delay is stored in dot-decimal")
    GWSettingDescription *status = [GWPreferencesDescriptions descriptionForKey:@"fopstatusnotshown"];
    [GWPreferencesDescriptions setValue:@YES of:status in:defaults];
    PASS([[defaults objectForKey:@"fopstatusnotshown"] boolValue] == NO,
         "S-PREF-108 the status window switch is stored inverted")
    GWSettingDescription *program = [GWPreferencesDescriptions descriptionForKey:@"defxterm"];
    PASS(![GWPreferencesDescriptions setValue:@"my term" of:program in:defaults],
         "S-PREF-101 a program name with a space is refused")
    GWSettingDescription *args = [GWPreferencesDescriptions descriptionForKey:@"defaultxtermargs"];
    PASS(![GWPreferencesDescriptions setValue:@"   " of:args in:defaults] &&
             [GWPreferencesDescriptions setValue:@"" of:args in:defaults],
         "S-PREF-101 arguments may be empty but not only spaces")
    GWSettingDescription *width = [GWPreferencesDescriptions descriptionForKey:@"browserColsWidth"];
    [GWPreferencesDescriptions setValue:@500 of:width in:defaults];
    PASS([[defaults objectForKey:@"browserColsWidth"] isEqual:@"362"],
         "S-PREF-102 the column width is clamped and kept as text")
    END_SET("writing")

    [defaults removePersistentDomainForName:domain];
  }
  return 0;
}
