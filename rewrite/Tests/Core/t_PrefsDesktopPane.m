/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The part of the Desktop pane (S-PREF-107) that exists as described
 * settings: the "Dock" group's Position and Magnification (there is no
 * Single Click Launch switch), which are the same records the Dock's separator menu
 * writes.  The Background tab, Omnipresent, Show Dock, Style and the size
 * setting have no record yet. */

#import "GWPreferencesDescriptions.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

int main(void)
{
  @autoreleasepool {
    START_SET("S-PREF-107 Q-C-0237 the Desktop pane's described settings")
    NSArray *desktop = [GWPreferencesDescriptions descriptionsForPane:@"Desktop"];
    NSArray *keys = [desktop valueForKey:@"key"];
    PASS([[GWPreferencesDescriptions paneNames] containsObject:@"Desktop"],
         "Desktop is a pane of the preferences window");
    PASS([keys containsObject:@"dockposition"] && [keys containsObject:@"dockmagnification"],
         "the pane describes the Dock position and magnification");
    /* Items open on a double click, Dock tiles on one: nothing to choose. */
    PASS(![keys containsObject:@"singleclicklaunch"] &&
             [GWPreferencesDescriptions descriptionForKey:@"singleclicklaunch"] == nil,
         "there is no Single Click Launch switch");
    GWSettingDescription *position = [GWPreferencesDescriptions descriptionForKey:@"dockposition"];
    GWSettingDescription *magnify =
        [GWPreferencesDescriptions descriptionForKey:@"dockmagnification"];
    PASS([position.group isEqual:@"Dock"] && [magnify.group isEqual:@"Dock"],
         "the Dock settings sit in a group titled Dock");
    PASS([position.choiceTitles isEqual:(@[ @"Left", @"Right", @"Bottom" ])],
         "Position offers Left, Right and Bottom");
    for (NSString *key in @[ @"hidedock", @"dockstyle", @"docklargesize" ]) {
      PASS([keys containsObject:key] &&
               [[GWPreferencesDescriptions descriptionForKey:key].group isEqual:@"Dock"],
           "the Dock group describes %s", [key UTF8String]);
    }
    GWSettingDescription *show = [GWPreferencesDescriptions descriptionForKey:@"hidedock"];
    PASS(show.type == GWSettingBool && show.storage == GWSettingStoredInverted &&
             [show.defaultValue isEqual:@YES],
         "Show Dock is the opposite of hidedock and on by default");
    GWSettingDescription *style = [GWPreferencesDescriptions descriptionForKey:@"dockstyle"];
    PASS(style.type == GWSettingChoice && [style.choiceTitles count] >= 2 &&
             [[style.choiceTitles objectAtIndex:0] isEqual:@"Classic"] &&
             [[style.choiceTitles objectAtIndex:1] isEqual:@"Modern"],
         "Style offers Classic and Modern under the stored codes");
    GWSettingDescription *size = [GWPreferencesDescriptions descriptionForKey:@"docklargesize"];
    PASS(size.type == GWSettingInteger && size.minimum == 32 && size.maximum == 128 &&
             [size.defaultValue isEqual:@96],
         "the size is the large icon edge, 32 to 128, 96 by default");
    NSArray *standard = @[ @32, @48, @64, @96, @128 ];
    PASS([size.stops isEqual:standard],
         "chosen from the standard sizes 32 to 128, not continuously");
    END_SET("S-PREF-107 Q-C-0237 the Desktop pane's described settings")
  }
  return 0;
}
