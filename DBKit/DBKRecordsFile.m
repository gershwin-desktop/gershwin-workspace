/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "DBKRecordsFile.h"

@implementation DBKRecordsFile

- (void)dealloc
{
  if (handle) {
    [handle closeFile];
    RELEASE (handle);
  }
  RELEASE (cacheDict);
  RELEASE (offsets);

  [super dealloc];
}

- (id)initWithCacheLength:(unsigned)len
{
  self = [super init];

  if (self) {
    cacheDict = [NSMutableDictionary new];
    offsets = [NSMutableArray new];
    maxlen = len;
    autoflush = YES;
  }

  return self;
}

- (void)setAutoflush:(BOOL)value
{
  autoflush = value;
}

- (BOOL)autoflush
{
  return autoflush;
}

- (void)flushIfNeeded
{
  if (([cacheDict count] >= maxlen) && autoflush) {
    [self flush];
  }
}

- (void)flush
{
  NSUInteger i;

  for (i = 0; i < [offsets count]; i++) {
    CREATE_AUTORELEASE_POOL (arp);
    NSNumber *offset = [offsets objectAtIndex: i];
    unsigned long ofst;

    [handle seekToFileOffset: [offset unsignedLongValue]];
    [handle writeData: [self fileDataForRecord: [cacheDict objectForKey: offset]]];

    ofst = [handle offsetInFile];

    if (ofst > eof) {
      eof = ofst;
    }

    RELEASE (arp);
  }

  [cacheDict removeAllObjects];
  [offsets removeAllObjects];
}

- (void)writeData:(NSData *)data
         atOffset:(NSNumber *)offset
{
  int index = [self insertionIndexForOffset: offset];

  if (index != -1) {
    [offsets insertObject: offset atIndex: index];
  }

  [cacheDict setObject: data forKey: offset];

  [self flushIfNeeded];
}

- (int)insertionIndexForOffset:(NSNumber *)offset
{
  int first = 0;
  int last = [offsets count];

  while (first != last) {
    int pos = (first + last) / 2;
    NSComparisonResult result = [[offsets objectAtIndex: pos] compare: offset];

    if (result == NSOrderedSame) {
      return -1;
    } else if (result == NSOrderedAscending) {
      first = pos + 1;
    } else {
      last = pos;
    }
  }

  return first;
}

- (NSData *)fileDataForRecord:(NSData *)data
{
  return data;
}

@end
