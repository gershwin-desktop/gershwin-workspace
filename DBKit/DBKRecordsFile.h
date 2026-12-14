/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef DBK_RECORDS_FILE_H
#define DBK_RECORDS_FILE_H

#include <Foundation/Foundation.h>

/* A file of records written through a cache: records wait, sorted by
 * offset, until the cache holds maxlen of them, then go to the file in
 * offset order. Subclasses open the file and decide how a record is laid
 * out on disk. */
@interface DBKRecordsFile: NSObject
{
  NSMutableDictionary *cacheDict;
  NSMutableArray *offsets;
  NSFileHandle *handle;
  unsigned long eof;
  unsigned maxlen;
  BOOL autoflush;
}

- (id)initWithCacheLength:(unsigned)len;

- (void)setAutoflush:(BOOL)value;

- (BOOL)autoflush;

- (void)flushIfNeeded;

- (void)flush;

- (void)writeData:(NSData *)data
         atOffset:(NSNumber *)offset;

/* Where offset goes in the sorted cache; -1 when it is already there. */
- (int)insertionIndexForOffset:(NSNumber *)offset;

/* The bytes written to the file for a cached record. */
- (NSData *)fileDataForRecord:(NSData *)data;

@end

#endif // DBK_RECORDS_FILE_H
