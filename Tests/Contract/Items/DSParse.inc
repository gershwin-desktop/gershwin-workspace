/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Included by the tests that need it: gnustep-tests would build a .m here as a test. */
#import "DSParse.h"

static uint32_t be32(const unsigned char *p)
{
  return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | p[3];
}

@implementation DSRecord
@synthesize name = _name, code = _code, type = _type, value = _value, raw = _raw;

- (void)dealloc
{
  [_name release];
  [_code release];
  [_type release];
  [_value release];
  [_raw release];
  [super dealloc];
}

- (NSData *)blob
{
  if (![_type isEqual: @"blob"] || [_value length] < 4)
    {
      return nil;
    }
  return [_value subdataWithRange: NSMakeRange(4, [_value length] - 4)];
}

- (uint32_t)longValue
{
  if ([_value length] < 4)
    {
      return 0;
    }
  return be32([_value bytes]);
}
@end

@interface DSFile ()
- (BOOL)parse;
- (BOOL)walkNode:(uint32_t)ident level:(NSUInteger)level;
- (BOOL)readRecord:(const unsigned char *)p length:(NSUInteger)len at:(NSUInteger *)at;
@end

@implementation DSFile
{
  /* block table: address word per block id */
  NSMutableArray *_addresses;
  NSMutableArray *_all;
  NSMutableArray *_rightmost;
  BOOL _rightmostOK;
  NSUInteger _internalCount;
  NSMutableArray *_nodeContent;
  DSRecord *_lastRecord;
}

+ (DSFile *)fileAtPath:(NSString *)path
{
  NSData *d = [NSData dataWithContentsOfFile: path];

  return d == nil ? nil : [self fileWithData: d];
}

+ (DSFile *)fileWithData:(NSData *)data
{
  DSFile *f = [[[DSFile alloc] init] autorelease];

  f->_data = [data retain];
  f->_nodeSizes = [NSMutableArray new];
  f->_nodeBlocks = [NSMutableArray new];
  f->_nodeContent = [NSMutableArray new];
  f->_addresses = [NSMutableArray new];
  f->_all = [NSMutableArray new];
  f->_rightmost = [NSMutableArray new];
  f->_rightmostOK = YES;
  f->_sorted = YES;
  if (![f parse])
    {
      return f; /* -problem is set; -records is empty */
    }
  return f;
}

- (void)dealloc
{
  [_data release];
  [_nodeSizes release];
  [_nodeBlocks release];
  [_nodeContent release];
  [_addresses release];
  [_all release];
  [_rightmost release];
  [_problem release];
  [super dealloc];
}

- (BOOL)fail:(NSString *)why
{
  if (_problem == nil)
    {
      _problem = [why retain];
    }
  return NO;
}

/* Block bytes for an address word: offset in the high bits, log2 size in the low five. */
- (NSData *)blockForAddress:(uint32_t)addr
{
  uint32_t off = addr & ~0x1fu;
  uint32_t size = 1u << (addr & 0x1f);

  if ((unsigned long long)off + 4 + size > [_data length])
    {
      return nil;
    }
  return [_data subdataWithRange: NSMakeRange(off + 4, size)];
}

- (NSData *)blockWithID:(uint32_t)ident
{
  if (ident >= [_addresses count])
    {
      return nil;
    }
  return [self blockForAddress: (uint32_t)[[_addresses objectAtIndex: ident] unsignedIntValue]];
}

- (BOOL)parse
{
  const unsigned char *b = [_data bytes];
  NSUInteger n = [_data length];
  const unsigned char *r;
  uint32_t count, i, pos, tocCount, sb = 0;
  BOOL haveSuper = NO;
  NSData *sup;

  if (n < 0x40 || b[0] != 0 || b[1] != 0 || b[2] != 0 || b[3] != 1 || memcmp(b + 4, "Bud1", 4) != 0)
    {
      return [self fail: @"not a store file (magic)"];
    }
  _rootBlockOffset = be32(b + 8);
  _rootBlockSize = be32(b + 12);
  if (be32(b + 16) != _rootBlockOffset)
    {
      return [self fail: @"the two root offsets differ"];
    }
  if ((unsigned long long)_rootBlockOffset + 4 + _rootBlockSize > n)
    {
      return [self fail: @"root block outside the file"];
    }
  r = b + _rootBlockOffset + 4;
  count = be32(r);
  pos = 8;
  for (i = 0; i < count; i++)
    {
      [_addresses addObject: [NSNumber numberWithUnsignedInt: be32(r + pos)]];
      pos += 4;
    }
  /* The address table is padded to a multiple of 256 entries. */
  pos = 8 + ((count + 255) / 256) * 256 * 4;
  if (pos + 4 > _rootBlockSize)
    {
      return [self fail: @"table of contents outside the root block"];
    }
  tocCount = be32(r + pos);
  pos += 4;
  for (i = 0; i < tocCount; i++)
    {
      uint32_t len;

      if (pos + 1 > _rootBlockSize)
        {
          return [self fail: @"table of contents truncated"];
        }
      len = r[pos];
      pos += 1;
      if (pos + len + 4 > _rootBlockSize)
        {
          return [self fail: @"table of contents truncated"];
        }
      if (len == 4 && memcmp(r + pos, "DSDB", 4) == 0)
        {
          sb = be32(r + pos + 4);
          haveSuper = YES;
        }
      pos += len + 4;
    }
  if (!haveSuper || sb >= count)
    {
      return [self fail: @"no DSDB entry"];
    }
  _superblockAddress = (uint32_t)[[_addresses objectAtIndex: sb] unsignedIntValue];
  _superblockOffset = _superblockAddress & ~0x1fu;
  sup = [self blockForAddress: _superblockAddress];
  if ([sup length] < 20)
    {
      return [self fail: @"superblock too small"];
    }
  r = [sup bytes];
  _rootNode = be32(r);
  _levels = be32(r + 4);
  _recordCount = be32(r + 8);
  _nodeCount = be32(r + 12);
  _pageSize = be32(r + 16);
  _depth = 0;
  if (![self walkNode: _rootNode level: 1])
    {
      return NO;
    }
  _records = [_all copy];
  return YES;
}

- (BOOL)walkNode:(uint32_t)ident level:(NSUInteger)level
{
  NSData *blk = [self blockWithID: ident];
  const unsigned char *p;
  NSUInteger len, pos;
  uint32_t next, cnt, i;

  if (blk == nil || [blk length] < 8 || level > 40)
    {
      return [self fail: [NSString stringWithFormat: @"bad node %u", ident]];
    }
  if (level > _depth)
    {
      _depth = level;
    }
  [_nodeSizes addObject: [NSNumber numberWithUnsignedInteger: [blk length]]];
  [_nodeBlocks addObject: [NSNumber numberWithUnsignedInt: ident]];
  NSUInteger slot = [_nodeContent count];
  [_nodeContent addObject: [NSNumber numberWithUnsignedInteger: 0]];
  p = [blk bytes];
  len = [blk length];
  next = be32(p);
  cnt = be32(p + 4);
  pos = 8;
  if (next != 0)
    {
      _internalCount++;
    }
  for (i = 0; i < cnt; i++)
    {
      if (next != 0)
        {
          if (pos + 4 > len)
            {
              return [self fail: @"internal node truncated"];
            }
          if (![self walkNode: be32(p + pos) level: level + 1])
            {
              return NO;
            }
          pos += 4;
        }
      if (![self readRecord: p length: len at: &pos])
        {
          return NO;
        }
    }
  [_nodeContent replaceObjectAtIndex: slot withObject: [NSNumber numberWithUnsignedInteger: pos]];
  if (next != 0)
    {
      [_rightmost addObject: [NSNumber numberWithUnsignedInt: next]];
      if (![self walkNode: next level: level + 1])
        {
          return NO;
        }
    }
  return YES;
}

- (BOOL)readRecord:(const unsigned char *)p length:(NSUInteger)len at:(NSUInteger *)at
{
  NSUInteger pos = *at, start = pos;
  uint32_t nl, vl = 0;
  NSString *name, *code, *type;
  DSRecord *rec;

  if (pos + 4 > len)
    {
      return [self fail: @"record truncated"];
    }
  nl = be32(p + pos);
  pos += 4;
  if (pos + (NSUInteger)nl * 2 + 8 > len)
    {
      return [self fail: @"record name truncated"];
    }
  name = [[[NSString alloc] initWithBytes: p + pos length: nl * 2 encoding: NSUTF16BigEndianStringEncoding] autorelease];
  pos += nl * 2;
  code = [[[NSString alloc] initWithBytes: p + pos length: 4 encoding: NSISOLatin1StringEncoding] autorelease];
  type = [[[NSString alloc] initWithBytes: p + pos + 4 length: 4 encoding: NSISOLatin1StringEncoding] autorelease];
  pos += 8;
  if ([type isEqual: @"bool"])
    {
      vl = 1;
    }
  else if ([type isEqual: @"long"] || [type isEqual: @"shor"] || [type isEqual: @"type"])
    {
      vl = 4;
    }
  else if ([type isEqual: @"comp"] || [type isEqual: @"dutc"])
    {
      vl = 8;
    }
  else if ([type isEqual: @"blob"])
    {
      if (pos + 4 > len)
        {
          return [self fail: @"blob truncated"];
        }
      vl = 4 + be32(p + pos);
    }
  else if ([type isEqual: @"ustr"])
    {
      if (pos + 4 > len)
        {
          return [self fail: @"ustr truncated"];
        }
      vl = 4 + be32(p + pos) * 2;
    }
  else
    {
      return [self fail: [NSString stringWithFormat: @"unknown record type %@", type]];
    }
  if (pos + vl > len)
    {
      return [self fail: @"record value truncated"];
    }
  rec = [[[DSRecord alloc] init] autorelease];
  rec->_name = [name retain];
  rec->_code = [code retain];
  rec->_type = [type retain];
  rec->_value = [[NSData alloc] initWithBytes: p + pos length: vl];
  rec->_raw = [[NSData alloc] initWithBytes: p + start length: pos + vl - start];
  *at = pos + vl;
  if (_lastRecord != nil)
    {
      NSComparisonResult c = [[_lastRecord.name lowercaseString] compare: [name lowercaseString]];

      if (c == NSOrderedDescending || (c == NSOrderedSame && [_lastRecord.code compare: code] != NSOrderedAscending))
        {
          _sorted = NO;
        }
    }
  _lastRecord = rec;
  [_all addObject: rec];
  return YES;
}

- (NSData *)data { return _data; }
- (NSArray *)records { return _records != nil ? _records : [NSArray array]; }
- (NSString *)problem { return _problem; }
- (NSUInteger)depth { return _depth; }
- (uint32_t)levels { return _levels; }
- (uint32_t)recordCountWord { return _recordCount; }
- (uint32_t)nodeCountWord { return _nodeCount; }
- (uint32_t)pageSizeWord { return _pageSize; }
- (uint32_t)rootBlockOffset { return _rootBlockOffset; }
- (uint32_t)rootBlockSize { return _rootBlockSize; }
- (uint32_t)superblockOffset { return _superblockOffset; }
- (uint32_t)superblockSize { return 1u << (_superblockAddress & 0x1f); }
- (NSArray *)nodeSizes { return _nodeSizes; }
- (NSArray *)nodeContentSizes { return _nodeContent; }
- (NSUInteger)internalNodeCount { return _internalCount; }
- (BOOL)rightmostChildrenAreInNextWord { return _internalCount == [_rightmost count]; }
- (BOOL)recordsSorted { return _sorted; }

- (NSData *)headerTail
{
  return [_data length] >= 32 ? [_data subdataWithRange: NSMakeRange(16, 16)] : nil;
}

- (DSRecord *)recordNamed:(NSString *)name code:(NSString *)code
{
  NSUInteger i;

  for (i = 0; i < [_all count]; i++)
    {
      DSRecord *r = [_all objectAtIndex: i];

      if ([r.name isEqual: name] && [r.code isEqual: code])
        {
          return r;
        }
    }
  return nil;
}

- (NSArray *)recordsNamed:(NSString *)name
{
  NSMutableArray *out = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [_all count]; i++)
    {
      if ([[[_all objectAtIndex: i] name] isEqual: name])
        {
          [out addObject: [_all objectAtIndex: i]];
        }
    }
  return out;
}
@end


@implementation DSFile (Builder)

+ (NSData *)ustrValue:(NSString *)string
{
  NSMutableData *d = [NSMutableData data];
  NSData *u = [string dataUsingEncoding: NSUTF16BigEndianStringEncoding];
  uint32_t n = (uint32_t)([u length] / 2);
  uint32_t be = NSSwapHostIntToBig(n);

  [d appendBytes: &be length: 4];
  [d appendData: u];
  return d;
}

+ (NSData *)blobValue:(NSData *)payload
{
  NSMutableData *d = [NSMutableData data];
  uint32_t be = NSSwapHostIntToBig((uint32_t)[payload length]);

  [d appendBytes: &be length: 4];
  [d appendData: payload];
  return d;
}

+ (NSData *)rawRecordNamed:(NSString *)name code:(NSString *)code type:(NSString *)type value:(NSData *)value
{
  NSMutableData *d = [NSMutableData data];
  NSData *u = [name dataUsingEncoding: NSUTF16BigEndianStringEncoding];
  uint32_t be = NSSwapHostIntToBig((uint32_t)([u length] / 2));

  [d appendBytes: &be length: 4];
  [d appendData: u];
  [d appendData: [code dataUsingEncoding: NSISOLatin1StringEncoding]];
  [d appendData: [type dataUsingEncoding: NSISOLatin1StringEncoding]];
  [d appendData: value];
  return d;
}

+ (NSData *)storeWithRawRecords:(NSArray *)raws
{
  NSMutableData *out = [NSMutableData data];
  NSMutableData *node = [NSMutableData data];
  uint32_t zero = 0, v;
  NSUInteger i, size = 256, nodeOff, logSize = 8, pos;
  unsigned char hdr[32] = {0, 0, 0, 1, 'B', 'u', 'd', '1', 0, 0, 0x10, 0, 0, 0, 8, 0,
                           0, 0, 0x10, 0, 0, 0, 0x10, 0x0c, 0, 0, 0, 0x87, 0, 0, 0x20, 0x0b};

  v = 0;
  [node appendBytes: &v length: 4];
  v = NSSwapHostIntToBig((uint32_t)[raws count]);
  [node appendBytes: &v length: 4];
  for (i = 0; i < [raws count]; i++)
    {
      [node appendData: [raws objectAtIndex: i]];
    }
  while (size < [node length])
    {
      size <<= 1;
      logSize++;
    }
  nodeOff = size > 0x2000 ? size : 0x2000;
  [out setLength: nodeOff + 4 + size];
  memcpy([out mutableBytes], hdr, 32);
  /* root block at 0x1004: block count, two zero words, addresses, table of contents, free lists */
  {
    unsigned char *r = (unsigned char *)[out mutableBytes] + 0x1004;
    uint32_t words[3];

    words[0] = NSSwapHostIntToBig(3);
    memcpy(r, &words[0], 4);
    words[0] = NSSwapHostIntToBig(0x100b);
    words[1] = NSSwapHostIntToBig(0x45);
    words[2] = NSSwapHostIntToBig((uint32_t)(nodeOff | logSize));
    memcpy(r + 8, words, 12);
    pos = 8 + 1024;
    v = NSSwapHostIntToBig(1);
    memcpy(r + pos, &v, 4);
    pos += 4;
    r[pos++] = 4;
    memcpy(r + pos, "DSDB", 4);
    pos += 4;
    v = NSSwapHostIntToBig(1);
    memcpy(r + pos, &v, 4);
  }
  {
    unsigned char *sb = (unsigned char *)[out mutableBytes] + 0x44;
    uint32_t w[5];

    w[0] = NSSwapHostIntToBig(2);
    w[1] = 0;
    w[2] = NSSwapHostIntToBig((uint32_t)[raws count]);
    w[3] = NSSwapHostIntToBig(1);
    w[4] = NSSwapHostIntToBig(0x1000);
    memcpy(sb, w, 20);
  }
  memcpy((unsigned char *)[out mutableBytes] + nodeOff + 4, [node bytes], [node length]);
  (void)zero;
  return out;
}
@end
