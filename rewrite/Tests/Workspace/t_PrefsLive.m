/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* A preferences pane that is open follows a setting changed elsewhere
 * (S-CORE-105, Q-C-0237): by the typed settings, or by a tool that writes
 * the defaults directly. */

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
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gw-prefslive-%d-%lu", getpid(),
                                                                (unsigned long)random()]];
  [[NSFileManager defaultManager] createDirectoryAtPath:home
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  setenv("HOME", [home fileSystemRepresentation], 1);
  setenv("GNUSTEP_USER_DEFAULTS_DIR",
         [[home stringByAppendingPathComponent:@"Defaults"] fileSystemRepresentation], 1);
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-CORE-105 Q-C-0237 an open pane follows a change made elsewhere")
  if (!StartApplicationServer()) {
    SKIP("no private X server")
  }
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  [defaults setObject:@2 forKey:@"dockposition"];
  GWPreferencesWindow *prefs = [GWPreferencesWindow sharedWindow];
  [prefs showPane:@"Desktop"];
  [[prefs window] orderFront:nil];
  NSPopUpButton *position = [FieldOf(prefs, "_controlsByKey") objectForKey:@"dockposition"];
  PASS(position != nil && [position indexOfSelectedItem] == 2,
       "the pane shows the stored position");
  GWSettings *settings = [GWSettings sharedSettings];
  [settings setValues:@{@"dockposition" : @0} forGroup:GWSettingsGroupViews];
  PASS([position indexOfSelectedItem] == 0, "a change through the typed settings shows at once");
  [defaults setObject:@1 forKey:@"dockposition"];
  [[NSNotificationCenter defaultCenter] postNotificationName:NSUserDefaultsDidChangeNotification
                                                      object:defaults];
  PASS([position indexOfSelectedItem] == 1,
       "a value written by the defaults tool shows once the toolkit announces it");
  END_SET("S-CORE-105 Q-C-0237 an open pane follows a change made elsewhere")

  [[NSFileManager defaultManager] removeItemAtPath:home error:NULL];
  [pool drain];
  return 0;
}
