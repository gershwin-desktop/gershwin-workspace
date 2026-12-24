/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Settings described as data (Search.md 3.2, 3.3): read corrections are
 * never written back, writes happen on change, stored forms. */

#import "CoreTestSupport.h"
#import "GWPreferencesDescriptions.h"
#import "GWSettings.h"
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
             [[[GWPreferencesDescriptions paneNames] lastObject] isEqual:@"History"] &&
             [[GWPreferencesDescriptions paneNames] count] == 9,
         "S-PREF-002 nine panes from Editor to History")
    /* Column views keep their own width, as in the old application, which
     * leaves its column views alone whatever the setting says (S-PREF-102). */
    PASS(![[GWPreferencesDescriptions paneNames] containsObject:@"Browser"] &&
             [GWPreferencesDescriptions descriptionForKey:@"browserColsWidth"] == nil,
         "S-PREF-102 there is no Browser pane and no column width setting")
    /* Cloud Storage is turned on and off in the system's Sharing
     * preferences, which Workspace follows (S-PREF-111). */
    PASS(![[GWPreferencesDescriptions paneNames] containsObject:@"Sharing"],
         "S-PREF-111 there is no Sharing pane")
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
    PASS([GWPreferencesDescriptions descriptionForKey:@"fopstatusnotshown"] == nil,
         "S-PREF-108 there is no switch for the status window, which always shows")
    GWSettingDescription *program = [GWPreferencesDescriptions descriptionForKey:@"defxterm"];
    PASS(![GWPreferencesDescriptions setValue:@"my term" of:program in:defaults],
         "S-PREF-101 a program name with a space is refused")
    GWSettingDescription *args = [GWPreferencesDescriptions descriptionForKey:@"defaultxtermargs"];
    PASS(![GWPreferencesDescriptions setValue:@"   " of:args in:defaults] &&
             [GWPreferencesDescriptions setValue:@"" of:args in:defaults],
         "S-PREF-101 arguments may be empty but not only spaces")
    [GWPreferencesDescriptions setValue:@5 of:delay in:defaults];
    PASS([[defaults objectForKey:@"SpringLoadedFoldersDelay"] isKindOfClass:[NSString class]] &&
             [[defaults objectForKey:@"SpringLoadedFoldersDelay"] doubleValue] == 2,
         "S-PREF-105 the spring delay is clamped and kept as text")
    GWSettingDescription *size = [GWPreferencesDescriptions descriptionForKey:@"iconsize"];
    [GWPreferencesDescriptions setValue:@61 of:size in:defaults];
    PASS([[defaults objectForKey:@"iconsize"] isEqual:@60],
         "S-PREF-104 an icon size between two steps is stored on the nearer")
    [defaults setObject:@53 forKey:@"iconsize"];
    PASS([[GWPreferencesDescriptions valueOf:size in:defaults] isEqual:@52],
         "S-PREF-104 and a stored one between steps reads as the nearer step")
    END_SET("writing")

    START_SET("S-DESK-046 the notice follows a real change")
    GWSettingDescription *click =
        [GWPreferencesDescriptions descriptionForKey:@"FSNWrapsIconLabels"];
    /* Another domain may already hold a value: start from the opposite. */
    BOOL changed = ![defaults boolForKey:@"FSNWrapsIconLabels"];
    __block NSInteger notices = 0;
    __block id seen = nil;
    id token = [[NSNotificationCenter defaultCenter]
        addObserverForName:GWSettingsDidChangeNotification
                    object:nil
                     queue:nil
                usingBlock:^(NSNotification *note) {
                  notices++;
                  seen = [defaults objectForKey:@"FSNWrapsIconLabels"];
                }];
    [GWPreferencesDescriptions setValue:@(changed) of:click in:defaults];
    PASS(notices == 1 && [seen boolValue] == changed,
         "a change posts one notice, after the value is stored")
    [GWPreferencesDescriptions setValue:@(changed) of:click in:defaults];
    PASS(notices == 1, "setting the value it already has posts nothing")
    [GWPreferencesDescriptions setValue:@(!changed) of:click in:defaults];
    PASS(notices == 2 && [seen boolValue] != changed, "the next real change posts again")
    [[NSNotificationCenter defaultCenter] removeObserver:token];
    END_SET("S-DESK-046 the notice follows a real change")

    [defaults removePersistentDomainForName:domain];
  }
  return 0;
}
