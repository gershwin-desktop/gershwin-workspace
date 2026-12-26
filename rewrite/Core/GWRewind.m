/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWRewind.h"
#import "GWClassicFile.h"
#import "GWLocalization.h"
#import "GWOperation.h"
#import "GWStallGuard.h"

#include <sys/stat.h>

NSString *const GWRewindJobPath = @"/usr/libexec/nextbsd/rewind";

static NSString *const SnapshotFolder = @".zfs/snapshot";
static NSString *const DatedPrefix = @"rewind-";

static BOOL IsDirectory(NSString *path)
{
  BOOL directory = NO;
  return [[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&directory] && directory;
}

static NSString *SnapshotRootOfStandardPath(NSString *path);

NSString *GWRewindSnapshotRoot(NSString *folder)
{
  if ([folder length] == 0 || ![folder isAbsolutePath]) {
    return nil;
  }
  NSString *path = [folder stringByStandardizingPath];
  NSArray *components = [path pathComponents];
  for (NSUInteger i = 0; i + 1 < [components count]; i++) {
    /* Snapshots are read-only and have no snapshots of their own. */
    if ([[components objectAtIndex:i] isEqualToString:@".zfs"] &&
        [[components objectAtIndex:i + 1] isEqualToString:@"snapshot"]) {
      return nil;
    }
  }
  /* Asked while the Go menu is updated; a share that does not answer has
   * no snapshots to offer rather than a menu that does not open. */
  NSString *root = nil;
  [GWStallGuard
      performWork:^id {
        return SnapshotRootOfStandardPath(path);
      }
          forPath:path
           result:&root
             late:nil];
  return root;
}

static NSString *SnapshotRootOfStandardPath(NSString *path)
{
  struct stat st;
  if (stat([path fileSystemRepresentation], &st) != 0) {
    return nil;
  }
  dev_t device = st.st_dev;
  /* Staying on the folder's own file system keeps a disk mounted inside a
   * dataset from borrowing that dataset's snapshots. */
  while (![path isEqualToString:@"/"]) {
    if (stat([path fileSystemRepresentation], &st) != 0 || st.st_dev != device) {
      return nil;
    }
    if (IsDirectory([path stringByAppendingPathComponent:SnapshotFolder])) {
      return path;
    }
    path = [path stringByDeletingLastPathComponent];
  }
  return nil;
}

NSDate *GWRewindDateOfSnapshotName(NSString *name)
{
  if ([name length] != 22 || ![name hasPrefix:DatedPrefix] || [name characterAtIndex:15] != '-') {
    return nil;
  }
  NSCharacterSet *digits = [NSCharacterSet decimalDigitCharacterSet];
  for (NSUInteger i = 7; i < 22; i++) {
    if (i != 15 && ![digits characterIsMember:[name characterAtIndex:i]]) {
      return nil;
    }
  }
  NSInteger values[6];
  NSUInteger starts[6] = { 7, 11, 13, 16, 18, 20 };
  NSUInteger lengths[6] = { 4, 2, 2, 2, 2, 2 };
  for (NSUInteger i = 0; i < 6; i++) {
    values[i] = [[name substringWithRange:NSMakeRange(starts[i], lengths[i])] integerValue];
  }
  NSDateComponents *parts = [[NSDateComponents alloc] init];
  [parts setYear:values[0]];
  [parts setMonth:values[1]];
  [parts setDay:values[2]];
  [parts setHour:values[3]];
  [parts setMinute:values[4]];
  [parts setSecond:values[5]];
  NSCalendar *calendar = [NSCalendar currentCalendar];
  NSDate *date = [calendar dateFromComponents:parts];
  if (date == nil) {
    return nil;
  }
  /* The calendar rolls a month 13 or a minute 60 over; reading the date
   * back tells a real time from one that was rolled over. */
  NSDateComponents *back =
      [calendar components:NSYearCalendarUnit | NSMonthCalendarUnit | NSDayCalendarUnit |
                           NSHourCalendarUnit | NSMinuteCalendarUnit | NSSecondCalendarUnit
                  fromDate:date];
  if ([back year] != values[0] || [back month] != values[1] || [back day] != values[2] ||
      [back hour] != values[3] || [back minute] != values[4] || [back second] != values[5]) {
    return nil;
  }
  return date;
}

static NSString *LocalDateText(NSDate *date)
{
  NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
  [formatter setDateStyle:NSDateFormatterMediumStyle];
  [formatter setTimeStyle:NSDateFormatterShortStyle];
  return [formatter stringFromDate:date];
}

@implementation GWRewindSnapshot

- (instancetype)initWithName:(NSString *)name folderPath:(NSString *)folderPath
{
  self = [super init];
  if (self != nil) {
    _name = [name copy];
    _folderPath = [folderPath copy];
    _date = GWRewindDateOfSnapshotName(name);
  }
  return self;
}

- (NSString *)title
{
  return _date != nil ? LocalDateText(_date) : _name;
}

@end

NSArray *GWRewindSnapshotsOfFolder(NSString *folder)
{
  NSString *root = GWRewindSnapshotRoot(folder);
  if (root == nil) {
    return @[];
  }
  NSString *path = [folder stringByStandardizingPath];
  NSString *relative =
      [path length] > [root length] ? [path substringFromIndex:[root length] + 1] : @"";
  if ([root isEqualToString:@"/"]) {
    relative = [path substringFromIndex:1];
  }
  NSString *directory = [root stringByAppendingPathComponent:SnapshotFolder];
  NSMutableArray *found = [NSMutableArray array];
  for (NSString *name in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:directory
                                                                             error:NULL]) {
    NSString *copy =
        [[directory stringByAppendingPathComponent:name] stringByAppendingPathComponent:relative];
    /* A snapshot taken before the folder existed has nothing to show. */
    if (IsDirectory(copy)) {
      [found addObject:[[GWRewindSnapshot alloc] initWithName:name folderPath:copy]];
    }
  }
  [found sortUsingComparator:^NSComparisonResult(GWRewindSnapshot *a, GWRewindSnapshot *b) {
    if ((a.date != nil) != (b.date != nil)) {
      return a.date != nil ? NSOrderedAscending : NSOrderedDescending;
    }
    if (a.date != nil && ![a.date isEqualToDate:b.date]) {
      return [b.date compare:a.date];
    }
    return [a.name compare:b.name options:NSLiteralSearch];
  }];
  return found;
}

NSArray *GWRewindItemNames(NSString *snapshotFolder)
{
  NSMutableArray *names = [NSMutableArray array];
  for (NSString *name in [[NSFileManager defaultManager] contentsOfDirectoryAtPath:snapshotFolder
                                                                             error:NULL]) {
    if (![name hasPrefix:@"."]) {
      [names addObject:name];
    }
  }
  return [names sortedArrayUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
}

/* An entry of any kind takes a name, a dangling link too. */
static BOOL EntryExists(NSString *path)
{
  struct stat st;
  return lstat([path fileSystemRepresentation], &st) == 0;
}

NSString *GWRewindRestorePath(NSString *name, NSString *folder)
{
  if (!EntryExists([folder stringByAppendingPathComponent:name])) {
    return [folder stringByAppendingPathComponent:name];
  }
  NSString *spare = GWNumberedName(name, @" (restored)", @" (restored %lu)", ^BOOL(NSString *each) {
    return EntryExists([folder stringByAppendingPathComponent:each]);
  });
  return [folder stringByAppendingPathComponent:spare];
}

NSString *GWRewindRestoreItem(NSString *name, NSString *snapshotFolder, NSString *folder,
                              NSString **error)
{
  NSString *source = [snapshotFolder stringByAppendingPathComponent:name];
  if (!EntryExists(source)) {
    if (error != NULL) {
      *error = [NSString stringWithFormat:@"%@ is not in the snapshot.", name];
    }
    return nil;
  }
  NSString *target = GWRewindRestorePath(name, folder);
  NSError *failure = nil;
  NSFileManager *files = [NSFileManager defaultManager];
  if (![files copyItemAtPath:source toPath:target error:&failure]) {
    /* The name was free before the copy, so whatever is there now is
     * Rewind's own half copy (S-VIEW-358). */
    if (EntryExists(target)) {
      [files removeItemAtPath:target error:NULL];
    }
    if (error != NULL) {
      *error = [failure localizedDescription] ?: @"The item could not be copied.";
    }
    return nil;
  }
  (void)GWCarryClassicHelpers(source, target, NO);
  return target;
}

#pragma mark - Schedule

static NSString *const ScheduleKeys = @"enabled freq at keep thin before low";

static NSString *Trimmed(NSString *text)
{
  return [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
}

/* KEY=VALUE lines, the last line of a key counting; lines that are not of
 * that form are left to the caller through other. */
static NSDictionary *ReadPairs(NSString *path, BOOL cut, NSMutableArray *other)
{
  NSString *text = [NSString stringWithContentsOfFile:path
                                             encoding:NSUTF8StringEncoding
                                                error:NULL];
  if (text == nil) {
    return nil;
  }
  NSMutableCharacterSet *allowed = [NSMutableCharacterSet alphanumericCharacterSet];
  [allowed addCharactersInString:@":"];
  NSArray *known = [ScheduleKeys componentsSeparatedByString:@" "];
  NSMutableDictionary *pairs = [NSMutableDictionary dictionary];
  for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
    if ([Trimmed(line) length] == 0) {
      continue;
    }
    NSRange equals = [line rangeOfString:@"="];
    NSString *key =
        equals.location == NSNotFound ? nil : Trimmed([line substringToIndex:equals.location]);
    if (key == nil || (cut && ![known containsObject:key])) {
      [other addObject:line];
      continue;
    }
    NSString *value = Trimmed([line substringFromIndex:equals.location + 1]);
    if (cut) {
      /* The job stops reading a value at the first character it does not
       * expect, so "07:30 sharp" is 07:30 to it. */
      NSRange stop = [value rangeOfCharacterFromSet:[allowed invertedSet]];
      if (stop.location != NSNotFound) {
        value = [value substringToIndex:stop.location];
      }
    }
    [pairs setObject:value forKey:key];
  }
  return pairs;
}

static BOOL IsTime(NSString *time)
{
  if ([time length] != 5 || [time characterAtIndex:2] != ':') {
    return NO;
  }
  NSCharacterSet *digits = [NSCharacterSet decimalDigitCharacterSet];
  for (NSUInteger i = 0; i < 5; i++) {
    if (i != 2 && ![digits characterIsMember:[time characterAtIndex:i]]) {
      return NO;
    }
  }
  return [[time substringToIndex:2] integerValue] < 24 &&
         [[time substringFromIndex:3] integerValue] < 60;
}

@implementation GWRewindSchedule {
  NSString *_home;
  NSArray *_otherLines;
}

+ (BOOL)isAvailableForHome:(NSString *)home jobPath:(NSString *)jobPath
{
  return [GWRewindSnapshotRoot(home) isEqualToString:[home stringByStandardizingPath]] &&
         [[NSFileManager defaultManager] isExecutableFileAtPath:jobPath];
}

+ (NSArray *)frequencies
{
  return @[ @"15m", @"hourly", @"daily", @"weekly" ];
}

+ (NSArray *)keepChoices
{
  return @[ @7, @14, @30, @90 ];
}

- (NSString *)folder
{
  return [_home stringByAppendingPathComponent:@"Library/Rewind"];
}

- (instancetype)initWithHome:(NSString *)home
{
  self = [super init];
  if (self == nil) {
    return nil;
  }
  _home = [home copy];
  NSMutableArray *other = [NSMutableArray array];
  NSDictionary *pairs =
      ReadPairs([[self folder] stringByAppendingPathComponent:@"Schedule"], YES, other) ?: @{};
  _otherLines = [other copy];
  /* A value the job does not allow means its default, as the job reads it. */
  _enabled = [[pairs objectForKey:@"enabled"] isEqualToString:@"1"];
  NSString *frequency = [pairs objectForKey:@"freq"];
  _frequency = [[[self class] frequencies] containsObject:frequency] ? frequency : @"hourly";
  NSString *time = [pairs objectForKey:@"at"];
  _time = IsTime(time) ? time : @"02:00";
  NSString *keep = [pairs objectForKey:@"keep"];
  _keepDays = [@[ @"7", @"14", @"30", @"90" ] containsObject:keep] ? [keep integerValue] : 14;
  _thin = ![[pairs objectForKey:@"thin"] isEqualToString:@"0"];
  _beforeUpdate = ![[pairs objectForKey:@"before"] isEqualToString:@"0"];
  _removeWhenLow = ![[pairs objectForKey:@"low"] isEqualToString:@"0"];
  return self;
}

- (BOOL)isValid
{
  return [[[self class] frequencies] containsObject:_frequency] && IsTime(_time) &&
         [[[self class] keepChoices] containsObject:@(_keepDays)];
}

- (BOOL)writeData:(NSData *)data toName:(NSString *)name error:(NSString **)error
{
  NSError *failure = nil;
  /* The job reads the folder every minute: a file is only ever replaced
   * whole, never seen half written. */
  if (![[NSFileManager defaultManager] createDirectoryAtPath:[self folder]
                                 withIntermediateDirectories:YES
                                                  attributes:nil
                                                       error:&failure] ||
      ![data writeToFile:[[self folder] stringByAppendingPathComponent:name]
                 options:NSDataWritingAtomic
                   error:&failure]) {
    if (error != NULL) {
      *error = [failure localizedDescription];
    }
    return NO;
  }
  return YES;
}

- (BOOL)writeWithError:(NSString **)error
{
  if (![self isValid]) {
    if (error != NULL) {
      *error = @"The schedule has a value Rewind does not accept.";
    }
    return NO;
  }
  NSMutableString *text = [NSMutableString
      stringWithFormat:@"enabled=%d\nfreq=%@\nat=%@\nkeep=%ld\nthin=%d\nbefore=%d\nlow=%d\n",
                       _enabled ? 1 : 0, _frequency, _time, (long)_keepDays, _thin ? 1 : 0,
                       _beforeUpdate ? 1 : 0, _removeWhenLow ? 1 : 0];
  for (NSString *line in _otherLines) {
    [text appendFormat:@"%@\n", line];
  }
  return [self writeData:[text dataUsingEncoding:NSUTF8StringEncoding]
                  toName:@"Schedule"
                   error:error];
}

- (BOOL)requestSnapshotNowWithError:(NSString **)error
{
  return [self writeData:[NSData data] toName:@"SnapshotNow" error:error];
}

- (NSDictionary *)status
{
  return ReadPairs([[self folder] stringByAppendingPathComponent:@"Status"], NO, nil);
}

+ (NSString *)textForStatus:(NSDictionary *)status
{
  if (status == nil) {
    return @"";
  }
  NSInteger count = [[status objectForKey:@"count"] integerValue];
  NSString *snapshots =
      count == 1 ? @"1 snapshot" : [NSString stringWithFormat:@"%ld snapshots", (long)count];
  NSString *used = [NSString
      stringWithFormat:@"%.1f MB", [[status objectForKey:@"used"] doubleValue] / 1048576.0];
  NSDate *latest = GWRewindDateOfSnapshotName([status objectForKey:@"latest"]);
  if (latest != nil) {
    return [NSString stringWithFormat:@"%@, the latest from %@, using %@.", snapshots,
                                      LocalDateText(latest), used];
  }
  return [NSString stringWithFormat:@"%@, using %@.", snapshots, used];
}

@end

#pragma mark - Activity

@implementation GWRewindActivity

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _status = @"";
  }
  return self;
}

- (BOOL)isBusy
{
  return _listing || _restoring;
}

/* A running restore owns the line, then a running listing; otherwise the
 * last activity to end leaves its text. */
- (void)listingStarted
{
  _listing = YES;
  if (!_restoring) {
    _status = GWLocalized(@"Looking for snapshots...", @"Rewind status");
  }
}

- (void)listingEndedWithCount:(NSUInteger)snapshots
{
  _listing = NO;
  if (!_restoring) {
    _status = snapshots > 0
                  ? @""
                  : GWLocalized(@"No snapshot has this folder in it yet.", @"Rewind status");
  }
}

- (void)restoreStarted
{
  _restoring = YES;
  _status = GWLocalized(@"Restoring...", @"Rewind status");
}

- (void)restoreEndedWithCount:(NSUInteger)restored
{
  _restoring = NO;
  if (_listing) {
    _status = GWLocalized(@"Looking for snapshots...", @"Rewind status");
  }
  else {
    _status = restored == 1
                  ? @"1 item restored."
                  : [NSString stringWithFormat:@"%lu items restored.", (unsigned long)restored];
  }
}

@end
