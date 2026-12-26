/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Defaults, clamping and change notices (S-CORE-101 to S-CORE-110). */

#import "GWSettings.h"
#import "Testing.h"
#import <Foundation/Foundation.h>
#include <stdlib.h>
#include <string.h>

@interface NoticeRecorder : NSObject
@property (nonatomic, readonly) NSMutableArray *notices;
@property (nonatomic, readonly) NSMutableArray *valuesSeen;
@property (nonatomic, strong) GWSettings *settings;
@end

@implementation NoticeRecorder
- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _notices = [[NSMutableArray alloc] init];
    _valuesSeen = [[NSMutableArray alloc] init];
  }
  return self;
}
- (void)notice:(NSNotification *)note
{
  [_notices addObject:note.userInfo];
  [_valuesSeen addObject:@([self.settings hideDotFiles])];
}
@end

/* Defaults that live in memory only, so a test never touches the user's. */
@interface MemoryDefaults : NSUserDefaults {
  NSMutableDictionary *_store;
}
@property (nonatomic, readonly) NSMutableDictionary *store;
/* How often the extension mode was read from the store. */
@property (nonatomic) NSUInteger modeReads;
@end

@implementation MemoryDefaults
- (NSMutableDictionary *)store
{
  if (_store == nil) {
    _store = [[NSMutableDictionary alloc] init];
  }
  return _store;
}
- (id)objectForKey:(NSString *)key
{
  if ([key isEqualToString:@"GSFilenameExtensionDisplayMode"]) {
    self.modeReads++;
  }
  return [self.store objectForKey:key];
}
/* As the real defaults announce a change, once synchronized. */
- (void)setObject:(id)value forKey:(NSString *)key
{
  [self.store setObject:value forKey:key];
  [[NSNotificationCenter defaultCenter] postNotificationName:NSUserDefaultsDidChangeNotification
                                                      object:self];
}
- (BOOL)boolForKey:(NSString *)key
{
  return [[self.store objectForKey:key] boolValue];
}
- (NSArray *)arrayForKey:(NSString *)key
{
  id value = [self.store objectForKey:key];
  return [value isKindOfClass:[NSArray class]] ? value : nil;
}
- (NSDictionary *)dictionaryForKey:(NSString *)key
{
  id value = [self.store objectForKey:key];
  return [value isKindOfClass:[NSDictionary class]] ? value : nil;
}
- (void)setBool:(BOOL)value forKey:(NSString *)key
{
  [self.store setObject:@(value) forKey:key];
}
@end

int main(void)
{
  @autoreleasepool {
    MemoryDefaults *defaults = [[MemoryDefaults alloc] init];
    GWSettings *settings = [[GWSettings alloc] initWithDefaults:defaults];

    START_SET("defaults on read")
    PASS(settings.hideDotFiles == NO, "dot files are shown by default")
    PASS([settings.hiddenPaths count] == 0, "no hidden paths by default")
    PASS(settings.defaultSortKey == GWSortByName, "name order by default")
    PASS(settings.extensionDisplayMode == GWExtensionsHidePackagesAndFlagged,
         "extension mode defaults to 1")
    PASS(settings.springLoadingDelay == 0.5, "spring delay defaults to half a second")
    PASS(settings.scaleFactor == 1.0, "scale defaults to 1.0")
    PASS(settings.iconSize == 48, "icons default to 48 points (S-VIEW-349)")
    PASS(settings.navigationHistoryLimit == 20, "a window remembers 20 folders (S-PREF-109)")
    PASS([settings showsPreviewForViewType:@"icon"] == NO, "no preview by default")
    PASS([defaults.store count] == 0, "reading wrote nothing back")
    END_SET("defaults on read")

    START_SET("values and corrections")
    [defaults setObject:@7 forKey:@"GSFilenameExtensionDisplayMode"];
    PASS(settings.extensionDisplayMode == GWExtensionsHidePackagesAndFlagged,
         "an unknown extension mode reads as 1")
    [defaults setObject:@2 forKey:@"GSFilenameExtensionDisplayMode"];
    PASS(settings.extensionDisplayMode == GWExtensionsHideAll,
         "a changed mode is seen after the defaults announced the change")
    [defaults setObject:@0.01 forKey:@"SpringLoadedFoldersDelay"];
    PASS(settings.springLoadingDelay == 0.1, "a short spring delay is clamped up")
    [defaults setObject:@9 forKey:@"SpringLoadedFoldersDelay"];
    PASS(settings.springLoadingDelay == 2.0, "a long spring delay is clamped down")
    [defaults setObject:@"1.75" forKey:@"GSScaleFactor"];
    PASS(settings.scaleFactor == 1.75, "the scale factor reads dot-decimal text")
    [defaults setObject:@"garbage" forKey:@"GSScaleFactor"];
    PASS(settings.scaleFactor == 1.0, "a bad scale reads as 1.0")
    [defaults setObject:@"1.25" forKey:@"GSScaleFactor"];
    [settings exportScaleFactorToEnvironment];
    PASS(strcmp(getenv("GSScaleFactor"), "1.25") == 0,
         "the scale factor is exported to the environment")
    [defaults setObject:@"garbage" forKey:@"GSScaleFactor"];
    [settings exportScaleFactorToEnvironment];
    PASS(strcmp(getenv("GSScaleFactor"), "1") == 0, "a bad scale is exported as 1")
    [defaults setObject:@8 forKey:@"iconsize"];
    PASS(settings.iconSize == 16, "a small icon size is clamped up")
    [defaults setObject:@"1024" forKey:@"iconsize"];
    PASS(settings.iconSize == 512, "a large icon size is clamped down")
    [defaults setObject:@"garbage" forKey:@"iconsize"];
    PASS(settings.iconSize == 48, "a bad icon size reads as 48")
    [defaults setObject:@5 forKey:@"history_cache"];
    PASS(settings.navigationHistoryLimit == 5, "the History preference sets the limit")
    [defaults setObject:@"50" forKey:@"history_cache"];
    PASS(settings.navigationHistoryLimit == 50, "also stored as text")
    [defaults setObject:@2 forKey:@"history_cache"];
    PASS(settings.navigationHistoryLimit == 20, "a limit under 4 reads as 20")
    [defaults removeObjectForKey:@"history_cache"];
    [defaults setObject:@99 forKey:@"default_sortorder"];
    PASS(settings.defaultSortKey == GWSortByName, "an unknown sort order reads as name")
    [defaults setObject:@3 forKey:@"default_sortorder"];
    PASS(settings.defaultSortKey == GWSortBySize, "a stored sort order is used")
    PASS([[defaults objectForKey:@"GSFilenameExtensionDisplayMode"] integerValue] == 2 &&
             [[defaults objectForKey:@"SpringLoadedFoldersDelay"] doubleValue] == 9,
         "corrections are not written back")
    END_SET("values and corrections")

    START_SET("S-CORE-106 the extension mode is kept until the defaults change")
    MemoryDefaults *counted = [[MemoryDefaults alloc] init];
    GWSettings *kept = [[GWSettings alloc] initWithDefaults:counted];
    [counted setObject:@0 forKey:@"GSFilenameExtensionDisplayMode"];
    for (int i = 0; i < 100; i++) {
      (void)kept.extensionDisplayMode;
    }
    PASS(counted.modeReads == 1, "a hundred asks read the defaults once")
    PASS(kept.extensionDisplayMode == GWExtensionsShowAll, "and give the stored mode")
    [counted setObject:@2 forKey:@"GSFilenameExtensionDisplayMode"];
    PASS(kept.extensionDisplayMode == GWExtensionsHideAll, "a change of the defaults is seen")
    PASS(counted.modeReads == 2, "with one more read")
    [counted.store setObject:@1 forKey:@"GSFilenameExtensionDisplayMode"];
    PASS(kept.extensionDisplayMode == GWExtensionsHideAll,
         "a store changed without any announcement is not looked at again")
    [[NSNotificationCenter defaultCenter] postNotificationName:NSUserDefaultsDidChangeNotification
                                                        object:counted];
    PASS(kept.extensionDisplayMode == GWExtensionsHidePackagesAndFlagged,
         "an announcement from the defaults, such as a synchronize, drops it")
    END_SET("S-CORE-106 the extension mode is kept until the defaults change")

    START_SET("writes and notices")
    NoticeRecorder *recorder = [[NoticeRecorder alloc] init];
    recorder.settings = settings;
    [[NSNotificationCenter defaultCenter] addObserver:recorder
                                             selector:@selector(notice:)
                                                 name:GWSettingsDidChangeNotification
                                               object:settings];
    settings.hideDotFiles = YES;
    PASS([recorder.notices count] == 1, "one change posts one notice")
    PASS([[recorder.notices[0] objectForKey:GWSettingsGroupKey] isEqual:GWSettingsGroupHiddenFiles],
         "naming its group")
    PASS([[recorder.valuesSeen[0] description] isEqual:@"1"],
         "the value is stored before the notice goes out")
    settings.hiddenPaths = @[ @"/tmp/x" ];
    PASS([settings.hiddenPaths isEqual:@[ @"/tmp/x" ]] && [recorder.notices count] == 2,
         "hidden paths store and announce")
    [settings setShowsPreview:YES forViewType:@"list"];
    PASS([settings showsPreviewForViewType:@"list"] && ![settings showsPreviewForViewType:@"icon"],
         "the preview switch is remembered per view type")
    settings.defaultSortKey = GWSortByDateModified;
    PASS([[recorder.notices lastObject][GWSettingsGroupKey] isEqual:GWSettingsGroupSorting],
         "the sort group")
    PASS([[recorder.notices[1] objectForKey:GWSettingsGroupKey] isEqual:GWSettingsGroupHiddenFiles] &&
             [[recorder.notices[2] objectForKey:GWSettingsGroupKey] isEqual:GWSettingsGroupViews],
         "S-CORE-104 each notice names the group that changed, so other groups do no work")
    [defaults setBool:NO forKey:@"GSFileBrowserHideDotFiles"];
    PASS([recorder.notices count] == 4 && !settings.hideDotFiles,
         "writes by other tools are read, with no notice of ours")
    [settings toggleHideDotFiles];
    PASS(settings.hideDotFiles && [recorder.notices count] == 5 &&
             [[[recorder.notices lastObject] objectForKey:GWSettingsGroupKey]
                 isEqual:GWSettingsGroupHiddenFiles],
         "S-CORE-011 the View menu command hides dot files and announces it")
    [settings toggleHideDotFiles];
    PASS(!settings.hideDotFiles && [recorder.notices count] == 6,
         "and chosen again shows them again")
    [[NSNotificationCenter defaultCenter] removeObserver:recorder];
    END_SET("writes and notices")
  }
  return 0;
}
