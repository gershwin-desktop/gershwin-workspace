/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Settings described once, as data (Search.md 3.3, S-PREF-200): key, type,
 * default, range, label, the pane that shows it and the notice a change
 * posts.  The preferences window builds its panes from these records, so
 * the window, the menus that mirror a setting and the defaults agree.
 *
 * Reading corrects a stored value (clamps, defaults) without writing the
 * correction back (S-PREF-202); writing happens only when the user changes
 * a control (S-PREF-004, S-PREF-005). */

#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, GWSettingType) {
  GWSettingBool = 0,
  GWSettingInteger, /* stepper or slider in a range */
  GWSettingReal,    /* slider in a range */
  GWSettingChoice,  /* pop-up or radio group of numbered choices */
  GWSettingText,    /* text field, written by an Apply button */
  GWSettingApplication,
  GWSettingPathList
};

/* How a value is kept in the defaults. */
typedef NS_ENUM(NSInteger, GWSettingStorage) {
  GWSettingStoredNative = 0,
  GWSettingStoredAsText,  /* a number kept as its dot-decimal text */
  GWSettingStoredInverted /* a switch kept as its opposite */
};

/* The switch of the live Inspector (S-INSP-501), off by default. */
extern NSString *const GWLiveInspectorKey;

@interface GWSettingDescription : NSObject
@property (nonatomic, readonly, copy) NSString *key;
@property (nonatomic, readonly) GWSettingType type;
@property (nonatomic, readonly) GWSettingStorage storage;
@property (nonatomic, readonly, strong) id defaultValue;
@property (nonatomic, readonly, copy) NSString *label;
/* What the setting does, in small text under its control, or nil. */
@property (nonatomic, readonly, copy) NSString *note;
@property (nonatomic, readonly, copy) NSString *pane;
/* A titled box inside the pane, or nil. */
@property (nonatomic, readonly, copy) NSString *group;
@property (nonatomic, readonly) double minimum;
@property (nonatomic, readonly) double maximum;
/* The only values a slider offers, ascending NSNumbers from the minimum to
 * the maximum, one evenly spaced mark each; nil for a continuous range. */
@property (nonatomic, readonly, copy) NSArray *stops;
/* The index in stops of the stop nearest value. */
- (NSUInteger)indexOfStopNearest:(double)value;
/* A stored value below the minimum reads as the default instead of the
 * minimum (history_cache, S-CORE-107). */
@property (nonatomic, readonly) BOOL belowMinimumIsDefault;
@property (nonatomic, readonly, copy) NSArray *choiceTitles;
/* The switch this control sits under and is disabled with (S-PREF-003). */
@property (nonatomic, readonly, copy) NSString *dependsOn;
/* Extra notice posted after a write: local unless distributed. */
@property (nonatomic, readonly, copy) NSString *notification;
@property (nonatomic, readonly) BOOL distributed;
/* Labels at the two ends of a slider. */
@property (nonatomic, readonly, copy) NSArray *rangeTitles;
@end

@interface GWPreferencesDescriptions : NSObject

/* The panes in pop-up order (S-PREF-002). */
+ (NSArray *)paneNames;
+ (NSArray *)allDescriptions;
+ (NSArray *)descriptionsForPane:(NSString *)pane;
+ (GWSettingDescription *)descriptionForKey:(NSString *)key;

/* The value a control shows: native type, clamped and defaulted. */
+ (id)valueOf:(GWSettingDescription *)setting in:(NSUserDefaults *)defaults;
/* Writes a value the user chose and posts the setting's notices; NO when
 * the value is refused (S-PREF-101 rules for text). */
+ (BOOL)setValue:(id)value of:(GWSettingDescription *)setting in:(NSUserDefaults *)defaults;

/* The Desktop pane's Background tab (S-PREF-107): the keys of `desktopinfo`
 * the desktop follows (S-DESK-029), `usebackimage`, `imagepath`,
 * `imagestyle` and `backcolor` (red, green, blue, alpha).  Reading
 * defaults the missing ones and writes nothing. */
+ (NSDictionary *)desktopBackgroundIn:(NSUserDefaults *)defaults;
/* The one default `backcolor` record, for the desktop, its layout and the
 * Preferences window alike. */
+ (NSDictionary *)defaultDesktopBackgroundColor;
/* Stores the given keys into the stored dictionary, leaving the others,
 * and posts the settings notice once; nothing changes for equal values. */
+ (void)setDesktopBackground:(NSDictionary *)changes in:(NSUserDefaults *)defaults;

@end
