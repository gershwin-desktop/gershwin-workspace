/* t_DBKRecordsFile.m - records written through the cache of the fixed and
 * variable length record files come back the same from the cache, from
 * the file after a flush, and after the file is opened again.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import "Testing.h"
#import <Foundation/Foundation.h>

#import <DBKit/DBKFixLenRecordsFile.h>
#import <DBKit/DBKVarLenRecordsFile.h>

static NSData *record(unsigned n, unsigned length)
{
  NSMutableData *data = [NSMutableData dataWithLength: length];
  unsigned char *bytes = [data mutableBytes];
  unsigned i;

  for (i = 0; i < length; i++) {
    bytes[i] = (unsigned char)(n + i);
  }
  return data;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"t_DBKRecordsFile.%d", getpid()]];
  NSFileManager *fm = [NSFileManager defaultManager];

  [fm createDirectoryAtPath: dir withIntermediateDirectories: YES attributes: nil error: NULL];

  START_SET("fixed length records")
    {
      NSString *path = [dir stringByAppendingPathComponent: @"fixed"];
      DBKFixLenRecordsFile *file = [[DBKFixLenRecordsFile alloc] initWithPath: path
                                                                 cacheLength: 3];
      NSNumber *third = [NSNumber numberWithUnsignedLong: 32];
      unsigned i;
      BOOL same = YES;

      [file writeData: record(1, 16) atOffset: [NSNumber numberWithUnsignedLong: 16]];
      [file writeData: record(2, 16) atOffset: [NSNumber numberWithUnsignedLong: 0]];
      PASS([[file dataOfLength: 16 atOffset: [NSNumber numberWithUnsignedLong: 0]]
             isEqual: record(2, 16)], "a cached record reads back");
      PASS([[file offsetForNewData] unsignedLongValue] == 32,
           "new data goes after the last cached record");

      [file writeData: record(3, 16) atOffset: third];
      PASS([[file dataOfLength: 16 atOffset: third] isEqual: record(3, 16)],
           "a full cache is flushed and the record reads from the file");
      [file close];
      RELEASE (file);

      file = [[DBKFixLenRecordsFile alloc] initWithPath: path cacheLength: 3];
      for (i = 0; i < 3; i++) {
        NSNumber *offset = [NSNumber numberWithUnsignedLong: i * 16];
        unsigned n = (i == 0) ? 2 : ((i == 1) ? 1 : 3);

        same = same && [[file dataOfLength: 16 atOffset: offset] isEqual: record(n, 16)];
      }
      PASS(same, "a reopened file holds every record at its offset");
      PASS([[file offsetForNewData] unsignedLongValue] == 48, "and new data goes at its end");
      RELEASE (file);
    }
  END_SET("fixed length records")

  START_SET("variable length records")
    {
      NSString *path = [dir stringByAppendingPathComponent: @"variable"];
      DBKVarLenRecordsFile *file = [[DBKVarLenRecordsFile alloc] initWithPath: path
                                                                 cacheLength: 10];
      NSNumber *short1, *long1, *short2;

      [file setAutoflush: NO];
      short1 = [file writeData: record(1, 5)];
      long1 = [file writeData: record(2, 300)];
      PASS([long1 unsignedLongValue] > [short1 unsignedLongValue] + 5,
           "a record is followed by the next one after its length");
      PASS([[file dataAtOffset: long1] isEqual: record(2, 300)], "a cached record reads back");

      [file flush];
      PASS([[file dataAtOffset: short1] isEqual: record(1, 5)]
           && [[file dataAtOffset: long1] isEqual: record(2, 300)],
           "flushed records read back from the file with their lengths");

      [file deleteDataAtOffset: long1];
      short2 = [file writeData: record(3, 7)];
      PASS([short2 isEqual: long1], "a freed place is used again for data that fits");
      [file flush];
      PASS([[file dataAtOffset: short2] isEqual: record(3, 7)], "and holds the new record");

      {
        NSNumber *big = [file writeData: record(4, 50)];
        NSNumber *small = [file writeData: record(5, 20)];

        [file writeData: record(6, 5)];
        [file flush];
        [file deleteDataAtOffset: big];
        [file deleteDataAtOffset: small];
        PASS([[file writeData: record(7, 10)] isEqual: small],
             "of the freed places the smallest that fits is used");
        PASS([[file writeData: record(8, 40)] isEqual: big], "then the next one that fits");
      }
      RELEASE (file);
    }
  END_SET("variable length records")

  [fm removeItemAtPath: dir error: NULL];
  [arp release];
  return 0;
}
