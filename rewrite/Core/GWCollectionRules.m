/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWCollectionRules.h"
#import "GWLocalization.h"
#import "GWSort.h"

#include <math.h>

@implementation GWTypeSelect {
  NSMutableString *_typed;
  NSTimeInterval _last;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _timeout = 1.0;
    _typed = [NSMutableString string];
  }
  return self;
}

- (void)reset
{
  [_typed setString:@""];
}

- (BOOL)isTypingAtTime:(NSTimeInterval)time
{
  return [_typed length] > 0 && time - _last <= _timeout;
}

- (NSString *)textAfterTyping:(NSString *)characters atTime:(NSTimeInterval)time
{
  if ([characters length] == 0) {
    return nil;
  }
  unichar first = [characters characterAtIndex:0];
  if (first < 0x20 || first == 0x7f || (first >= 0xF700 && first <= 0xF8FF)) {
    return nil;
  }
  if (time - _last > _timeout) {
    [self reset];
  }
  /* A space opening a run is no text; Look Inside takes it (S-CORE-073). */
  if ([_typed length] == 0 && first == ' ') {
    return nil;
  }
  _last = time;
  [_typed appendString:characters];
  return [_typed copy];
}

- (NSUInteger)indexAfterTyping:(NSString *)characters
                        atTime:(NSTimeInterval)time
                       inNames:(NSArray *)names
{
  if ([self textAfterTyping:characters atTime:time] == nil) {
    return NSNotFound;
  }
  if ([names count] == 0) {
    return NSNotFound;
  }
  NSUInteger index = 0;
  for (NSString *name in names) {
    if ([name length] >= [_typed length] &&
        [name compare:_typed
              options:NSCaseInsensitiveSearch
                range:NSMakeRange(0, [_typed length])] == NSOrderedSame) {
      return index;
    }
    index++;
  }
  index = 0;
  for (NSString *name in names) {
    if (GWCompareNames(name, _typed) == NSOrderedDescending) {
      return index;
    }
    index++;
  }
  return [names count] - 1;
}

@end

NSUInteger GWNearestRectInDirection(NSArray *rects, NSUInteger from, NSInteger direction)
{
  if (from >= [rects count]) {
    return NSNotFound;
  }
  NSRect origin = [[rects objectAtIndex:from] rectValue];
  BOOL horizontal = direction == 0 || direction == 1;
  CGFloat sign = (direction == 1 || direction == 3) ? 1 : -1;
  NSUInteger best = NSNotFound;
  CGFloat bestScore = INFINITY;
  NSUInteger index = 0;
  for (NSValue *box in rects) {
    NSRect r = [box rectValue];
    if (index != from) {
      CGFloat along =
          horizontal ? (NSMidX(r) - NSMidX(origin)) * sign : (NSMidY(r) - NSMidY(origin)) * sign;
      CGFloat across =
          horizontal ? fabs(NSMidY(r) - NSMidY(origin)) : fabs(NSMidX(r) - NSMidX(origin));
      BOOL inLine = horizontal ? (NSMinY(r) < NSMaxY(origin) && NSMaxY(r) > NSMinY(origin))
                               : (NSMinX(r) < NSMaxX(origin) && NSMaxX(r) > NSMinX(origin));
      if (along > 0.5) {
        CGFloat score = INFINITY;
        if (inLine) {
          score = along + across * 0.01;
        }
        else if (across <= along) {
          /* After every item in line, and the farther off course the worse. */
          score = 1e6 + along + 2 * across;
        }
        if (score < bestScore) {
          bestScore = score;
          best = index;
        }
      }
    }
    index++;
  }
  return best;
}

@implementation GWIconGrid

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _cellWidth = 96;
    _cellHeight = 96;
    _margin = 8;
    _width = 400;
    _iconOffset = NSMakePoint(48, 36);
  }
  return self;
}

- (NSUInteger)columns
{
  return MAX((NSUInteger)1, (NSUInteger)floor((_width - 2 * _margin) / _cellWidth));
}

- (NSPoint)placeOfCell:(NSUInteger)index
{
  NSUInteger columns = [self columns];
  return NSMakePoint(_margin + (index % columns) * _cellWidth + _iconOffset.x,
                     _margin + (index / columns) * _cellHeight + _iconOffset.y);
}

- (NSUInteger)cellNearestPoint:(NSPoint)point
{
  NSUInteger columns = [self columns];
  CGFloat column = round((point.x - _margin - _iconOffset.x) / _cellWidth);
  CGFloat row = round((point.y - _margin - _iconOffset.y) / _cellHeight);
  column = MIN(MAX(column, 0), (CGFloat)(columns - 1));
  row = MAX(row, 0);
  return (NSUInteger)row * columns + (NSUInteger)column;
}

- (NSArray *)placesForStoredPlaces:(NSArray *)stored
{
  NSUInteger count = [stored count];
  NSPoint *points = malloc((count + 1) * sizeof(NSPoint));
  NSPoint *places = malloc((count + 1) * sizeof(NSPoint));
  for (NSUInteger i = 0; i < count; i++) {
    id entry = [stored objectAtIndex:i];
    points[i] = [entry isKindOfClass:[NSValue class]] ? [entry pointValue] : NSMakePoint(-1, -1);
  }
  [self getPlaces:places forStoredPoints:points count:count];
  NSMutableArray *boxed = [NSMutableArray arrayWithCapacity:count];
  for (NSUInteger i = 0; i < count; i++) {
    [boxed addObject:[NSValue valueWithPoint:places[i]]];
  }
  free(points);
  free(places);
  return boxed;
}

- (void)getPlaces:(NSPoint *)places forStoredPoints:(const NSPoint *)stored count:(NSUInteger)count
{
  /* Which items took a place before the free cells are handed out. */
  BOOL *placed = calloc(count + 1, sizeof(BOOL));
  NSMutableIndexSet *occupied = [NSMutableIndexSet indexSet];
  NSMutableSet *claimed = [NSMutableSet set];
  for (NSUInteger i = 0; stored != NULL && !_arranged && i < count; i++) {
    NSPoint p = stored[i];
    if (p.x < 0 || p.y < 0) {
      continue;
    }
    NSUInteger cell = [self cellNearestPoint:p];
    if (_snapToGrid) {
      places[i] = [self placeOfCell:cell];
      placed[i] = YES;
    }
    else {
      NSValue *box = [NSValue valueWithPoint:p];
      if (![claimed containsObject:box]) {
        [claimed addObject:box];
        places[i] = p;
        placed[i] = YES;
      }
    }
    if (placed[i]) {
      [occupied addIndex:cell];
    }
  }
  NSUInteger next = 0;
  BOOL anyOccupied = [occupied count] > 0;
  for (NSUInteger i = 0; i < count; i++) {
    if (placed[i]) {
      continue;
    }
    while (anyOccupied && [occupied containsIndex:next]) {
      next++;
    }
    places[i] = [self placeOfCell:next];
    next++;
  }
  free(placed);
}

@end

NSString *GWCoreLocalizedString(NSString *key)
{
  return GWLocalizedKey(key);
}

/* A number with one decimal or none, with the decimal separator of the
 * user's locale, as the dates use its formats. */
static NSString *DecimalText(NSString *format, double value)
{
  NSString *text = [NSString stringWithFormat:format, value];
  NSString *separator = [[NSLocale currentLocale] objectForKey:NSLocaleDecimalSeparator];
  if ([separator length] == 0 || [separator isEqualToString:@"."]) {
    return text;
  }
  return [text stringByReplacingOccurrencesOfString:@"." withString:separator];
}

NSString *GWSizeText(unsigned long long bytes)
{
  if (bytes < 1000) {
    if (bytes == 0) {
      return GWLocalized(@"Zero bytes",
                         @"size of an empty file"); /* worded like an empty count (S-VIEW-121) */
    }
    return bytes == 1 ? GWLocalized(@"1 byte", @"size")
                      : [NSString stringWithFormat:GWLocalized(@"%llu bytes", @"size"), bytes];
  }
  if (bytes < 1000000) {
    return [DecimalText(@"%.0f", round(bytes / 1000.0)) stringByAppendingString:@" KB"];
  }
  NSArray *units = @[ @"MB", @"GB", @"TB", @"PB" ];
  double value = bytes / 1e6;
  NSUInteger unit = 0;
  while (value >= 1000 && unit + 1 < [units count]) {
    value /= 1000;
    unit++;
  }
  double tenths = round(value * 10) / 10;
  if (tenths < 10 && fmod(tenths, 1.0) != 0) {
    return [NSString
        stringWithFormat:@"%@ %@", DecimalText(@"%.1f", tenths), [units objectAtIndex:unit]];
  }
  return [NSString
      stringWithFormat:@"%@ %@", DecimalText(@"%.0f", round(value)), [units objectAtIndex:unit]];
}

BOOL GWNameIsUsable(NSString *name)
{
  static NSCharacterSet *refused;
  if (refused == nil) {
    NSMutableCharacterSet *set = [[NSCharacterSet controlCharacterSet] mutableCopy];
    [set addCharactersInString:@"/:"];
    refused = [set copy];
  }
  return [name length] > 0 && ![name isEqualToString:@"."] && ![name isEqualToString:@".."] &&
         strlen([name UTF8String]) <= 255 &&
         [name rangeOfCharacterFromSet:refused].location == NSNotFound;
}

NSString *GWItemCountText(NSUInteger count)
{
  if (count == 0) {
    return GWLocalized(@"Zero items", @"item count");
  }
  return count == 1 ? GWLocalized(@"1 item", @"item count")
                    : [NSString stringWithFormat:GWLocalized(@"%lu items", @"item count"),
                                                 (unsigned long)count];
}

NSString *GWResultCountText(NSUInteger count)
{
  return count == 1 ? GWLocalized(@"1 item", @"item count")
                    : [NSString stringWithFormat:GWLocalized(@"%lu items", @"item count"),
                                                 (unsigned long)count];
}

/* The formatter of a short time (time YES) or a short date.  Making one
 * costs far more than formatting with it, and a list writes a date for
 * every row, so each thread keeps a pair, made again when the locale or
 * the time zone they were made for changed. */
static NSDateFormatter *ShortFormatter(BOOL time)
{
  NSMutableDictionary *store = [[NSThread currentThread] threadDictionary];
  NSString *made = [NSString stringWithFormat:@"%@ %@", [[NSLocale currentLocale] localeIdentifier],
                                              [[NSTimeZone defaultTimeZone] name]];
  NSArray *pair = [store objectForKey:@"GWDateTextFormatters"];
  if (pair == nil || ![[pair objectAtIndex:0] isEqual:made]) {
    NSDateFormatter *times = [[NSDateFormatter alloc] init];
    [times setDateStyle:NSDateFormatterNoStyle];
    [times setTimeStyle:NSDateFormatterShortStyle];
    NSDateFormatter *days = [[NSDateFormatter alloc] init];
    [days setDateStyle:NSDateFormatterShortStyle];
    [days setTimeStyle:NSDateFormatterNoStyle];
    pair = @[ made, times, days ];
    [store setObject:pair forKey:@"GWDateTextFormatters"];
  }
  return [pair objectAtIndex:time ? 1 : 2];
}

/* The date as GWDateText writes it, with or without its time. */
static NSString *DateTextWithTime(NSDate *date, BOOL relative, BOOL withTime)
{
  if (date == nil) {
    return @"--";
  }
  /* Newer locale data puts a narrow space before AM and PM; the list
   * shows a plain one (S-VIEW-118). */
  NSString *time = [[ShortFormatter(YES) stringFromDate:date]
      stringByReplacingOccurrencesOfString:[NSString stringWithFormat:@"%C", (unichar)0x202F]
                                withString:@" "];
  if (relative) {
    NSCalendar *calendar = [NSCalendar currentCalendar];
    unsigned units = NSYearCalendarUnit | NSMonthCalendarUnit | NSDayCalendarUnit;
    NSDate *today = [calendar dateFromComponents:[calendar components:units
                                                             fromDate:[NSDate date]]];
    NSTimeInterval since = [date timeIntervalSinceDate:today];
    NSString *word = nil;
    if (since >= 0 && since < 86400) {
      word = GWLocalized(@"Today", @"relative date");
    }
    else if (since < 0 && since >= -86400) {
      word = GWLocalized(@"Yesterday", @"relative date");
    }
    if (word != nil) {
      return withTime ? [NSString stringWithFormat:@"%@ %@", word, time] : word;
    }
  }
  /* The date and the time joined by a space, never the formatter's comma,
   * as the old app's list shows them (S-VIEW-118). */
  NSString *day = [ShortFormatter(NO) stringFromDate:date];
  return withTime ? [NSString stringWithFormat:@"%@ %@", day, time] : day;
}

NSString *GWDateText(NSDate *date, BOOL relative)
{
  return DateTextWithTime(date, relative, YES);
}

NSString *GWDateTextFitting(NSDate *date, BOOL relative, CGFloat width,
                            CGFloat (^measure)(NSString *text))
{
  /* The whole text, then the day without its time, then the numeric short date. */
  NSString *text = GWDateText(date, relative);
  if (measure(text) <= width) {
    return text;
  }
  text = DateTextWithTime(date, relative, NO);
  if (measure(text) <= width) {
    return text;
  }
  return DateTextWithTime(date, NO, NO);
}
