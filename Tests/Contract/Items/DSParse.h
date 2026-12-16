/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* DSParse.h - a small, strict reader for the folder-store file format,
 * written for the contract tests from the public description of the format
 * (a buddy-allocated file holding one B-tree of records).  It is a
 * checker, not a library: it reports the layout facts the cards pin (block
 * addresses, node sizes, level count) next to the decoded records. */

#import <Foundation/Foundation.h>

@interface DSRecord : NSObject
{
@public
  NSString *_name;
  NSString *_code;
  NSString *_type;
  NSData *_value; /* the raw bytes after the type code */
  NSData *_raw;   /* the whole record as stored */
}
@property(readonly, retain) NSString *name;
@property(readonly, retain) NSString *code;
@property(readonly, retain) NSString *type;
@property(readonly, retain) NSData *value;
@property(readonly, retain) NSData *raw;
/* The payload of a "blob" record without its length word, else nil. */
- (NSData *)blob;
- (uint32_t)longValue;
@end

@interface DSFile : NSObject
{
  NSData *_data;
  NSArray *_records;
  NSMutableArray *_nodeSizes; /* NSNumber per tree node, in visiting order */
  NSMutableArray *_nodeBlocks;
  NSUInteger _depth;
  uint32_t _rootNode;
  uint32_t _levels;
  uint32_t _recordCount;
  uint32_t _nodeCount;
  uint32_t _pageSize;
  uint32_t _rootBlockOffset;
  uint32_t _rootBlockSize;
  uint32_t _superblockAddress;
  uint32_t _superblockOffset;
  BOOL _sorted;
  NSString *_problem;
}
/* nil when the file is missing or not a store; -problem then explains. */
+ (DSFile *)fileAtPath:(NSString *)path;
+ (DSFile *)fileWithData:(NSData *)data;
- (NSData *)data;
- (NSArray *)records; /* DSRecord, in tree order */
- (DSRecord *)recordNamed:(NSString *)name code:(NSString *)code;
- (NSArray *)recordsNamed:(NSString *)name;
- (NSString *)problem;
- (NSUInteger)depth;                    /* 1 for a leaf-only tree */
- (uint32_t)levels;                     /* the superblock's level word */
- (uint32_t)recordCountWord;            /* the superblock's record count */
- (uint32_t)nodeCountWord;
- (uint32_t)pageSizeWord;
- (uint32_t)rootBlockOffset;            /* where the allocator's root block lives */
- (uint32_t)rootBlockSize;
- (uint32_t)superblockOffset;           /* file offset of the tree's superblock */
- (uint32_t)superblockSize;
- (NSArray *)nodeContentSizes;           /* bytes used by each node, same order */
- (NSArray *)nodeSizes;                 /* byte size of every tree node block */
- (NSUInteger)internalNodeCount;
- (BOOL)rightmostChildrenAreInNextWord; /* every internal node's last child came from it */
- (BOOL)recordsSorted;                  /* in-order walk yields ascending (name, code) */
/* The 16 bytes at file offset 0x10 ... 0x1f. */
- (NSData *)headerTail;
@end

/* Building crafted stores for tests (one leaf node, records in the order
 * given, which the caller sorts). */
@interface DSFile (Builder)
+ (NSData *)ustrValue:(NSString *)string;
+ (NSData *)blobValue:(NSData *)payload;
+ (NSData *)rawRecordNamed:(NSString *)name code:(NSString *)code type:(NSString *)type value:(NSData *)value;
+ (NSData *)storeWithRawRecords:(NSArray *)raws;
@end
