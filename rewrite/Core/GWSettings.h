/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* One typed settings object over the user defaults, with the keys of the
 * shipping application (Core.md section 3).  Absent keys read as their
 * default and nothing is written back on read (S-CORE-101); a key is
 * written only when the user changes it (S-CORE-102). */

#import <Foundation/Foundation.h>
#import "GWSort.h"

/* Posted on the local center after the values are stored, once per change
 * (S-CORE-103, S-CORE-110); the info names the group and, where useful,
 * the key. */
extern NSString *const GWSettingsDidChangeNotification;
extern NSString *const GWSettingsGroupKey;
extern NSString *const GWSettingsKeyKey;
/* In the info of a distributed notice: the process that posted it, so the
 * poster does not apply its own notice again (S-CORE-110); and the new value
 * where the notice carries one. */
extern NSString *const GWSettingsSenderKey;
extern NSString *const GWSettingsValueKey;

extern NSString *const GWSettingsGroupHiddenFiles;
extern NSString *const GWSettingsGroupSorting;
extern NSString *const GWSettingsGroupNames;
extern NSString *const GWSettingsGroupViews;

/* The stored numbers of `GSFilenameExtensionDisplayMode` (Core.md 3.3). */
typedef NS_ENUM(NSInteger, GWExtensionDisplayMode) {
  GWExtensionsShowAll = 0,
  GWExtensionsHidePackagesAndFlagged = 1, /* packages, and files whose own flag says so */
  GWExtensionsHideAll = 2
};

@interface GWSettings : NSObject

+ (instancetype)sharedSettings;

/* Over another defaults object; tests pass a private one. */
- (instancetype)initWithDefaults:(NSUserDefaults *)defaults;

@property (nonatomic) BOOL hideDotFiles;            /* GSFileBrowserHideDotFiles */
@property (nonatomic, copy) NSArray *hiddenPaths;   /* hiddendirs */
/* View > Show Hidden Files (S-CORE-011): flips hideDotFiles and tells the
 * other programs that follow the setting. */
- (void)toggleHideDotFiles;
@property (nonatomic) GWSortKey defaultSortKey;     /* default_sortorder */

/* Read on each use, never cached (S-CORE-106); an unknown value reads as
 * shown per file (S-CORE-107). */
@property (nonatomic, readonly) GWExtensionDisplayMode extensionDisplayMode;

/* Clamped on read to 0.1 to 2.0 seconds (S-CORE-107). */
@property (nonatomic, readonly) NSTimeInterval springLoadingDelay;

/* Dot-decimal whatever the locale (S-CORE-108). */
@property (nonatomic, readonly) double scaleFactor;

/* Sets GSScaleFactor in this process' environment to scaleFactor, dot-decimal
 * whatever the locale, so every application and tool started from here (the
 * workspace launch, the Run panel, Open in Terminal) inherits the desktop's
 * scale instead of coming up at 1:1. */
- (void)exportScaleFactorToEnvironment;

/* iconsize: the icon size of a folder whose record has none, 16 to 512,
 * 48 when unset (Core.md 3.3, S-VIEW-349). */
@property (nonatomic, readonly) double iconSize;

/* FSNWrapsIconLabels: whether a name too long for a line below its icon
 * goes on to a second line; on when unset (S-PREF-104). */
@property (nonatomic, readonly) BOOL wrapsIconLabels;

/* history_cache: how many folders a browsing window remembers for Back,
 * Forward and the History window; 20 when unset or under 4 (S-PREF-109). */
@property (nonatomic, readonly) NSUInteger navigationHistoryLimit;

/* Starts applying the distributed notices of other tools (dot files, default
 * order, reserved mount names) as if the user had made the change (S-CORE-110). */
- (void)observeExternalChanges;
- (void)applyExternalNotice:(NSNotification *)notice;

/* Writes keys that belong together and posts one notice after the last
 * (S-CORE-103). */
- (void)setValues:(NSDictionary *)values forGroup:(NSString *)group;

/* The show preview switch per view type (S-CORE-109). */
- (BOOL)showsPreviewForViewType:(NSString *)viewType;
- (void)setShowsPreview:(BOOL)shows forViewType:(NSString *)viewType;

@end
