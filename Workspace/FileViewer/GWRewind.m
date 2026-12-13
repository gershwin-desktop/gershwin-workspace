/*
 * GWRewind.m - past versions of a folder from its ZFS snapshots.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWRewind.h"

NSString *const GWRewindToolPath = @"/usr/libexec/nextbsd/rewind";

static NSString *const GWRewindPrefix = @"rewind-";
static NSString *const GWRewindErrorDomain = @"GWRewindErrorDomain";

static NSError *
rewindError(NSString *description)
{
  return [NSError errorWithDomain: GWRewindErrorDomain
                             code: 1
                         userInfo: [NSDictionary dictionaryWithObject: description
                                                               forKey: NSLocalizedDescriptionKey]];
}

static BOOL
allDigits(NSString *s)
{
  NSUInteger i;

  for (i = 0; i < [s length]; i++)
    {
      unichar ch = [s characterAtIndex: i];

      if (ch < '0' || ch > '9')
        {
          return NO;
        }
    }
  return YES;
}

NSDate *
GWRewindDateFromSnapshotName(NSString *name)
{
  NSString *digits;
  NSDateComponents *c;
  NSDateComponents *back;
  NSCalendar *calendar = [NSCalendar currentCalendar];
  NSDate *date;
  unsigned units = NSYearCalendarUnit | NSMonthCalendarUnit | NSDayCalendarUnit
                   | NSHourCalendarUnit | NSMinuteCalendarUnit | NSSecondCalendarUnit;

  /* rewind-YYYYMMDD-HHMMSS, nothing more or less. */
  if ([name hasPrefix: GWRewindPrefix] == NO || [name length] != 22
      || [name characterAtIndex: 15] != '-')
    {
      return nil;
    }
  digits = [NSString stringWithFormat: @"%@%@", [name substringWithRange: NSMakeRange(7, 8)],
                                       [name substringFromIndex: 16]];
  if (allDigits(digits) == NO)
    {
      return nil;
    }

  c = [[NSDateComponents new] autorelease];
  [c setYear: [[digits substringWithRange: NSMakeRange(0, 4)] intValue]];
  [c setMonth: [[digits substringWithRange: NSMakeRange(4, 2)] intValue]];
  [c setDay: [[digits substringWithRange: NSMakeRange(6, 2)] intValue]];
  [c setHour: [[digits substringWithRange: NSMakeRange(8, 2)] intValue]];
  [c setMinute: [[digits substringWithRange: NSMakeRange(10, 2)] intValue]];
  [c setSecond: [[digits substringWithRange: NSMakeRange(12, 2)] intValue]];
  date = [calendar dateFromComponents: c];
  if (date == nil)
    {
      return nil;
    }

  /* The calendar rolls 13/40 over into a later date; only a name that
   * comes back as itself is a real time. */
  back = [calendar components: units fromDate: date];
  if ([back year] != [c year] || [back month] != [c month] || [back day] != [c day]
      || [back hour] != [c hour] || [back minute] != [c minute]
      || [back second] != [c second])
    {
      return nil;
    }
  return date;
}

@implementation GWRewindSnapshot

- (id)initWithName:(NSString *)name folderPath:(NSString *)folderPath
{
  self = [super init];
  if (self != nil)
    {
      _name = [name copy];
      _folderPath = [folderPath copy];
      _date = [GWRewindDateFromSnapshotName(name) retain];
    }
  return self;
}

- (void)dealloc
{
  [_name release];
  [_folderPath release];
  [_date release];
  [super dealloc];
}

- (NSString *)name
{
  return _name;
}

- (NSDate *)date
{
  return _date;
}

- (BOOL)isRewindSnapshot
{
  return _date != nil;
}

- (NSString *)folderPath
{
  return _folderPath;
}

/* Dated newest first, then the others by name. */
- (NSComparisonResult)compareForRewind:(GWRewindSnapshot *)other
{
  if (_date != nil && [other date] != nil)
    {
      return [[other date] compare: _date];
    }
  if (_date != nil)
    {
      return NSOrderedAscending;
    }
  if ([other date] != nil)
    {
      return NSOrderedDescending;
    }
  return [_name compare: [other name]];
}

@end

static NSString *
snapshotDirectory(NSString *root)
{
  return [[root stringByAppendingPathComponent: @".zfs"]
           stringByAppendingPathComponent: @"snapshot"];
}

static BOOL
isDirectory(NSFileManager *fm, NSString *path)
{
  BOOL dir = NO;

  return [fm fileExistsAtPath: path isDirectory: &dir] && dir;
}

NSString *
GWRewindSnapshotRoot(NSString *path)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSArray *components;
  NSUInteger i;
  id device;
  NSString *current;

  if ([path length] == 0 || [path isAbsolutePath] == NO)
    {
      return nil;
    }
  components = [path pathComponents];
  for (i = 0; i + 1 < [components count]; i++)
    {
      if ([[components objectAtIndex: i] isEqual: @".zfs"]
          && [[components objectAtIndex: i + 1] isEqual: @"snapshot"])
        {
          return nil;
        }
    }

  /* Every ZFS dataset is a file system of its own, so its root is the
   * last folder up on the same device; stopping at the device keeps a disk
   * mounted inside a dataset from borrowing that dataset's snapshots. */
  device = [[fm fileAttributesAtPath: path traverseLink: YES] objectForKey: NSFileSystemNumber];
  if (device == nil)
    {
      return nil;
    }
  current = path;
  while (YES)
    {
      NSString *parent;

      if (isDirectory(fm, snapshotDirectory(current)))
        {
          return current;
        }
      parent = [current stringByDeletingLastPathComponent];
      if ([parent isEqual: current] || [parent length] == 0)
        {
          return nil;
        }
      if ([[[fm fileAttributesAtPath: parent traverseLink: YES]
             objectForKey: NSFileSystemNumber] isEqual: device] == NO)
        {
          return nil;
        }
      current = parent;
    }
}

NSArray *
GWRewindSnapshotsOfFolder(NSString *folder)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = GWRewindSnapshotRoot(folder);
  NSMutableArray *snapshots = [NSMutableArray array];
  NSString *relative;
  NSString *snapshotsDir;
  NSEnumerator *e;
  NSString *name;

  if (root == nil)
    {
      return snapshots;
    }
  relative = [folder substringFromIndex: [root length]];
  snapshotsDir = snapshotDirectory(root);
  e = [[fm directoryContentsAtPath: snapshotsDir] objectEnumerator];
  while ((name = [e nextObject]) != nil)
    {
      NSString *folderPath = [[snapshotsDir stringByAppendingPathComponent: name]
                               stringByAppendingPathComponent: relative];

      /* A folder made after the snapshot was not in it. */
      if (isDirectory(fm, folderPath))
        {
          GWRewindSnapshot *s = [[GWRewindSnapshot alloc] initWithName: name
                                                            folderPath: folderPath];
          [snapshots addObject: s];
          [s release];
        }
    }
  [snapshots sortUsingSelector: @selector(compareForRewind:)];
  return snapshots;
}

NSString *
GWRewindRestorePath(NSString *name, NSString *folder)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *extension = [name pathExtension];
  NSString *base = [name stringByDeletingPathExtension];
  NSString *path = [folder stringByAppendingPathComponent: name];
  int n = 1;

  /* fileExistsAtPath: follows links; a dangling link still takes the name. */
  while ([fm fileAttributesAtPath: path traverseLink: NO] != nil)
    {
      NSString *candidate = (n == 1)
        ? [NSString stringWithFormat: @"%@ (%@)", base, NSLocalizedString(@"restored", @"")]
        : [NSString stringWithFormat: @"%@ (%@ %d)", base, NSLocalizedString(@"restored", @""), n];

      if ([extension length] > 0)
        {
          candidate = [candidate stringByAppendingPathExtension: extension];
        }
      path = [folder stringByAppendingPathComponent: candidate];
      n++;
    }
  return path;
}

NSString *
GWRewindRestoreItem(NSString *snapshotItem, NSString *folder, NSError **error)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *destination;

  if ([fm fileAttributesAtPath: snapshotItem traverseLink: NO] == nil)
    {
      if (error != NULL)
        {
          *error = rewindError([NSString stringWithFormat: NSLocalizedString(@"%@ is not in the snapshot.", @""),
                                                           [snapshotItem lastPathComponent]]);
        }
      return nil;
    }
  destination = GWRewindRestorePath([snapshotItem lastPathComponent], folder);
  if ([fm copyItemAtPath: snapshotItem toPath: destination error: error] == NO)
    {
      return nil;
    }
  return destination;
}

/* The schedule's keys, in the order they are written. */
static NSString *const keyEnabled = @"enabled";
static NSString *const keyFrequency = @"freq";
static NSString *const keyTime = @"at";
static NSString *const keyKeep = @"keep";
static NSString *const keyThin = @"thin";
static NSString *const keyBefore = @"before";
static NSString *const keyLow = @"low";

/* The key of a key=value line, or nil for anything else. */
static NSString *
lineKey(NSString *line)
{
  NSRange eq = [line rangeOfString: @"="];
  NSString *key;

  if (eq.location == NSNotFound)
    {
      return nil;
    }
  key = [[line substringToIndex: eq.location]
          stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
  return [key length] > 0 ? key : nil;
}

/* The value after the =, up to the first character the job does not take
 * in a value (it reads [A-Za-z0-9:]* there). */
static NSString *
lineValue(NSString *line)
{
  NSRange eq = [line rangeOfString: @"="];
  NSString *rest = [[line substringFromIndex: NSMaxRange(eq)]
                     stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceCharacterSet]];
  NSUInteger i;

  for (i = 0; i < [rest length]; i++)
    {
      unichar ch = [rest characterAtIndex: i];

      if (!((ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9')
            || ch == ':'))
        {
          break;
        }
    }
  return [rest substringToIndex: i];
}

static BOOL
isTimeOfDay(NSString *time)
{
  int h;
  int m;

  if ([time length] != 5 || [time characterAtIndex: 2] != ':'
      || allDigits([time substringToIndex: 2]) == NO
      || allDigits([time substringFromIndex: 3]) == NO)
    {
      return NO;
    }
  h = [[time substringToIndex: 2] intValue];
  m = [[time substringFromIndex: 3] intValue];
  return h < 24 && m < 60;
}

@implementation GWRewindSchedule

+ (BOOL)isAvailableForHome:(NSString *)home toolPath:(NSString *)toolPath
{
  return [GWRewindSnapshotRoot(home) isEqual: home]
         && [[NSFileManager defaultManager] isExecutableFileAtPath: toolPath];
}

+ (NSArray *)frequencies
{
  return [NSArray arrayWithObjects: @"15m", @"hourly", @"daily", @"weekly", nil];
}

+ (NSArray *)keepDayChoices
{
  return [NSArray arrayWithObjects: [NSNumber numberWithInt: 7], [NSNumber numberWithInt: 14],
                                    [NSNumber numberWithInt: 30], [NSNumber numberWithInt: 90],
                                    nil];
}

- (id)initWithHome:(NSString *)home
{
  self = [super init];
  if (self != nil)
    {
      NSString *contents;
      NSMutableDictionary *last = [NSMutableDictionary dictionary];
      NSMutableArray *others = [NSMutableArray array];
      NSArray *managed = [NSArray arrayWithObjects: keyEnabled, keyFrequency, keyTime, keyKeep,
                                                    keyThin, keyBefore, keyLow, nil];
      NSEnumerator *e;
      NSString *line;
      NSString *v;

      _home = [home copy];
      contents = [NSString stringWithContentsOfFile: [self schedulePath]
                                           encoding: NSUTF8StringEncoding
                                              error: NULL];
      e = [[contents componentsSeparatedByString: @"\n"] objectEnumerator];
      while ((line = [e nextObject]) != nil)
        {
          NSString *key = lineKey(line);

          if (key != nil && [managed containsObject: key])
            {
              [last setObject: lineValue(line) forKey: key];
            }
          else if ([[line stringByTrimmingCharactersInSet:
                            [NSCharacterSet whitespaceCharacterSet]] length] > 0)
            {
              [others addObject: line];
            }
        }
      _otherLines = [others copy];

      /* The job's own defaults, used whenever the last value is not one
       * it allows. */
      _enabled = [[last objectForKey: keyEnabled] isEqual: @"1"];
      v = [last objectForKey: keyFrequency];
      _frequency = [([[[self class] frequencies] containsObject: v] ? v : @"hourly") copy];
      v = [last objectForKey: keyTime];
      _time = [(isTimeOfDay(v) ? v : @"02:00") copy];
      v = [last objectForKey: keyKeep];
      _keepDays = 14;
      if (v != nil && allDigits(v)
          && [[[self class] keepDayChoices] containsObject:
                                              [NSNumber numberWithInt: [v intValue]]]
          && [v isEqual: [NSString stringWithFormat: @"%d", [v intValue]]])
        {
          _keepDays = [v intValue];
        }
      _thin = [[last objectForKey: keyThin] isEqual: @"0"] == NO;
      _beforeUpdate = [[last objectForKey: keyBefore] isEqual: @"0"] == NO;
      _removeWhenLow = [[last objectForKey: keyLow] isEqual: @"0"] == NO;
    }
  return self;
}

- (void)dealloc
{
  [_home release];
  [_frequency release];
  [_time release];
  [_otherLines release];
  [super dealloc];
}

- (NSString *)rewindDirectory
{
  return [[_home stringByAppendingPathComponent: @"Library"]
           stringByAppendingPathComponent: @"Rewind"];
}

- (NSString *)schedulePath
{
  return [[self rewindDirectory] stringByAppendingPathComponent: @"Schedule"];
}

- (BOOL)isEnabled
{
  return _enabled;
}

- (void)setEnabled:(BOOL)flag
{
  _enabled = flag;
}

- (NSString *)frequency
{
  return _frequency;
}

- (void)setFrequency:(NSString *)frequency
{
  ASSIGNCOPY(_frequency, frequency);
}

- (NSString *)time
{
  return _time;
}

- (void)setTime:(NSString *)time
{
  ASSIGNCOPY(_time, time);
}

- (int)keepDays
{
  return _keepDays;
}

- (void)setKeepDays:(int)days
{
  _keepDays = days;
}

- (BOOL)thinsOut
{
  return _thin;
}

- (void)setThinsOut:(BOOL)flag
{
  _thin = flag;
}

- (BOOL)snapshotsBeforeUpdate
{
  return _beforeUpdate;
}

- (void)setSnapshotsBeforeUpdate:(BOOL)flag
{
  _beforeUpdate = flag;
}

- (BOOL)removesOldestWhenLow
{
  return _removeWhenLow;
}

- (void)setRemovesOldestWhenLow:(BOOL)flag
{
  _removeWhenLow = flag;
}

- (BOOL)makeRewindDirectoryWithError:(NSError **)error
{
  return [[NSFileManager defaultManager] createDirectoryAtPath: [self rewindDirectory]
                                   withIntermediateDirectories: YES
                                                    attributes: nil
                                                         error: error];
}

- (BOOL)writeWithError:(NSError **)error
{
  NSMutableString *contents = [NSMutableString string];
  NSEnumerator *e;
  NSString *line;

  /* The job would quietly fall back to its default for a value it does
   * not allow; saying so here keeps the sheet from showing one thing
   * while the job does another. */
  if ([[[self class] frequencies] containsObject: _frequency] == NO
      || isTimeOfDay(_time) == NO
      || [[[self class] keepDayChoices] containsObject: [NSNumber numberWithInt: _keepDays]] == NO)
    {
      if (error != NULL)
        {
          *error = rewindError(NSLocalizedString(@"The schedule has a value Rewind does not accept.", @""));
        }
      return NO;
    }

  [contents appendFormat: @"%@=%d\n", keyEnabled, _enabled ? 1 : 0];
  [contents appendFormat: @"%@=%@\n", keyFrequency, _frequency];
  [contents appendFormat: @"%@=%@\n", keyTime, _time];
  [contents appendFormat: @"%@=%d\n", keyKeep, _keepDays];
  [contents appendFormat: @"%@=%d\n", keyThin, _thin ? 1 : 0];
  [contents appendFormat: @"%@=%d\n", keyBefore, _beforeUpdate ? 1 : 0];
  [contents appendFormat: @"%@=%d\n", keyLow, _removeWhenLow ? 1 : 0];
  e = [_otherLines objectEnumerator];
  while ((line = [e nextObject]) != nil)
    {
      [contents appendFormat: @"%@\n", line];
    }

  /* Atomically, so the job, which reads it every minute, never sees half
   * a file. */
  return [self makeRewindDirectoryWithError: error]
         && [contents writeToFile: [self schedulePath]
                       atomically: YES
                         encoding: NSUTF8StringEncoding
                            error: error];
}

- (BOOL)requestSnapshotNowWithError:(NSError **)error
{
  return [self makeRewindDirectoryWithError: error]
         && [@"" writeToFile: [[self rewindDirectory] stringByAppendingPathComponent:
                                                         @"SnapshotNow"]
                  atomically: YES
                    encoding: NSUTF8StringEncoding
                       error: error];
}

- (NSDictionary *)status
{
  NSString *contents = [NSString stringWithContentsOfFile:
                                   [[self rewindDirectory] stringByAppendingPathComponent:
                                                             @"Status"]
                                                 encoding: NSUTF8StringEncoding
                                                    error: NULL];
  NSMutableDictionary *status;
  NSEnumerator *e;
  NSString *line;

  if (contents == nil)
    {
      return nil;
    }
  status = [NSMutableDictionary dictionary];
  e = [[contents componentsSeparatedByString: @"\n"] objectEnumerator];
  while ((line = [e nextObject]) != nil)
    {
      NSString *key = lineKey(line);

      if (key != nil)
        {
          NSRange eq = [line rangeOfString: @"="];

          [status setObject: [[line substringFromIndex: NSMaxRange(eq)]
                               stringByTrimmingCharactersInSet:
                                 [NSCharacterSet whitespaceCharacterSet]]
                     forKey: key];
        }
    }
  return status;
}

@end
