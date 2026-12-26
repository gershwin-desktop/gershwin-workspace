/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWPreferencesDescriptions.h"
#import "GWLocalization.h"
#import "GWSettings.h"
#import <unistd.h>

@interface GWSettingDescription ()
@property (nonatomic, readwrite, copy) NSString *key;
@property (nonatomic, readwrite) GWSettingType type;
@property (nonatomic, readwrite) GWSettingStorage storage;
@property (nonatomic, readwrite, strong) id defaultValue;
@property (nonatomic, readwrite, copy) NSString *label;
@property (nonatomic, readwrite, copy) NSString *note;
@property (nonatomic, readwrite, copy) NSString *pane;
@property (nonatomic, readwrite, copy) NSString *group;
@property (nonatomic, readwrite) double minimum;
@property (nonatomic, readwrite) double maximum;
@property (nonatomic, readwrite, copy) NSArray *stops;
@property (nonatomic, readwrite) BOOL belowMinimumIsDefault;
@property (nonatomic, readwrite, copy) NSArray *choiceTitles;
@property (nonatomic, readwrite, copy) NSString *dependsOn;
@property (nonatomic, readwrite, copy) NSString *notification;
@property (nonatomic, readwrite) BOOL distributed;
@property (nonatomic, readwrite, copy) NSArray *rangeTitles;
@end

@implementation GWSettingDescription

- (NSUInteger)indexOfStopNearest:(double)value
{
  NSUInteger nearest = 0;
  for (NSUInteger i = 1; i < [_stops count]; i++) {
    if (fabs([[_stops objectAtIndex:i] doubleValue] - value) <
        fabs([[_stops objectAtIndex:nearest] doubleValue] - value)) {
      nearest = i;
    }
  }
  return nearest;
}

@end

NSString *const GWLiveInspectorKey = @"LiveInspector";

static GWSettingDescription *Describe(NSString *pane, NSString *key, GWSettingType type,
                                      id defaultValue, NSString *label)
{
  GWSettingDescription *d = [[GWSettingDescription alloc] init];
  d.pane = pane;
  d.key = key;
  d.type = type;
  d.defaultValue = defaultValue;
  d.label = label;
  return d;
}

/* The toolkit posts its defaults notice only when it next saves the
 * defaults, so what follows the defaults (the desktop picture, the Dock)
 * would show a change late.  Posted at once after every write. */
static void AnnounceWrite(NSUserDefaults *defaults, NSString *pane, NSString *key)
{
  NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
  [center postNotificationName:GWSettingsDidChangeNotification
                        object:nil
                      userInfo:@{ GWSettingsGroupKey : pane, GWSettingsKeyKey : key }];
  [center postNotificationName:NSUserDefaultsDidChangeNotification object:defaults];
}

/* The range a slider offers is exactly these values. */
static void SetStops(GWSettingDescription *d, NSArray *stops)
{
  d.stops = stops;
  d.minimum = [[stops firstObject] doubleValue];
  d.maximum = [[stops lastObject] doubleValue];
}

/* The nearest value a range of stops allows. */
static double Snapped(double value, GWSettingDescription *s)
{
  if ([s.stops count] == 0) {
    return value;
  }
  return [[s.stops objectAtIndex:[s indexOfStopNearest:value]] doubleValue];
}

/* A group is shown as its name and a colon, looked up whole (S-PREF-201). */
static NSString *const GroupCaptions[]
    __attribute__((unused)) = { GWLocalizedNoop(@"Dock:", @"group of settings"),
                                GWLocalizedNoop(@"Confirmation:", @"group of settings") };

@implementation GWPreferencesDescriptions

+ (NSArray *)paneNames
{
  return @[
    GWLocalizedNoop(@"Editor", @"pane of the Preferences"),
    GWLocalizedNoop(@"Terminal", @"pane of the Preferences"),
    GWLocalizedNoop(@"Sorting Order", @"pane of the Preferences"),
    GWLocalizedNoop(@"Icons", @"pane of the Preferences"),
    GWLocalizedNoop(@"Spring-loading", @"pane of the Preferences"),
    GWLocalizedNoop(@"Hidden Files", @"pane of the Preferences"),
    GWLocalizedNoop(@"Desktop", @"pane of the Preferences"),
    GWLocalizedNoop(@"File Operations", @"pane of the Preferences"),
    GWLocalizedNoop(@"History", @"pane of the Preferences")
  ];
}

+ (NSArray *)allDescriptions
{
  static NSArray *table;
  if (table != nil) {
    return table;
  }
  NSMutableArray *t = [NSMutableArray array];
  GWSettingDescription *d;

  /* S-PREF-100 */
  d = Describe(@"Editor", @"defaulteditor", GWSettingApplication, @"",
               GWLocalizedNoop(@"Default Editor:", @"setting"));
  d.notification = @"GWDefaultEditorChangedNotification";
  [t addObject:d];

  /* S-PREF-101 */
  [t addObject:Describe(@"Terminal", @"terminal_services", GWSettingBool, @NO,
                        GWLocalizedNoop(@"Use Terminal service", @"setting"))];
  d = Describe(@"Terminal", @"defxterm", GWSettingText, @"xterm",
               GWLocalizedNoop(@"Program:", @"setting"));
  d.dependsOn = @"!terminal_services";
  [t addObject:d];
  d = Describe(@"Terminal", @"defaultxtermargs", GWSettingText, @"",
               GWLocalizedNoop(@"Arguments:", @"setting"));
  d.dependsOn = @"!terminal_services";
  [t addObject:d];

  /* S-PREF-102: no column width setting.  Column views keep the width of
   * their own, as the old application's do whatever its setting says. */

  /* S-PREF-103: applies at once (decided); 0 name ... 4 owner. */
  d = Describe(@"Sorting Order", @"default_sortorder", GWSettingChoice, @0,
               GWLocalizedNoop(@"Sort by:", @"setting"));
  d.note = GWLocalizedNoop(@"The method will apply to all the folders that have no order specified",
                           @"note of a setting");
  d.choiceTitles = @[
    GWLocalizedNoop(@"Name", @"choice of a setting"),
    GWLocalizedNoop(@"Type", @"choice of a setting"),
    GWLocalizedNoop(@"Date", @"choice of a setting"),
    GWLocalizedNoop(@"Size", @"choice of a setting"),
    GWLocalizedNoop(@"Owner", @"choice of a setting")
  ];
  d.notification = @"GWSortTypeDidChangeNotification";
  d.distributed = YES;
  [t addObject:d];

  /* S-PREF-104 */
  [t addObject:Describe(@"Icons", @"use_thumbnails", GWSettingBool, @YES,
                        GWLocalizedNoop(@"Use thumbnails", @"setting"))];
  [t addObject:Describe(@"Icons", @"FSNWrapsIconLabels", GWSettingBool, @YES,
                        GWLocalizedNoop(@"Show long names on two lines", @"setting"))];
  /* S-INSP-501: off by default, as the old application has no live
   * Inspector; on offers File > Show Inspector. */
  [t addObject:Describe(@"Icons", GWLiveInspectorKey, GWSettingBool, @NO,
                        GWLocalizedNoop(@"Inspector follows the selection", @"setting"))];
  /* The edge of the icons of a folder that has no size of its own
   * (S-VIEW-349) and of the desktop (S-DESK-024): the standard icon sizes,
   * which icon themes draw, so every one is sharp. */
  d = Describe(@"Icons", @"iconsize", GWSettingInteger, @48,
               GWLocalizedNoop(@"Icon size:", @"setting"));
  SetStops(d, @[ @16, @22, @32, @48, @64, @96, @128 ]);
  d.rangeTitles = @[
    GWLocalizedNoop(@"Small", @"choice of a setting"),
    GWLocalizedNoop(@"Large", @"choice of a setting")
  ];
  [t addObject:d];

  /* S-PREF-105 */
  [t addObject:Describe(@"Spring-loading", @"SpringLoadedFolders", GWSettingBool, @YES,
                        GWLocalizedNoop(@"Spring-loaded folders and windows", @"setting"))];
  d = Describe(@"Spring-loading", @"SpringLoadedFoldersDelay", GWSettingReal, @0.5,
               GWLocalizedNoop(@"Delay:", @"setting"));
  d.storage = GWSettingStoredAsText;
  d.minimum = 0.1;
  d.maximum = 2.0;
  d.rangeTitles = @[
    GWLocalizedNoop(@"Short", @"choice of a setting"),
    GWLocalizedNoop(@"Long", @"choice of a setting")
  ];
  d.dependsOn = @"SpringLoadedFolders";
  [t addObject:d];

  /* S-PREF-106: the lists are the pane's own control. */
  d = Describe(@"Hidden Files", @"hiddendirs", GWSettingPathList, @[],
               GWLocalizedNoop(@"Hidden folders:", @"setting"));
  [t addObject:d];

  /* S-PREF-107: the Dock settings this pane offers.  No switch for single
   * click launch: an item in a window or on the desktop opens on a double
   * click, a Dock tile always on one click. */

  /* S-PREF-203: the Dock menu and the Desktop pane share these records.  The
   * choices are numbered as the stored codes. */
  d = Describe(@"Desktop", @"hidedock", GWSettingBool, @YES,
               GWLocalizedNoop(@"Show Dock", @"setting"));
  d.storage = GWSettingStoredInverted;
  d.group = GWLocalizedNoop(@"Dock", @"group of settings");
  [t addObject:d];
  d = Describe(@"Desktop", @"dockposition", GWSettingChoice, @1,
               GWLocalizedNoop(@"Position:", @"setting"));
  d.group = GWLocalizedNoop(@"Dock", @"group of settings");
  d.choiceTitles = @[
    GWLocalizedNoop(@"Left", @"choice of a setting"),
    GWLocalizedNoop(@"Right", @"choice of a setting"),
    GWLocalizedNoop(@"Bottom", @"choice of a setting")
  ];
  [t addObject:d];
  d = Describe(@"Desktop", @"dockstyle", GWSettingChoice, @0,
               GWLocalizedNoop(@"Style:", @"setting"));
  d.group = GWLocalizedNoop(@"Dock", @"group of settings");
  d.choiceTitles = @[
    GWLocalizedNoop(@"Classic", @"choice of a setting"),
    GWLocalizedNoop(@"Modern", @"choice of a setting"),
    GWLocalizedNoop(@"3D", @"choice of a setting")
  ];
  [t addObject:d];
  d = Describe(@"Desktop", @"dockmagnification", GWSettingBool, @YES,
               GWLocalizedNoop(@"Magnification", @"setting"));
  d.group = GWLocalizedNoop(@"Dock", @"group of settings");
  [t addObject:d];
  /* The edge of the largest icon; the Dock reads it as a number. */
  d = Describe(@"Desktop", @"docklargesize", GWSettingInteger, @96,
               GWLocalizedNoop(@"Size:", @"setting"));
  d.group = GWLocalizedNoop(@"Dock", @"group of settings");
  /* Chosen by marks, not continuously: the standard icon sizes in the
   * Dock's range, each drawn sharply. */
  SetStops(d, @[ @32, @48, @64, @96, @128 ]);
  d.rangeTitles = @[
    GWLocalizedNoop(@"Small", @"choice of a setting"),
    GWLocalizedNoop(@"Large", @"choice of a setting")
  ];
  [t addObject:d];

  /* S-PREF-108: no switch for the status window, which is always shown. */
  NSArray *confirm = @[
    @[ @"moveConfirm", GWLocalizedNoop(@"Move", @"setting: confirm an operation") ],
    @[ @"copyConfirm", GWLocalizedNoop(@"Copy", @"setting: confirm an operation") ],
    @[ @"linkConfirm", GWLocalizedNoop(@"Link", @"setting: confirm an operation") ],
    @[ @"recycleConfirm", GWLocalizedNoop(@"Move to Trash", @"setting: confirm an operation") ],
    @[ @"duplicateConfirm", GWLocalizedNoop(@"Duplicate", @"setting: confirm an operation") ],
    @[ @"destroyConfirm",
       GWLocalizedNoop(@"Delete Immediately", @"setting: confirm an operation") ]
  ];
  for (NSArray *row in confirm) {
    /* Ticked asks; the stored true means "skip the question".  Only what
     * cannot be undone asks out of the box (S-OPS-008): a copy or move the
     * user just dragged needs no second thought. */
    NSString *key = [row objectAtIndex:0];
    d = Describe(@"File Operations", key, GWSettingBool, @([key isEqual:@"destroyConfirm"]),
                 [row objectAtIndex:1]);
    d.storage = GWSettingStoredInverted;
    d.group = GWLocalizedNoop(@"Confirmation", @"group of settings");
    [t addObject:d];
  }

  /* S-PREF-109 */
  d = Describe(@"History", @"history_cache", GWSettingInteger, @20,
               GWLocalizedNoop(@"Number of saved paths:", @"setting"));
  d.minimum = 4;
  d.maximum = 10000;
  d.belowMinimumIsDefault = YES;
  d.notification = @"GWHistoryCacheDidChangeNotification";
  [t addObject:d];

  table = [t copy];
  return table;
}

+ (NSArray *)descriptionsForPane:(NSString *)pane
{
  NSMutableArray *found = [NSMutableArray array];
  for (GWSettingDescription *d in [self allDescriptions]) {
    if ([d.pane isEqualToString:pane]) {
      [found addObject:d];
    }
  }
  return found;
}

+ (GWSettingDescription *)descriptionForKey:(NSString *)key
{
  for (GWSettingDescription *d in [self allDescriptions]) {
    if ([d.key isEqualToString:key]) {
      return d;
    }
  }
  return nil;
}

+ (id)valueOf:(GWSettingDescription *)s in:(NSUserDefaults *)defaults
{
  id stored = [defaults objectForKey:s.key];
  switch (s.type) {
    case GWSettingBool: {
      if (![stored respondsToSelector:@selector(boolValue)]) {
        return s.defaultValue;
      }
      BOOL value = [stored boolValue];
      return @(s.storage == GWSettingStoredInverted ? !value : value);
    }
    case GWSettingInteger:
    case GWSettingReal:
    case GWSettingChoice: {
      if (![stored respondsToSelector:@selector(doubleValue)]) {
        return s.defaultValue;
      }
      /* The text form is dot-decimal whatever the locale (S-CORE-108). */
      double value = [stored doubleValue];
      if ([stored isKindOfClass:[NSString class]]) {
        /* A scanner without a locale reads the dot as the decimal mark. */
        NSScanner *scanner = [NSScanner scannerWithString:stored];
        if (![scanner scanDouble:&value]) {
          return s.defaultValue;
        }
      }
      if (s.type == GWSettingChoice) {
        NSInteger choice = (NSInteger)value;
        return (choice >= 0 && choice < (NSInteger)[s.choiceTitles count]) ? @(choice)
                                                                           : s.defaultValue;
      }
      if (value < s.minimum && s.belowMinimumIsDefault) {
        return s.defaultValue;
      }
      value = Snapped(MIN(MAX(value, s.minimum), s.maximum), s);
      return s.type == GWSettingInteger ? @((NSInteger)value) : @(value);
    }
    case GWSettingText:
    case GWSettingApplication:
      return [stored isKindOfClass:[NSString class]] ? stored : s.defaultValue;
    case GWSettingPathList:
      return [stored isKindOfClass:[NSArray class]] ? stored : s.defaultValue;
  }
  return s.defaultValue;
}

+ (BOOL)setValue:(id)value of:(GWSettingDescription *)s in:(NSUserDefaults *)defaults
{
  id stored = value;
  switch (s.type) {
    case GWSettingBool:
      stored = @(s.storage == GWSettingStoredInverted ? ![value boolValue] : [value boolValue]);
      break;
    case GWSettingInteger:
    case GWSettingReal: {
      double number = Snapped(MIN(MAX([value doubleValue], s.minimum), s.maximum), s);
      if (s.storage == GWSettingStoredAsText) {
        /* Formatted without a locale, so a comma never ends up in the file. */
        stored = s.type == GWSettingInteger ? [NSString stringWithFormat:@"%ld", (long)number]
                                            : [NSString stringWithFormat:@"%.2f", number];
      }
      else {
        stored = s.type == GWSettingInteger ? @((NSInteger)number) : @(number);
      }
      break;
    }
    case GWSettingChoice:
      stored = @([value integerValue]);
      break;
    case GWSettingText: {
      NSString *text = [value description];
      NSString *trimmed =
          [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
      /* A program is one word; arguments may be empty but not blank. */
      if ([s.key isEqualToString:@"defxterm"] &&
          ([trimmed length] == 0 || [text rangeOfString:@" "].location != NSNotFound)) {
        return NO;
      }
      if ([text length] > 0 && [trimmed length] == 0) {
        return NO;
      }
      stored = text;
      break;
    }
    case GWSettingApplication:
    case GWSettingPathList:
      break;
  }
  /* The notice also fires for our own writes, so only a real change is
   * written and announced (S-DESK-046). */
  id current = [defaults objectForKey:s.key];
  if (current == stored || [current isEqual:stored]) {
    return YES;
  }
  if (stored == nil) {
    [defaults removeObjectForKey:s.key];
  }
  else {
    [defaults setObject:stored forKey:s.key];
  }
  AnnounceWrite(defaults, s.pane, s.key);
  if ([s.notification length] > 0) {
    if (s.distributed) {
      [[NSDistributedNotificationCenter defaultCenter]
          postNotificationName:s.notification
                        object:nil
                      userInfo:@{ GWSettingsSenderKey : @(getpid()), GWSettingsValueKey : stored }];
    }
    else {
      [[NSNotificationCenter defaultCenter] postNotificationName:s.notification object:nil];
    }
  }
  return YES;
}

+ (NSDictionary *)defaultDesktopBackgroundColor
{
  return @{ @"red" : @0.37, @"green" : @0.40, @"blue" : @0.44, @"alpha" : @1.0 };
}

+ (NSDictionary *)desktopBackgroundIn:(NSUserDefaults *)defaults
{
  NSMutableDictionary *info = [NSMutableDictionary
      dictionaryWithObjectsAndKeys:@NO, @"usebackimage", @0, @"imagestyle",
                                   [self defaultDesktopBackgroundColor], @"backcolor", nil];
  [info addEntriesFromDictionary:[defaults dictionaryForKey:@"desktopinfo"]];
  return info;
}

+ (void)setDesktopBackground:(NSDictionary *)changes in:(NSUserDefaults *)defaults
{
  NSMutableDictionary *stored =
      [[defaults dictionaryForKey:@"desktopinfo"] mutableCopy] ?: [NSMutableDictionary dictionary];
  NSDictionary *before = [stored copy];
  [stored addEntriesFromDictionary:changes];
  if ([stored isEqual:before]) {
    return;
  }
  [defaults setObject:stored forKey:@"desktopinfo"];
  AnnounceWrite(defaults, @"Desktop", @"desktopinfo");
}

@end
