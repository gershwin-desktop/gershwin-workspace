/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWSettings.h"
#import "GWNavigationHistory.h"
#import <stdio.h>
#import <stdlib.h>
#import <unistd.h>

NSString *const GWSettingsDidChangeNotification = @"GWSettingsDidChangeNotification";
NSString *const GWSettingsGroupKey = @"group";
NSString *const GWSettingsKeyKey = @"key";
NSString *const GWSettingsSenderKey = @"GWSenderPID";
NSString *const GWSettingsValueKey = @"value";

NSString *const GWSettingsGroupHiddenFiles = @"HiddenFiles";
NSString *const GWSettingsGroupSorting = @"Sorting";
NSString *const GWSettingsGroupNames = @"Names";
NSString *const GWSettingsGroupViews = @"Views";

/* The keys of the shipping application; existing configurations keep
 * working only while these stay as they are. */
static NSString *const HideDotFilesKey = @"GSFileBrowserHideDotFiles";
static NSString *const HiddenPathsKey = @"hiddendirs";
static NSString *const SortOrderKey = @"default_sortorder";
static NSString *const ExtensionModeKey = @"GSFilenameExtensionDisplayMode";
static NSString *const SpringDelayKey = @"SpringLoadedFoldersDelay";
static NSString *const ScaleFactorKey = @"GSScaleFactor";
static NSString *const IconSizeKey = @"iconsize";
static NSString *const WrapsIconLabelsKey = @"FSNWrapsIconLabels";
static NSString *const HistoryLimitKey = @"history_cache";
static NSString *const MountNamesKey = @"GSReservedMountNames";
static NSString *const PreviewKey = @"GWShowPreviewByViewType";

static const NSTimeInterval SpringDelayDefault = 0.5;
static const NSTimeInterval SpringDelayMinimum = 0.1;
static const NSTimeInterval SpringDelayMaximum = 2.0;

@implementation GWSettings {
  NSUserDefaults *_defaults;
  /* The extension display mode is asked for on every name a view lays out or
   * draws, and reading a default is dear, so it is kept until the defaults
   * change (S-CORE-106).  -1: not read yet. */
  NSInteger _extensionMode;
}

+ (instancetype)sharedSettings
{
  static GWSettings *shared;
  if (shared == nil) {
    shared = [[self alloc] initWithDefaults:[NSUserDefaults standardUserDefaults]];
  }
  return shared;
}

- (instancetype)initWithDefaults:(NSUserDefaults *)defaults
{
  self = [super init];
  if (self != nil) {
    _defaults = defaults;
    _extensionMode = -1;
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(defaultsDidChange:)
                                                 name:NSUserDefaultsDidChangeNotification
                                               object:defaults];
  }
  return self;
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver:self];
}

/* Any change of the defaults, this process's or a synchronized one from another, drops what
 * was kept. */
- (void)defaultsDidChange:(NSNotification *)note
{
  _extensionMode = -1;
}

#pragma mark - Typed reads and the one write path

/* Stores every key first, announces once after the last, so an observer
 * never reads a mix of old and new values (S-CORE-103).  The notice names
 * the key only when there is one. */
- (void)setValues:(NSDictionary *)values forGroup:(NSString *)group
{
  for (NSString *key in values) {
    [_defaults setObject:[values objectForKey:key] forKey:key];
  }
  _extensionMode = -1;
  [self announceGroup:group key:[values count] == 1 ? [[values allKeys] firstObject] : nil];
}

- (void)announceGroup:(NSString *)group key:(NSString *)key
{
  NSMutableDictionary *info = [NSMutableDictionary dictionaryWithObject:group
                                                                 forKey:GWSettingsGroupKey];
  if (key != nil) {
    [info setObject:key forKey:GWSettingsKeyKey];
  }
  [[NSNotificationCenter defaultCenter] postNotificationName:GWSettingsDidChangeNotification
                                                      object:self
                                                    userInfo:info];
}

- (void)store:(id)value forKey:(NSString *)key group:(NSString *)group
{
  [self setValues:@{key : value} forGroup:group];
}

static NSString *const HideNotice = @"GSHideDotFilesDidChangeNotification";
static NSString *const SortNotice = @"GWSortTypeDidChangeNotification";
static NSString *const MountNamesNotice = @"GSReservedMountNamesDidChangeNotification";

- (void)observeExternalChanges
{
  for (NSString *name in @[ HideNotice, SortNotice, MountNamesNotice ]) {
    [[NSDistributedNotificationCenter defaultCenter] addObserver:self
                                                        selector:@selector(applyExternalNotice:)
                                                            name:name
                                                          object:nil];
  }
}

/* The center also delivers a process's own posts to it; those were applied
 * when the user acted.  A folder's own order (an object is named) is not the
 * default. */
- (void)applyExternalNotice:(NSNotification *)notice
{
  NSDictionary *info = [notice userInfo];
  if ([[info objectForKey:GWSettingsSenderKey] intValue] == getpid()) {
    return;
  }
  _extensionMode = -1;
  if ([[notice name] isEqualToString:MountNamesNotice]) {
    /* The other tool already wrote the names; they carry no payload, so
     * re-read the file and tell the views as for a user change. */
    [_defaults synchronize];
    [self announceGroup:GWSettingsGroupNames key:MountNamesKey];
  }
  else if ([[notice name] isEqualToString:HideNotice]) {
    id hide = [info objectForKey:@"hide"];
    if ([hide respondsToSelector:@selector(boolValue)]) {
      [self setHideDotFiles:[hide boolValue]];
    }
  }
  else if ([notice object] == nil) {
    id order = [info objectForKey:GWSettingsValueKey];
    if ([order respondsToSelector:@selector(integerValue)]) {
      [self setDefaultSortKey:(GWSortKey)[order integerValue]];
    }
  }
}

- (BOOL)hideDotFiles
{
  return [_defaults boolForKey:HideDotFilesKey];
}

- (void)setHideDotFiles:(BOOL)hideDotFiles
{
  [self store:@(hideDotFiles) forKey:HideDotFilesKey group:GWSettingsGroupHiddenFiles];
}

- (void)toggleHideDotFiles
{
  BOOL hide = !self.hideDotFiles;
  self.hideDotFiles = hide;
  [[NSDistributedNotificationCenter defaultCenter]
      postNotificationName:HideNotice
                    object:nil
                  userInfo:@{ @"hide" : @(hide), GWSettingsSenderKey : @(getpid()) }];
}

- (NSArray *)hiddenPaths
{
  NSArray *paths = [_defaults arrayForKey:HiddenPathsKey];
  return paths != nil ? paths : @[];
}

- (void)setHiddenPaths:(NSArray *)hiddenPaths
{
  [self store:[hiddenPaths copy] forKey:HiddenPathsKey group:GWSettingsGroupHiddenFiles];
}

- (GWSortKey)defaultSortKey
{
  id stored = [_defaults objectForKey:SortOrderKey];
  NSInteger value = [stored respondsToSelector:@selector(integerValue)] ? [stored integerValue] : 0;
  return (value >= GWSortByName && value <= GWSortByLabel) ? (GWSortKey)value : GWSortByName;
}

- (void)setDefaultSortKey:(GWSortKey)defaultSortKey
{
  [self store:@(defaultSortKey) forKey:SortOrderKey group:GWSettingsGroupSorting];
}

- (GWExtensionDisplayMode)extensionDisplayMode
{
  if (_extensionMode >= 0) {
    return (GWExtensionDisplayMode)_extensionMode;
  }
  id stored = [_defaults objectForKey:ExtensionModeKey];
  NSInteger value =
      [stored respondsToSelector:@selector(integerValue)] ? [stored integerValue] : -1;
  if (value < GWExtensionsShowAll || value > GWExtensionsHideAll) {
    value = GWExtensionsHidePackagesAndFlagged;
  }
  _extensionMode = value;
  return (GWExtensionDisplayMode)value;
}

- (NSTimeInterval)springLoadingDelay
{
  id stored = [_defaults objectForKey:SpringDelayKey];
  if (![stored respondsToSelector:@selector(doubleValue)]) {
    return SpringDelayDefault;
  }
  NSTimeInterval delay = [stored doubleValue];
  return MIN(MAX(delay, SpringDelayMinimum), SpringDelayMaximum);
}

- (double)iconSize
{
  id stored = [_defaults objectForKey:IconSizeKey];
  if (![stored respondsToSelector:@selector(doubleValue)] || [stored doubleValue] <= 0) {
    return 48;
  }
  return MIN(MAX([stored doubleValue], 16), 512);
}

- (BOOL)wrapsIconLabels
{
  id stored = [_defaults objectForKey:WrapsIconLabelsKey];
  return [stored respondsToSelector:@selector(boolValue)] ? [stored boolValue] : YES;
}

- (NSUInteger)navigationHistoryLimit
{
  return (NSUInteger)GWNavigationHistoryLimitFromDefault([_defaults objectForKey:HistoryLimitKey]);
}

- (double)scaleFactor
{
  id stored = [_defaults objectForKey:ScaleFactorKey];
  if ([stored isKindOfClass:[NSNumber class]]) {
    return [stored doubleValue] > 0 ? [stored doubleValue] : 1.0;
  }
  if (![stored isKindOfClass:[NSString class]]) {
    return 1.0;
  }
  /* A nil locale parses with a dot, whatever the user's locale says. */
  NSDecimalNumber *number = [NSDecimalNumber decimalNumberWithString:stored locale:nil];
  double value = [number doubleValue];
  return ([number isEqual:[NSDecimalNumber notANumber]] || value <= 0) ? 1.0 : value;
}

- (void)exportScaleFactorToEnvironment
{
  char text[32];
  /* snprintf, not NSString: %g keeps 1.25 as 1.25 and a whole 2.0 as 2, and is
   * locale-independent where a child parses the number with a plain strtod. */
  snprintf(text, sizeof(text), "%g", self.scaleFactor);
  setenv("GSScaleFactor", text, 1);
}

- (BOOL)showsPreviewForViewType:(NSString *)viewType
{
  NSDictionary *byType = [_defaults dictionaryForKey:PreviewKey];
  return [[byType objectForKey:viewType] boolValue];
}

- (void)setShowsPreview:(BOOL)shows forViewType:(NSString *)viewType
{
  NSMutableDictionary *byType = [[_defaults dictionaryForKey:PreviewKey] mutableCopy];
  if (byType == nil) {
    byType = [NSMutableDictionary dictionary];
  }
  [byType setObject:@(shows) forKey:viewType];
  [self store:byType forKey:PreviewKey group:GWSettingsGroupViews];
}

@end
