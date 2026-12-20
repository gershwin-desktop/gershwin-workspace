/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The part of the Desktop pane (S-PREF-107) that exists as described
 * settings: Single Click Launch, and the "Dock" group's Position and
 * Magnification, which are the same records the Dock's separator menu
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
    PASS([keys containsObject:@"singleclicklaunch"] && [keys containsObject:@"dockposition"] &&
             [keys containsObject:@"dockmagnification"],
         "the pane describes Single Click Launch, the Dock position and magnification");
    GWSettingDescription *launch =
        [GWPreferencesDescriptions descriptionForKey:@"singleclicklaunch"];
    PASS(launch.type == GWSettingBool && [launch.defaultValue isEqual:@NO] && launch.group == nil,
         "Single Click Launch is a switch, off by default, outside the Dock group");
    GWSettingDescription *position = [GWPreferencesDescriptions descriptionForKey:@"dockposition"];
    GWSettingDescription *magnify =
        [GWPreferencesDescriptions descriptionForKey:@"dockmagnification"];
    PASS([position.group isEqual:@"Dock"] && [magnify.group isEqual:@"Dock"],
         "the Dock settings sit in a group titled Dock");
    PASS([position.choiceTitles isEqual:(@[ @"Left", @"Right", @"Bottom" ])],
         "Position offers Left, Right and Bottom");
    END_SET("S-PREF-107 Q-C-0237 the Desktop pane's described settings")
  }
  return 0;
}
