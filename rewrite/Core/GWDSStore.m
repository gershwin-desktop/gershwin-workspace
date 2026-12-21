/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDSStore.h"

/* The file layout constants Finder uses (Q-A-0017, Q-A-0018). */
static const uint32_t RootBlockOffset = 0x1000;
static const uint32_t RootBlockMinimumLog = 11; /* 2048 bytes */
static const uint32_t SuperblockOffset = 0x40;
static const uint32_t SuperblockLog = 5;
static const uint32_t PageSize = 0x1000;
static const uint32_t MinimumNodeLog = 8; /* 256 bytes (Q-A-0020) */
/* Nodes are filled to half a page, as a tree grown by insertion with
 * splits in the middle is, so a big folder gets the depth Finder gives it. */
static const NSUInteger NodeFill = PageSize / 2;
static const uint32_t AllocatorSpaceLog = 31;

static uint32_t ReadWord(const unsigned char *p)
{
  return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | p[3];
}

static void AppendWord(NSMutableData *data, uint32_t word)
{
  unsigned char bytes[4] = {(unsigned char)(word >> 24), (unsigned char)(word >> 16),
                            (unsigned char)(word >> 8), (unsigned char)word};
  [data appendBytes:bytes length:4];
}

static void PutWord(NSMutableData *data, NSUInteger offset, uint32_t word)
{
  unsigned char bytes[4] = {(unsigned char)(word >> 24), (unsigned char)(word >> 16),
                            (unsigned char)(word >> 8), (unsigned char)word};
  [data replaceBytesInRange:NSMakeRange(offset, 4) withBytes:bytes];
}

static uint32_t LogSizeFor(NSUInteger length, uint32_t minimumLog)
{
  uint32_t log = minimumLog;
  while (((NSUInteger)1 << log) < length) {
    log++;
  }
  return log;
}

@implementation GWDSRecord

- (instancetype)initWithName:(NSString *)name
                        code:(NSString *)code
                        type:(NSString *)type
                       value:(NSData *)value
{
  self = [super init];
  if (self != nil) {
    _name = [name copy];
    _code = [code copy];
    _type = [type copy];
    _value = [value copy];
  }
  return self;
}

- (NSData *)blob
{
  if (![_type isEqualToString:@"blob"] || [_value length] < 4) {
    return nil;
  }
  return [_value subdataWithRange:NSMakeRange(4, [_value length] - 4)];
}

/* The bytes of the record as the tree stores it. */
- (NSData *)encoded
{
  NSMutableData *data = [NSMutableData data];
  NSData *name = [_name dataUsingEncoding:NSUTF16BigEndianStringEncoding];
  AppendWord(data, (uint32_t)([name length] / 2));
  [data appendData:name];
  [data appendData:[_code dataUsingEncoding:NSISOLatin1StringEncoding]];
  [data appendData:[_type dataUsingEncoding:NSISOLatin1StringEncoding]];
  [data appendData:_value];
  return data;
}

/* Finder compares names without regard to case, then codes. */
- (NSComparisonResult)compareRecord:(GWDSRecord *)other
{
  NSComparisonResult result = [[_name lowercaseString] compare:[other.name lowercaseString]];
  if (result == NSOrderedSame) {
    result = [_name compare:other.name];
  }
  return result != NSOrderedSame ? result : [_code compare:other.code];
}

@end

/* One node of the tree being written: its records and, for an internal
 * node, the child to the left of each record plus the rightmost child. */
@interface GWDSNode : NSObject
@property (nonatomic, strong) NSMutableArray *records;
@property (nonatomic, strong) NSMutableArray *children; /* GWDSNode, one more than records */
@property (nonatomic) uint32_t identifier;
@end

@implementation GWDSNode
@end

@implementation GWDSStore {
  NSMutableArray *_records;
}

+ (instancetype)storeAtPath:(NSString *)path
{
  NSData *data = [NSData dataWithContentsOfFile:path];
  if (data == nil) {
    BOOL exists = [[NSFileManager defaultManager] fileExistsAtPath:path];
    return exists ? nil : [[self alloc] init];
  }
  return [[self alloc] initWithData:data];
}

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _records = [NSMutableArray array];
  }
  return self;
}

- (instancetype)initWithData:(NSData *)data
{
  self = [self init];
  if (self != nil && ![self parse:data]) {
    return nil;
  }
  return self;
}

#pragma mark - Reading

static NSData *BlockAt(NSData *file, uint32_t address)
{
  uint32_t offset = address & ~0x1fu;
  uint32_t size = 1u << (address & 0x1f);
  if ((unsigned long long)offset + 4 + size > [file length]) {
    return nil;
  }
  return [file subdataWithRange:NSMakeRange(offset + 4, size)];
}

- (BOOL)parse:(NSData *)data
{
  const unsigned char *bytes = [data bytes];
  if ([data length] < 36 || ReadWord(bytes) != 1 || memcmp(bytes + 4, "Bud1", 4) != 0) {
    return NO;
  }
  uint32_t rootOffset = ReadWord(bytes + 8);
  uint32_t rootSize = ReadWord(bytes + 12);
  if ((unsigned long long)rootOffset + 4 + rootSize > [data length] || rootSize < 12) {
    return NO;
  }
  const unsigned char *root = bytes + rootOffset + 4;
  uint32_t count = ReadWord(root);
  NSUInteger tableEnd = 8 + (NSUInteger)((count + 255) / 256) * 256 * 4;
  if (tableEnd + 4 > rootSize) {
    return NO;
  }
  NSMutableArray *addresses = [NSMutableArray arrayWithCapacity:count];
  for (uint32_t i = 0; i < count; i++) {
    [addresses addObject:@(ReadWord(root + 8 + 4 * i))];
  }
  NSUInteger pos = tableEnd;
  uint32_t entries = ReadWord(root + pos);
  pos += 4;
  uint32_t superblockID = UINT32_MAX;
  for (uint32_t i = 0; i < entries; i++) {
    if (pos + 1 > rootSize) {
      return NO;
    }
    NSUInteger length = root[pos++];
    if (pos + length + 4 > rootSize) {
      return NO;
    }
    if (length == 4 && memcmp(root + pos, "DSDB", 4) == 0) {
      superblockID = ReadWord(root + pos + 4);
    }
    pos += length + 4;
  }
  if (superblockID >= count) {
    return NO;
  }
  NSData *superblock = BlockAt(data, [[addresses objectAtIndex:superblockID] unsignedIntValue]);
  if ([superblock length] < 20) {
    return NO;
  }
  uint32_t rootNode = ReadWord([superblock bytes]);
  if (![self walkNode:rootNode file:data addresses:addresses depth:0]) {
    return NO;
  }
  [_records sortUsingSelector:@selector(compareRecord:)];
  return YES;
}

- (BOOL)walkNode:(uint32_t)identifier
            file:(NSData *)file
       addresses:(NSArray *)addresses
           depth:(NSUInteger)depth
{
  /* A damaged file could link nodes into a cycle; no real tree is this deep. */
  if (identifier >= [addresses count] || depth > 32) {
    return NO;
  }
  NSData *node = BlockAt(file, [[addresses objectAtIndex:identifier] unsignedIntValue]);
  if ([node length] < 8) {
    return NO;
  }
  const unsigned char *p = [node bytes];
  NSUInteger length = [node length];
  uint32_t next = ReadWord(p);
  uint32_t count = ReadWord(p + 4);
  NSUInteger pos = 8;
  for (uint32_t i = 0; i < count; i++) {
    if (next != 0) {
      if (pos + 4 > length ||
          ![self walkNode:ReadWord(p + pos) file:file addresses:addresses depth:depth + 1]) {
        return NO;
      }
      pos += 4;
    }
    GWDSRecord *record = [self recordIn:p length:length at:&pos];
    if (record == nil) {
      return NO;
    }
    [_records addObject:record];
  }
  return next == 0 || [self walkNode:next file:file addresses:addresses depth:depth + 1];
}

- (GWDSRecord *)recordIn:(const unsigned char *)p length:(NSUInteger)length at:(NSUInteger *)at
{
  NSUInteger pos = *at;
  if (pos + 4 > length) {
    return nil;
  }
  NSUInteger nameLength = ReadWord(p + pos) * 2;
  pos += 4;
  if (pos + nameLength + 8 > length) {
    return nil;
  }
  NSString *name = [[NSString alloc] initWithBytes:p + pos
                                            length:nameLength
                                          encoding:NSUTF16BigEndianStringEncoding];
  pos += nameLength;
  NSString *code = [[NSString alloc] initWithBytes:p + pos
                                            length:4
                                          encoding:NSISOLatin1StringEncoding];
  NSString *type = [[NSString alloc] initWithBytes:p + pos + 4
                                            length:4
                                          encoding:NSISOLatin1StringEncoding];
  pos += 8;
  NSUInteger valueLength;
  if ([type isEqualToString:@"bool"]) {
    valueLength = 1;
  } else if ([type isEqualToString:@"long"] || [type isEqualToString:@"shor"] ||
             [type isEqualToString:@"type"]) {
    valueLength = 4;
  } else if ([type isEqualToString:@"comp"] || [type isEqualToString:@"dutc"]) {
    valueLength = 8;
  } else if ([type isEqualToString:@"blob"] || [type isEqualToString:@"ustr"]) {
    if (pos + 4 > length) {
      return nil;
    }
    valueLength = 4 + ReadWord(p + pos) * ([type isEqualToString:@"ustr"] ? 2 : 1);
  } else {
    return nil;
  }
  if (name == nil || pos + valueLength > length) {
    return nil;
  }
  NSData *value = [NSData dataWithBytes:p + pos length:valueLength];
  *at = pos + valueLength;
  return [[GWDSRecord alloc] initWithName:name code:code type:type value:value];
}

#pragma mark - Records

- (NSArray *)records
{
  return [_records copy];
}

- (BOOL)isEmpty
{
  return [_records count] == 0;
}

- (NSSet *)names
{
  NSMutableSet *names = [NSMutableSet set];
  for (GWDSRecord *record in _records) {
    [names addObject:record.name];
  }
  return names;
}

/* The records are always kept in the order the file needs, so that order is
 * the index: a binary search finds a record or the place for a new one.  A
 * scan per set made writing a folder of thousands of icon positions
 * quadratic (Q-A-0027).  Finds the first record that does not sort before
 * the probe; sets *found when that record is the probe's own. */
- (NSUInteger)insertionIndexForName:(NSString *)name code:(NSString *)code found:(BOOL *)found
{
  GWDSRecord *probe = [[GWDSRecord alloc] initWithName:name code:code type:nil value:nil];
  NSUInteger low = 0;
  NSUInteger high = [_records count];
  while (low < high) {
    NSUInteger middle = low + (high - low) / 2;
    if ([[_records objectAtIndex:middle] compareRecord:probe] == NSOrderedAscending) {
      low = middle + 1;
    }
    else {
      high = middle;
    }
  }
  *found = low < [_records count] && [[_records objectAtIndex:low]
                                         compareRecord:probe] == NSOrderedSame;
  return low;
}

- (NSUInteger)indexOfName:(NSString *)name code:(NSString *)code
{
  BOOL found = NO;
  NSUInteger index = [self insertionIndexForName:name code:code found:&found];
  return found ? index : NSNotFound;
}

- (GWDSRecord *)recordForName:(NSString *)name code:(NSString *)code
{
  NSUInteger index = [self indexOfName:name code:code];
  return index == NSNotFound ? nil : [_records objectAtIndex:index];
}

- (void)setRecord:(GWDSRecord *)record
{
  BOOL found = NO;
  NSUInteger index = [self insertionIndexForName:record.name code:record.code found:&found];
  if (found) {
    [_records replaceObjectAtIndex:index withObject:record];
  }
  else {
    [_records insertObject:record atIndex:index];
  }
}

- (void)removeRecordsForName:(NSString *)name codes:(NSSet *)codes
{
  NSIndexSet *doomed = [_records indexesOfObjectsPassingTest:^BOOL(GWDSRecord *r, NSUInteger i,
                                                                   BOOL *stop) {
    return [r.name isEqualToString:name] && (codes == nil || [codes containsObject:r.code]);
  }];
  [_records removeObjectsAtIndexes:doomed];
}

#pragma mark - Typed values

- (NSDictionary *)plistForName:(NSString *)name code:(NSString *)code
{
  NSData *blob = [[self recordForName:name code:code] blob];
  if (blob == nil) {
    return nil;
  }
  id plist = [NSPropertyListSerialization propertyListWithData:blob
                                                       options:NSPropertyListImmutable
                                                        format:NULL
                                                         error:NULL];
  return [plist isKindOfClass:[NSDictionary class]] ? plist : nil;
}

- (void)setPlist:(NSDictionary *)plist forName:(NSString *)name code:(NSString *)code
{
  NSData *encoded = [NSPropertyListSerialization dataWithPropertyList:plist
                                                               format:NSPropertyListBinaryFormat_v1_0
                                                              options:0
                                                                error:NULL];
  if (encoded == nil) {
    return;
  }
  NSMutableData *value = [NSMutableData data];
  AppendWord(value, (uint32_t)[encoded length]);
  [value appendData:encoded];
  [self setRecord:[[GWDSRecord alloc] initWithName:name code:code type:@"blob" value:value]];
}

/* A ustr value: the count of UTF-16 units, then the units, big-endian. */
- (NSString *)stringForName:(NSString *)name code:(NSString *)code
{
  GWDSRecord *record = [self recordForName:name code:code];
  NSData *value = record.value;
  if (![record.type isEqualToString:@"ustr"] || [value length] < 4) {
    return nil;
  }
  NSUInteger count = ReadWord([value bytes]);
  if (4 + count * 2 > [value length]) {
    return nil;
  }
  return [[NSString alloc] initWithBytes:(const unsigned char *)[value bytes] + 4
                                  length:count * 2
                                encoding:NSUTF16BigEndianStringEncoding];
}

- (void)setString:(NSString *)value forName:(NSString *)name code:(NSString *)code
{
  NSData *units = [value dataUsingEncoding:NSUTF16BigEndianStringEncoding];
  uint32_t count = (uint32_t)([units length] / 2);
  unsigned char length[4] = {(unsigned char)(count >> 24), (unsigned char)(count >> 16),
                             (unsigned char)(count >> 8), (unsigned char)count};
  NSMutableData *bytes = [NSMutableData dataWithBytes:length length:4];
  [bytes appendData:units];
  [self setRecord:[[GWDSRecord alloc] initWithName:name code:code type:@"ustr" value:bytes]];
}

- (NSString *)typeCodeForName:(NSString *)name code:(NSString *)code
{
  GWDSRecord *record = [self recordForName:name code:code];
  if (![record.type isEqualToString:@"type"] || [record.value length] != 4) {
    return nil;
  }
  return [[NSString alloc] initWithData:record.value encoding:NSISOLatin1StringEncoding];
}

- (void)setTypeCode:(NSString *)value forName:(NSString *)name code:(NSString *)code
{
  NSData *bytes = [value dataUsingEncoding:NSISOLatin1StringEncoding];
  if ([bytes length] != 4) {
    return;
  }
  [self setRecord:[[GWDSRecord alloc] initWithName:name code:code type:@"type" value:bytes]];
}

- (BOOL)getIconLocation:(NSPoint *)point forName:(NSString *)name
{
  NSData *blob = [[self recordForName:name code:@"Iloc"] blob];
  if ([blob length] < 8) {
    return NO;
  }
  const unsigned char *p = [blob bytes];
  *point = NSMakePoint((int32_t)ReadWord(p), (int32_t)ReadWord(p + 4));
  return YES;
}

- (void)setIconLocation:(NSPoint)point forName:(NSString *)name
{
  NSData *old = [[self recordForName:name code:@"Iloc"] blob];
  NSMutableData *blob;
  if ([old length] >= 8) {
    /* Patched in place: trailing bytes another program wrote stay (S-VIEW-037). */
    blob = [old mutableCopy];
  } else {
    static const unsigned char tail[8] = {0xff, 0xff, 0xff, 0xff, 0xff, 0xff, 0x00, 0x00};
    blob = [NSMutableData dataWithLength:8];
    [blob appendBytes:tail length:8];
  }
  /* Whole points, truncated toward zero (S-VIEW-064). */
  PutWord(blob, 0, (uint32_t)(int32_t)point.x);
  PutWord(blob, 4, (uint32_t)(int32_t)point.y);
  NSMutableData *value = [NSMutableData data];
  AppendWord(value, (uint32_t)[blob length]);
  [value appendData:blob];
  [self setRecord:[[GWDSRecord alloc] initWithName:name code:@"Iloc" type:@"blob" value:value]];
}

#pragma mark - Writing

/* Splits one level of the tree into nodes of about NodeFill bytes.  The
 * level is the run records[0..n) with children[0..n] around them (none on
 * the leaf level); every node keeps its share, and the record between two
 * nodes moves up to separate them.  Returns the nodes and fills separators. */
static NSArray *SplitLevel(NSArray *records, NSArray *children, NSMutableArray *separators)
{
  NSMutableArray *nodes = [NSMutableArray array];
  GWDSNode *node = nil;
  NSUInteger used = 0;
  NSUInteger count = [records count];
  for (NSUInteger i = 0; i < count; i++) {
    GWDSRecord *record = [records objectAtIndex:i];
    NSUInteger size = [[record encoded] length] + (children != nil ? 4 : 0);
    if (node == nil) {
      node = [[GWDSNode alloc] init];
      node.records = [NSMutableArray array];
      node.children = children != nil ? [NSMutableArray array] : nil;
      used = 8;
    }
    BOOL full = [node.records count] > 0 && used + size > NodeFill;
    /* The last record cannot separate: no node would follow it. */
    if (full && i + 1 < count) {
      if (children != nil) {
        [node.children addObject:[children objectAtIndex:i]];
      }
      [nodes addObject:node];
      [separators addObject:record];
      node = nil;
      continue;
    }
    if (children != nil) {
      [node.children addObject:[children objectAtIndex:i]];
    }
    [node.records addObject:record];
    used += size;
  }
  if (node == nil) {
    node = [[GWDSNode alloc] init];
    node.records = [NSMutableArray array];
    node.children = children != nil ? [NSMutableArray array] : nil;
  }
  if (children != nil) {
    [node.children addObject:[children lastObject]];
  }
  [nodes addObject:node];
  return nodes;
}

static NSData *EncodeNode(GWDSNode *node)
{
  NSMutableData *data = [NSMutableData data];
  BOOL internal = node.children != nil;
  AppendWord(data, internal ? ((GWDSNode *)[node.children lastObject]).identifier : 0);
  AppendWord(data, (uint32_t)[node.records count]);
  NSUInteger i = 0;
  for (GWDSRecord *record in node.records) {
    if (internal) {
      AppendWord(data, ((GWDSNode *)[node.children objectAtIndex:i]).identifier);
    }
    [data appendData:[record encoded]];
    i++;
  }
  return data;
}

static void CollectNodes(GWDSNode *node, NSMutableArray *all)
{
  [all addObject:node];
  for (GWDSNode *child in node.children) {
    CollectNodes(child, all);
  }
}

/* The free blocks of the buddy allocator around the used ones, so the file
 * is a consistent allocator state for programs that add to it later. */
static void CollectFree(uint32_t offset, uint32_t log, NSArray *used, NSMutableArray *lists)
{
  uint64_t end = (uint64_t)offset + ((uint64_t)1 << log);
  BOOL touched = NO;
  for (NSValue *box in used) {
    NSRange r = [box rangeValue]; /* location = offset, length = log */
    uint64_t usedEnd = (uint64_t)r.location + ((uint64_t)1 << r.length);
    if (r.location == offset && r.length == log) {
      return;
    }
    if (r.location < end && usedEnd > offset) {
      touched = YES;
      break;
    }
  }
  if (!touched) {
    [[lists objectAtIndex:log] addObject:@(offset)];
    return;
  }
  if (log == 0) {
    return;
  }
  CollectFree(offset, log - 1, used, lists);
  CollectFree(offset + (1u << (log - 1)), log - 1, used, lists);
}

- (NSData *)fileData
{
  /* Build the tree bottom up. */
  NSMutableArray *separators = [NSMutableArray array];
  NSArray *level = SplitLevel(_records, nil, separators);
  uint32_t depth = 1;
  while ([level count] > 1) {
    NSArray *records = [separators copy];
    [separators removeAllObjects];
    level = SplitLevel(records, level, separators);
    depth++;
  }
  GWDSNode *rootNode = [level firstObject];
  NSMutableArray *nodes = [NSMutableArray array];
  CollectNodes(rootNode, nodes);
  uint32_t identifier = 2; /* 0 is the root block, 1 the superblock */
  for (GWDSNode *node in nodes) {
    node.identifier = identifier++;
  }

  NSMutableArray *encodedNodes = [NSMutableArray array];
  for (GWDSNode *node in nodes) {
    [encodedNodes addObject:EncodeNode(node)];
  }

  /* Addresses: the root block, the superblock, then each node sized to
   * its content and aligned to its size.  The root block lists the free
   * blocks too, so it grows until that list fits. */
  NSUInteger blockCount = 2 + [nodes count];
  NSMutableArray *addresses = nil;
  NSMutableData *root = nil;
  uint32_t rootLog = RootBlockMinimumLog;
  uint32_t rootOffset = RootBlockOffset;
  uint64_t cursor = 0;
  for (;; rootLog++) {
    rootOffset = MAX(RootBlockOffset, 1u << rootLog);
    addresses = [NSMutableArray array];
    NSMutableArray *used = [NSMutableArray array];
    [used addObject:[NSValue valueWithRange:NSMakeRange(0, SuperblockLog)]]; /* the header */
    [addresses addObject:@(rootOffset | rootLog)];
    [used addObject:[NSValue valueWithRange:NSMakeRange(rootOffset, rootLog)]];
    [addresses addObject:@(SuperblockOffset | SuperblockLog)];
    [used addObject:[NSValue valueWithRange:NSMakeRange(SuperblockOffset, SuperblockLog)]];
    cursor = (uint64_t)rootOffset + (1u << rootLog);
    for (NSData *encoded in encodedNodes) {
      uint32_t log = LogSizeFor([encoded length], MinimumNodeLog);
      uint64_t size = (uint64_t)1 << log;
      cursor = (cursor + size - 1) & ~(size - 1);
      [addresses addObject:@((uint32_t)cursor | log)];
      [used addObject:[NSValue valueWithRange:NSMakeRange((NSUInteger)cursor, log)]];
      cursor += size;
    }
    NSMutableArray *freeLists = [NSMutableArray array];
    for (uint32_t i = 0; i < 32; i++) {
      [freeLists addObject:[NSMutableArray array]];
    }
    CollectFree(0, AllocatorSpaceLog, used, freeLists);
    root = [NSMutableData data];
    AppendWord(root, (uint32_t)blockCount);
    AppendWord(root, 0);
    for (NSNumber *address in addresses) {
      AppendWord(root, [address unsignedIntValue]);
    }
    [root increaseLengthBy:(((blockCount + 255) / 256) * 256 - blockCount) * 4];
    AppendWord(root, 1);
    unsigned char nameLength = 4;
    [root appendBytes:&nameLength length:1];
    [root appendBytes:"DSDB" length:4];
    AppendWord(root, 1);
    for (NSArray *list in freeLists) {
      AppendWord(root, (uint32_t)[list count]);
      for (NSNumber *offset in list) {
        AppendWord(root, [offset unsignedIntValue]);
      }
    }
    if ([root length] <= (1u << rootLog)) {
      break;
    }
  }

  NSMutableData *file = [NSMutableData dataWithLength:(NSUInteger)cursor + 4];
  /* Header: the root block's place twice, then the words Finder leaves
   * after it (Q-A-0019). */
  static const unsigned char tail[12] = {0, 0, 0x10, 0x0c, 0, 0, 0, 0x87, 0, 0, 0x20, 0x0b};
  NSMutableData *header = [NSMutableData data];
  AppendWord(header, 1);
  [header appendBytes:"Bud1" length:4];
  AppendWord(header, rootOffset);
  AppendWord(header, 1u << rootLog);
  AppendWord(header, rootOffset);
  [header appendBytes:tail length:sizeof(tail)];
  [file replaceBytesInRange:NSMakeRange(0, [header length]) withBytes:[header bytes]];

  [file replaceBytesInRange:NSMakeRange(rootOffset + 4, [root length]) withBytes:[root bytes]];

  NSMutableData *superblock = [NSMutableData data];
  AppendWord(superblock, rootNode.identifier);
  AppendWord(superblock, depth - 1);
  AppendWord(superblock, (uint32_t)[_records count]);
  AppendWord(superblock, (uint32_t)[nodes count]);
  AppendWord(superblock, PageSize);
  [file replaceBytesInRange:NSMakeRange(SuperblockOffset + 4, [superblock length])
                  withBytes:[superblock bytes]];

  for (NSUInteger i = 0; i < [encodedNodes count]; i++) {
    NSData *encoded = [encodedNodes objectAtIndex:i];
    uint32_t offset = [[addresses objectAtIndex:i + 2] unsignedIntValue] & ~0x1fu;
    [file replaceBytesInRange:NSMakeRange(offset + 4, [encoded length]) withBytes:[encoded bytes]];
  }
  return file;
}

- (BOOL)writeToPath:(NSString *)path
{
  NSData *data = [self fileData];
  return data != nil && [data writeToFile:path atomically:YES];
}

@end
