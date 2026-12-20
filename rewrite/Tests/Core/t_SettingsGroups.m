/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Keys that belong together are written as one change (S-CORE-103), and a
 * setting shown in several places is one description with one notice
 * (S-PREF-203). */

#import "GWPreferencesDescriptions.h"
#import "GWSettings.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

@interface GroupObserver : NSObject
@property (nonatomic, readonly) NSMutableArray *seen;
@property (nonatomic, copy) NSArray *keys;
@property (nonatomic, strong) NSUserDefaults *defaults;
@end

@implementation GroupObserver
- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _seen = [[NSMutableArray alloc] init];
  }
  return self;
}
/* What the observer reads at the moment the notice arrives. */
- (void)notice:(NSNotification *)note
{
  NSMutableArray *values = [NSMutableArray array];
  for (NSString *key in self.keys) {
    [values addObject:[self.defaults objectForKey:key] ?: @"unset"];
  }
  [self.seen addObject:@{ @"info" : note.userInfo, @"values" : values }];
}
@end

int main(void)
{
  @autoreleasepool {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSArray *touched = @[ @"iconsize", @"labeltxtsize", @"dockposition" ];
    NSMutableDictionary *saved = [NSMutableDictionary dictionary];
    for (NSString *key in touched) {
      [saved setObject:[defaults objectForKey:key] ?: [NSNull null] forKey:key];
    }
    id before = [saved objectForKey:@"dockposition"];
    GWSettings *settings = [[GWSettings alloc] initWithDefaults:defaults];
    GroupObserver *observer = [[GroupObserver alloc] init];
    observer.defaults = defaults;
    [[NSNotificationCenter defaultCenter] addObserver:observer
                                             selector:@selector(notice:)
                                                 name:GWSettingsDidChangeNotification
                                               object:nil];

    START_SET("S-CORE-103 several keys are one change")
    observer.keys = @[ @"iconsize", @"labeltxtsize" ];
    [settings setValues:@{ @"iconsize" : @64, @"labeltxtsize" : @14 }
                  forGroup:GWSettingsGroupViews];
    PASS([observer.seen count] == 1, "one notice for two keys")
    PASS([[observer.seen[0][@"values"] description] isEqual:(@[ @64, @14 ].description)],
         "the observer reads every new value, never a mix")
    PASS([observer.seen[0][@"info"][GWSettingsGroupKey] isEqual:GWSettingsGroupViews] &&
             observer.seen[0][@"info"][GWSettingsKeyKey] == nil,
         "the notice names the group and no single key")
    END_SET("S-CORE-103 several keys are one change")

    START_SET("S-PREF-203 one description, one notice")
    GWSettingDescription *position = [GWPreferencesDescriptions descriptionForKey:@"dockposition"];
    GWSettingDescription *magnify =
        [GWPreferencesDescriptions descriptionForKey:@"dockmagnification"];
    PASS(position != nil && [position.pane isEqual:@"Desktop"] && magnify != nil,
         "the Dock position and magnification are described once, in the Desktop pane")
    PASS([position.choiceTitles isEqual:(@[ @"Left", @"Right", @"Bottom" ])],
         "the choices are numbered as the stored codes (0 left, 1 right, 2 bottom)")
    [observer.seen removeAllObjects];
    observer.keys = @[ @"dockposition" ];
    /* A value other than the stored one, so the write is a real change. */
    NSNumber *chosen = [before isEqual:@2] ? @0 : @2;
    [GWPreferencesDescriptions setValue:chosen of:position in:defaults];
    PASS([observer.seen count] == 1 &&
             [observer.seen[0][@"info"][GWSettingsKeyKey] isEqual:@"dockposition"],
         "a write through the description posts one notice for the key")
    PASS([[GWPreferencesDescriptions valueOf:position in:defaults] isEqual:chosen],
         "every place reads the same value")
    END_SET("S-PREF-203 one description, one notice")

    [[NSNotificationCenter defaultCenter] removeObserver:observer];
    /* The user's own values come back. */
    for (NSString *key in touched) {
      id value = [saved objectForKey:key];
      if ([value isKindOfClass:[NSNull class]]) {
        [defaults removeObjectForKey:key];
      }
      else {
        [defaults setObject:value forKey:key];
      }
    }
  }
  return 0;
}
