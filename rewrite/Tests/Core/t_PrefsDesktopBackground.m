/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Desktop pane's Background tab writes the `desktopinfo` default the
 * desktop reads (S-PREF-107, S-DESK-029): only the keys it changes, the
 * others stay, and a change is announced once. */

#import "Testing.h"
#import <GWCore/GWCore.h>

static int Notices;

@interface BackgroundCounter : NSObject
@end
@implementation BackgroundCounter
- (void)changed:(NSNotification *)note
{
  Notices++;
}
@end

int main(void)
{
  /* Nothing may reach the real home folder. */
  NSString *home = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gw-bg-%d", getpid()]];
  setenv("GNUSTEP_USER_DEFAULTS_DIR", [home fileSystemRepresentation], 1);
  @autoreleasepool {
    START_SET("S-PREF-107 S-DESK-029 the Background tab's record")
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    /* The system may ship a desktopinfo of its own; an empty one hides it. */
    [defaults setObject:@{} forKey:@"desktopinfo"];
    NSDictionary *none = [GWPreferencesDescriptions desktopBackgroundIn:defaults];
    PASS([[none objectForKey:@"usebackimage"] isEqual:@NO] &&
             [[none objectForKey:@"imagestyle"] isEqual:@0] &&
             [none objectForKey:@"imagepath"] == nil,
         "nothing stored reads as no picture, centered");
    PASS([[defaults dictionaryForKey:@"desktopinfo"] count] == 0, "reading writes nothing");

    [defaults setObject:@{@"iconsize" : @64, @"imagepath" : @"/old.png"} forKey:@"desktopinfo"];
    BackgroundCounter *counter = [BackgroundCounter new];
    [[NSNotificationCenter defaultCenter] addObserver:counter
                                             selector:@selector(changed:)
                                                 name:GWSettingsDidChangeNotification
                                               object:nil];
    NSDictionary *color = @{@"red" : @0.5, @"green" : @0.25, @"blue" : @0.0, @"alpha" : @1.0};
    [GWPreferencesDescriptions setDesktopBackground:@{
      @"backcolor" : color,
      @"usebackimage" : @YES,
      @"imagestyle" : @2
    }
                                                 in:defaults];
    NSDictionary *info = [defaults dictionaryForKey:@"desktopinfo"];
    PASS([[info objectForKey:@"backcolor"] isEqual:color] &&
             [[info objectForKey:@"usebackimage"] isEqual:@YES] &&
             [[info objectForKey:@"imagestyle"] isEqual:@2],
         "the changed keys are stored");
    PASS([[info objectForKey:@"iconsize"] isEqual:@64] &&
             [[info objectForKey:@"imagepath"] isEqual:@"/old.png"],
         "keys written elsewhere stay");
    PASS(Notices == 1, "one notice for the change");
    [GWPreferencesDescriptions setDesktopBackground:@{@"imagestyle" : @2} in:defaults];
    PASS(Notices == 1, "a same-value write is neither stored nor announced");
    [[NSNotificationCenter defaultCenter] removeObserver:counter];
    [[NSFileManager defaultManager] removeItemAtPath:home error:NULL];
    END_SET("S-PREF-107 S-DESK-029 the Background tab's record")
  }
  return 0;
}
