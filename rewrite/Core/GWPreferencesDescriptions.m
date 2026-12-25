/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWPreferencesDescriptions.h"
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

@implementation GWPreferencesDescriptions

+ (NSArray *)paneNames
{
  return @[
    @"Editor", @"Terminal", @"Sorting Order", @"Icons", @"Spring-loading", @"Hidden Files",
    @"Desktop", @"File Operations", @"History"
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
  d = Describe(@"Editor", @"defaulteditor", GWSettingApplication, @"", @"Default Editor:");
  d.notification = @"GWDefaultEditorChangedNotification";
  [t addObject:d];

  /* S-PREF-101 */
  [t addObject:Describe(@"Terminal", @"terminal_services", GWSettingBool, @NO,
                        @"Use Terminal service")];
  d = Describe(@"Terminal", @"defxterm", GWSettingText, @"xterm", @"Program:");
  d.dependsOn = @"!terminal_services";
  [t addObject:d];
  d = Describe(@"Terminal", @"defaultxtermargs", GWSettingText, @"", @"Arguments:");
  d.dependsOn = @"!terminal_services";
  [t addObject:d];

  /* S-PREF-102: no column width setting.  Column views keep the width of
   * their own, as the old application's do whatever its setting says. */

  /* S-PREF-103: applies at once (decided); 0 name ... 4 owner. */
  d = Describe(@"Sorting Order", @"default_sortorder", GWSettingChoice, @0, @"Sort by:");
  d.note = @"The method will apply to all the folders that have no order specified";
  d.choiceTitles = @[ @"Name", @"Type", @"Date", @"Size", @"Owner" ];
  d.notification = @"GWSortTypeDidChangeNotification";
  d.distributed = YES;
  [t addObject:d];

  /* S-PREF-104 */
  [t addObject:Describe(@"Icons", @"use_thumbnails", GWSettingBool, @YES, @"Use thumbnails")];
  [t addObject:Describe(@"Icons", @"FSNWrapsIconLabels", GWSettingBool, @YES,
                        @"Show long names on two lines")];
  /* The edge of the icons of a folder that has no size of its own
   * (S-VIEW-349) and of the desktop (S-DESK-024): the standard icon sizes,
   * which icon themes draw, so every one is sharp. */
  d = Describe(@"Icons", @"iconsize", GWSettingInteger, @48, @"Icon size:");
  SetStops(d, @[ @16, @22, @32, @48, @64, @96, @128 ]);
  d.rangeTitles = @[ @"Small", @"Large" ];
  [t addObject:d];

  /* S-PREF-105 */
  [t addObject:Describe(@"Spring-loading", @"SpringLoadedFolders", GWSettingBool, @YES,
                        @"Spring-loaded folders and windows")];
  d = Describe(@"Spring-loading", @"SpringLoadedFoldersDelay", GWSettingReal, @0.5, @"Delay:");
  d.storage = GWSettingStoredAsText;
  d.minimum = 0.1;
  d.maximum = 2.0;
  d.rangeTitles = @[ @"Short", @"Long" ];
  d.dependsOn = @"SpringLoadedFolders";
  [t addObject:d];

  /* S-PREF-106: the lists are the pane's own control. */
  d = Describe(@"Hidden Files", @"hiddendirs", GWSettingPathList, @[], @"Hidden folders:");
  [t addObject:d];

  /* S-PREF-107: the Dock settings this pane offers.  No switch for single
   * click launch: an item in a window or on the desktop opens on a double
   * click, a Dock tile always on one click. */

  /* S-PREF-203: the Dock menu and the Desktop pane share these records.  The
   * choices are numbered as the stored codes. */
  d = Describe(@"Desktop", @"hidedock", GWSettingBool, @YES, @"Show Dock");
  d.storage = GWSettingStoredInverted;
  d.group = @"Dock";
  [t addObject:d];
  d = Describe(@"Desktop", @"dockposition", GWSettingChoice, @1, @"Position:");
  d.group = @"Dock";
  d.choiceTitles = @[ @"Left", @"Right", @"Bottom" ];
  [t addObject:d];
  d = Describe(@"Desktop", @"dockstyle", GWSettingChoice, @0, @"Style:");
  d.group = @"Dock";
  d.choiceTitles = @[ @"Classic", @"Modern", @"3D" ];
  [t addObject:d];
  d = Describe(@"Desktop", @"dockmagnification", GWSettingBool, @YES, @"Magnification");
  d.group = @"Dock";
  [t addObject:d];
  /* The edge of the largest icon; the Dock reads it as a number. */
  d = Describe(@"Desktop", @"docklargesize", GWSettingInteger, @96, @"Size:");
  d.group = @"Dock";
  /* Chosen by marks, not continuously: the standard icon sizes in the
   * Dock's range, each drawn sharply. */
  SetStops(d, @[ @32, @48, @64, @96, @128 ]);
  d.rangeTitles = @[ @"Small", @"Large" ];
  [t addObject:d];

  /* S-PREF-108: no switch for the status window, which is always shown. */
  NSArray *confirm = @[
    @[ @"moveConfirm", @"Move" ], @[ @"copyConfirm", @"Copy" ], @[ @"linkConfirm", @"Link" ],
    @[ @"recycleConfirm", @"Move to Trash" ], @[ @"duplicateConfirm", @"Duplicate" ],
    @[ @"destroyConfirm", @"Delete Immediately" ]
  ];
  for (NSArray *row in confirm) {
    /* Ticked asks; the stored true means "skip the question".  Only what
     * cannot be undone asks out of the box (S-OPS-008): a copy or move the
     * user just dragged needs no second thought. */
    NSString *key = [row objectAtIndex:0];
    d = Describe(@"File Operations", key, GWSettingBool, @([key isEqual:@"destroyConfirm"]),
                 [row objectAtIndex:1]);
    d.storage = GWSettingStoredInverted;
    d.group = @"Confirmation";
    [t addObject:d];
  }

  /* S-PREF-109 */
  d = Describe(@"History", @"history_cache", GWSettingInteger, @20, @"Number of saved paths:");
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
