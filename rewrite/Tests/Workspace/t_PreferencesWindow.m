/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Preferences window (Search.md section 3): one window with a place of
 * its own, and controls found by the setting they stand for. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWPreferencesWindow.h"
#import "Testing.h"
#import <GWCore/GWCore.h>
#import <objc/runtime.h>

static id FieldOf(id object, const char *name)
{
  Ivar ivar = class_getInstanceVariable([object class], name);
  return ivar != NULL ? object_getIvar(object, ivar) : nil;
}

int main(void)
{
  /* Nothing the window stores may reach the real home folder. */
  NSString *home = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gw-prefs-%d-%lu", getpid(),
                                                                (unsigned long)random()]];
  [[NSFileManager defaultManager] createDirectoryAtPath:home
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  setenv("HOME", [home fileSystemRepresentation], 1);
  setenv("GNUSTEP_USER_DEFAULTS_DIR",
         [[home stringByAppendingPathComponent:@"Defaults"] fileSystemRepresentation], 1);
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  if (!StartApplicationServer()) {
    printf("SKIP: no private X server\n");
    return 0;
  }
  GWPreferencesWindow *prefs = [GWPreferencesWindow sharedWindow];
  NSWindow *window = [prefs window];

  START_SET("S-PREF-001 one window with its own place")
  PASS([GWPreferencesWindow sharedWindow] == prefs, "a second request finds the same window");
  PASS_EQUAL([window title], @"Workspace Preferences", "the title");
  PASS_EQUAL([window frameAutosaveName], @"preferencesWin",
             "its place is kept under the window system's frame name");
  PASS(NSWidth([window contentRectForFrameRect:[window frame]]) == 396, "about 396 wide");
  [prefs showPane:@"Editor"];
  CGFloat editor = NSHeight([window frame]);
  [prefs showPane:@"Hidden Files"];
  CGFloat hidden = NSHeight([window frame]);
  PASS(editor != hidden, "the window is resized to the pane that shows");
  END_SET("S-PREF-001 one window with its own place")

  START_SET("S-PREF-003 controls are found by the setting they stand for")
  BOOL allKeyed = YES;
  BOOL allMapBack = YES;
  for (NSString *pane in [GWPreferencesDescriptions paneNames]) {
    [prefs showPane:pane];
    NSMutableSet *expected = [NSMutableSet set];
    for (GWSettingDescription *setting in [GWPreferencesDescriptions descriptionsForPane:pane]) {
      if (setting.type != GWSettingPathList) {
        [expected addObject:setting.key];
      }
    }
    NSDictionary *byKey = FieldOf(prefs, "_controlsByKey");
    if (![[NSSet setWithArray:[byKey allKeys]] isEqual:expected]) {
      allKeyed = NO;
      printf("pane %s: controls %s\n", [pane UTF8String], [[byKey description] UTF8String]);
    }
    NSMapTable *settings = FieldOf(prefs, "_settingsByControl");
    for (NSString *key in byKey) {
      GWSettingDescription *setting = [settings objectForKey:[byKey objectForKey:key]];
      if (![setting.key isEqual:key]) {
        allMapBack = NO;
      }
    }
  }
  PASS(allKeyed, "every pane holds one control per setting, filed under the setting's key");
  PASS(allMapBack, "and each control maps back to the setting it was made for");
  END_SET("S-PREF-003 controls are found by the setting they stand for")

  START_SET("S-PREF-003 dependent controls sit indented and disabled with their switch")
  [[NSUserDefaults standardUserDefaults] registerDefaults:@{@"SpringLoadedFolders" : @NO}];
  [prefs showPane:@"Spring-loading"];
  NSDictionary *byKey = FieldOf(prefs, "_controlsByKey");
  GWSettingDescription *dependent = nil;
  for (GWSettingDescription *setting in
       [GWPreferencesDescriptions descriptionsForPane:@"Spring-loading"]) {
    if ([setting.dependsOn isEqual:@"SpringLoadedFolders"] && [byKey objectForKey:setting.key]) {
      dependent = setting;
    }
  }
  NSControl *control = dependent != nil ? [byKey objectForKey:dependent.key] : nil;
  PASS(control != nil, "a setting depends on the spring-loading switch");
  PASS(![control isEnabled], "it is disabled while the switch is off");
  PASS(NSMinX([control frame]) >= 16 + 20, "it sits indented under the switch");
  [[NSUserDefaults standardUserDefaults] registerDefaults:@{@"SpringLoadedFolders" : @YES}];
  [prefs showPane:@"Spring-loading"];
  byKey = FieldOf(prefs, "_controlsByKey");
  PASS([(NSControl *)[byKey objectForKey:dependent.key] isEnabled], "and enabled when it is on");
  END_SET("S-PREF-003 dependent controls sit indented and disabled with their switch")

  [[NSFileManager defaultManager] removeItemAtPath:home error:NULL];
  [pool release];
  return 0;
}
