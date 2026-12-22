/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* AppImageFixture.h - small AppImages written by the tests themselves:
 * no squashfs tools are needed (CI has none).  The writer emits a squashfs
 * 4.0 image (block size 4096, no fragments, one id) of a tree given as a
 * dictionary: a name maps to NSData (a regular file), NSString (a symbolic
 * link and its target), NSDictionary (a folder) or NSNumber (a sparse file
 * of that declared size, for the size limits).  Metadata is stored plain,
 * or zlib compressed (gzip in squashfs terms) when compress is YES, which
 * keeps each table in one metadata block.  The image is then put behind an
 * ELF program with the AppImage type 2 magic at offset 8.
 *
 * Only Foundation is used, with manual reference counting, so both the
 * contract tests and the unit tests include it. */

#import <Foundation/Foundation.h>
#include <string.h>
#include <zlib.h>

#define AIF_BLOCK 4096
#define AIF_META 8192

typedef struct
{
  NSString *name;
  id value;
  NSUInteger parent;
  unsigned inode;
  NSMutableArray *children; /* of NSNumber node indexes, sorted by name */
  unsigned long long blocksStart;
  NSMutableData *blockSizes;
  NSUInteger inodePos;
  NSUInteger listingPos;
  NSUInteger listingLength;
} AIFNode;

static inline void AIFPut16(NSMutableData *d, unsigned v)
{
  unsigned char b[2] = { v & 0xff, (v >> 8) & 0xff };

  [d appendBytes: b length: 2];
}

static inline void AIFPut32(NSMutableData *d, unsigned long v)
{
  unsigned char b[4] = { v & 0xff, (v >> 8) & 0xff, (v >> 16) & 0xff, (v >> 24) & 0xff };

  [d appendBytes: b length: 4];
}

static inline void AIFPut64(NSMutableData *d, unsigned long long v)
{
  AIFPut32(d, (unsigned long)(v & 0xffffffffULL));
  AIFPut32(d, (unsigned long)(v >> 32));
}

static inline void AIFSet32(NSMutableData *d, NSUInteger at, unsigned long v)
{
  unsigned char *b = (unsigned char *)[d mutableBytes] + at;

  b[0] = v & 0xff; b[1] = (v >> 8) & 0xff; b[2] = (v >> 16) & 0xff; b[3] = (v >> 24) & 0xff;
}

static inline void AIFSet64(NSMutableData *d, NSUInteger at, unsigned long long v)
{
  AIFSet32(d, at, (unsigned long)(v & 0xffffffffULL));
  AIFSet32(d, at + 4, (unsigned long)(v >> 32));
}

/* zlib bytes of data, or nil when they are not smaller. */
static inline NSData *AIFDeflate(NSData *data)
{
  uLongf length = compressBound([data length]);
  NSMutableData *out = [NSMutableData dataWithLength: length];

  if (compress2([out mutableBytes], &length, [data bytes], [data length], 9) != Z_OK
      || length >= [data length])
    {
      return nil;
    }
  [out setLength: length];
  return out;
}

/* Metadata reference parts of a position in a table stream. */
static inline unsigned long long AIFMetaBlock(NSUInteger pos, BOOL compress)
{
  return compress ? 0 : (unsigned long long)(pos / AIF_META) * (AIF_META + 2);
}

/* The table stream as metadata blocks. */
static inline void AIFPutMeta(NSMutableData *out, NSData *stream, BOOL compress)
{
  NSUInteger at;

  for (at = 0; at < [stream length]; at += AIF_META)
    {
      NSUInteger n = MIN((NSUInteger)AIF_META, [stream length] - at);
      NSData *chunk = [stream subdataWithRange: NSMakeRange(at, n)];
      NSData *packed = compress ? AIFDeflate(chunk) : nil;

      if (packed != nil)
        {
          AIFPut16(out, (unsigned)[packed length]);
          [out appendData: packed];
        }
      else
        {
          AIFPut16(out, (unsigned)n | 0x8000);
          [out appendData: chunk];
        }
    }
}

static inline unsigned AIFTypeOf(id value)
{
  if ([value isKindOfClass: [NSDictionary class]])
    {
      return 1;
    }
  if ([value isKindOfClass: [NSString class]])
    {
      return 3;
    }
  return 2;
}

static inline unsigned long long AIFFileSize(id value)
{
  return [value isKindOfClass: [NSNumber class]] ? [value unsignedLongLongValue]
                                                 : (unsigned long long)[value length];
}

static inline void AIFCollect(NSDictionary *tree, NSUInteger at, AIFNode *nodes,
                              NSUInteger *count, unsigned *nextInode)
{
  NSArray *names = [[tree allKeys] sortedArrayUsingSelector: @selector(compare:)];
  NSUInteger i;

  nodes[at].children = [[NSMutableArray alloc] init];
  for (i = 0; i < [names count]; i++)
    {
      NSUInteger index = (*count)++;
      NSString *name = [names objectAtIndex: i];

      memset(&nodes[index], 0, sizeof(AIFNode));
      nodes[index].name = name;
      nodes[index].value = [tree objectForKey: name];
      nodes[index].parent = at;
      [nodes[at].children addObject: [NSNumber numberWithUnsignedInteger: index]];
      if (AIFTypeOf(nodes[index].value) == 1)
        {
          AIFCollect(nodes[index].value, index, nodes, count, nextInode);
        }
      else
        {
          nodes[index].inode = (*nextInode)++;
        }
    }
  nodes[at].inode = (*nextInode)++;
}

static inline NSUInteger AIFCountNodes(NSDictionary *tree)
{
  NSUInteger n = 1;
  NSEnumerator *e = [tree objectEnumerator];
  id v;

  while ((v = [e nextObject]) != nil)
    {
      n += [v isKindOfClass: [NSDictionary class]] ? AIFCountNodes(v) : 1;
    }
  return n;
}

static inline NSData *AIFSquashFS(NSDictionary *tree, BOOL compress)
{
  NSUInteger total = AIFCountNodes(tree), count = 1, i;
  AIFNode *nodes = calloc(total, sizeof(AIFNode));
  unsigned nextInode = 1;
  NSMutableData *out = [NSMutableData dataWithLength: 96];
  NSMutableData *inodes = [NSMutableData data], *listings = [NSMutableData data];
  NSUInteger pos = 0;
  unsigned long long inodeStart, dirStart, idStart;
  NSUInteger idBlock;
  NSUInteger *order = calloc(total, sizeof(NSUInteger));

  nodes[0].name = @"";
  nodes[0].value = tree;
  AIFCollect(tree, 0, nodes, &count, &nextInode);
  /* Nodes in inode number order. */
  for (i = 0; i < total; i++)
    {
      order[nodes[i].inode - 1] = i;
    }

  /* File data, block after block. */
  for (i = 0; i < total; i++)
    {
      AIFNode *n = &nodes[order[i]];
      unsigned long long size, at;

      if (AIFTypeOf(n->value) != 2)
        {
          continue;
        }
      size = AIFFileSize(n->value);
      n->blocksStart = [out length];
      n->blockSizes = [[NSMutableData alloc] init];
      for (at = 0; at < size; at += AIF_BLOCK)
        {
          NSUInteger len = (NSUInteger)MIN((unsigned long long)AIF_BLOCK, size - at);
          NSData *chunk, *packed;

          if ([n->value isKindOfClass: [NSNumber class]])
            {
              AIFPut32(n->blockSizes, 0);
              continue;
            }
          chunk = [n->value subdataWithRange: NSMakeRange((NSUInteger)at, len)];
          packed = compress ? AIFDeflate(chunk) : nil;
          if (packed != nil)
            {
              [out appendData: packed];
              AIFPut32(n->blockSizes, (unsigned long)[packed length]);
            }
          else
            {
              [out appendData: chunk];
              AIFPut32(n->blockSizes, (unsigned long)len | 0x1000000UL);
            }
        }
    }

  /* Where every inode goes in the inode stream. */
  for (i = 0; i < total; i++)
    {
      AIFNode *n = &nodes[order[i]];
      unsigned type = AIFTypeOf(n->value);

      n->inodePos = pos;
      pos += 16 + (type == 1 ? 16
                   : type == 3 ? 8 + [[n->value dataUsingEncoding: NSUTF8StringEncoding] length]
                               : 16 + [n->blockSizes length]);
    }

  /* The listings: entries whose inodes start in one metadata block share
   * a header, at most 256 to one. */
  for (i = 0; i < total; i++)
    {
      AIFNode *n = &nodes[order[i]];
      NSUInteger k = 0;

      if (AIFTypeOf(n->value) != 1)
        {
          continue;
        }
      n->listingPos = [listings length];
      while (k < [n->children count])
        {
          AIFNode *first = &nodes[[[n->children objectAtIndex: k] unsignedIntegerValue]];
          unsigned long long block = AIFMetaBlock(first->inodePos, compress);
          NSUInteger run = 0, j;

          while (k + run < [n->children count] && run < 256
                 && AIFMetaBlock(nodes[[[n->children objectAtIndex: k + run] unsignedIntegerValue]].inodePos,
                                 compress) == block)
            {
              run++;
            }
          AIFPut32(listings, (unsigned long)run - 1);
          AIFPut32(listings, (unsigned long)block);
          AIFPut32(listings, first->inode);
          for (j = 0; j < run; j++)
            {
              AIFNode *c = &nodes[[[n->children objectAtIndex: k + j] unsignedIntegerValue]];
              NSData *name = [c->name dataUsingEncoding: NSUTF8StringEncoding];

              AIFPut16(listings, (unsigned)(compress ? c->inodePos : c->inodePos % AIF_META));
              AIFPut16(listings, (unsigned)(short)((int)c->inode - (int)first->inode) & 0xffff);
              AIFPut16(listings, AIFTypeOf(c->value));
              AIFPut16(listings, (unsigned)[name length] - 1);
              [listings appendData: name];
            }
          k += run;
        }
      n->listingLength = [listings length] - n->listingPos;
    }

  /* The inodes themselves. */
  for (i = 0; i < total; i++)
    {
      AIFNode *n = &nodes[order[i]];
      unsigned type = AIFTypeOf(n->value);

      AIFPut16(inodes, type);
      AIFPut16(inodes, type == 3 ? 0777 : type == 1 ? 0755 : 0644);
      AIFPut16(inodes, 0);
      AIFPut16(inodes, 0);
      AIFPut32(inodes, 0);
      AIFPut32(inodes, n->inode);
      if (type == 1)
        {
          AIFPut32(inodes, (unsigned long)AIFMetaBlock(n->listingPos, compress));
          AIFPut32(inodes, 2 + [n->children count]);
          AIFPut16(inodes, (unsigned)n->listingLength + 3);
          AIFPut16(inodes, (unsigned)(compress ? n->listingPos : n->listingPos % AIF_META));
          AIFPut32(inodes, order[i] == 0 ? total + 1 : nodes[n->parent].inode);
        }
      else if (type == 3)
        {
          NSData *target = [n->value dataUsingEncoding: NSUTF8StringEncoding];

          AIFPut32(inodes, 1);
          AIFPut32(inodes, (unsigned long)[target length]);
          [inodes appendData: target];
        }
      else
        {
          AIFPut32(inodes, (unsigned long)n->blocksStart);
          AIFPut32(inodes, 0xffffffffUL);
          AIFPut32(inodes, 0);
          AIFPut32(inodes, (unsigned long)AIFFileSize(n->value));
          [inodes appendData: n->blockSizes];
        }
    }

  inodeStart = [out length];
  AIFPutMeta(out, inodes, compress);
  dirStart = [out length];
  AIFPutMeta(out, listings, compress);
  idBlock = [out length];
  {
    NSMutableData *ids = [NSMutableData data];

    AIFPut32(ids, 0);
    AIFPutMeta(out, ids, NO);
  }
  idStart = [out length];
  AIFPut64(out, idBlock);

  /* The superblock. */
  AIFSet32(out, 0, 0x73717368UL);
  AIFSet32(out, 4, (unsigned long)total);
  AIFSet32(out, 8, 0);
  AIFSet32(out, 12, AIF_BLOCK);
  AIFSet32(out, 16, 0);
  {
    unsigned char *b = (unsigned char *)[out mutableBytes];
    unsigned flags = 0x0010 | 0x0200 | (compress ? 0 : 0x0001 | 0x0002 | 0x0008);

    b[20] = 1; b[21] = 0;           /* gzip */
    b[22] = 12; b[23] = 0;          /* block log */
    b[24] = flags & 0xff; b[25] = flags >> 8;
    b[26] = 1; b[27] = 0;           /* one id */
    b[28] = 4; b[29] = 0; b[30] = 0; b[31] = 0;
  }
  AIFSet64(out, 32, (AIFMetaBlock(nodes[0].inodePos, compress) << 16)
                      | (compress ? nodes[0].inodePos : nodes[0].inodePos % AIF_META));
  AIFSet64(out, 40, [out length]);
  AIFSet64(out, 48, idStart);
  AIFSet64(out, 56, ~0ULL);
  AIFSet64(out, 64, inodeStart);
  AIFSet64(out, 72, dirStart);
  AIFSet64(out, 80, idBlock);
  AIFSet64(out, 88, ~0ULL);

  for (i = 0; i < total; i++)
    {
      [nodes[i].children release];
      [nodes[i].blockSizes release];
    }
  free(nodes);
  free(order);
  return out;
}

/* fs behind a minimal ELF header with the AppImage type 2 magic: one
 * empty section header right after the file header, so the image starts
 * at 128 (the end of the section headers). */
static inline NSData *AIFAppImage(NSData *fs)
{
  NSMutableData *out = [NSMutableData dataWithLength: 128];
  unsigned char *b = [out mutableBytes];

  memcpy(b, "\x7f" "ELF", 4);
  b[4] = 2; b[5] = 1; b[6] = 1;
  b[8] = 'A'; b[9] = 'I'; b[10] = 2;
  b[16] = 2; b[18] = 0x3e; b[20] = 1;
  b[0x28] = 64;                     /* section headers at 64 */
  b[0x34] = 64;                     /* file header size */
  b[0x3a] = 64;                     /* section header size */
  b[0x3c] = 1;                      /* one section header */
  [out appendData: fs];
  return out;
}

/* fs behind a copy of the real program at elf, with the AppImage magic,
 * so the result runs as that program does; nil when the program's
 * section headers do not end the file. */
static inline NSData *AIFAppImageOfProgram(NSString *elf, NSData *fs)
{
  NSMutableData *out = [NSMutableData dataWithContentsOfFile: elf];
  const unsigned char *b = [out bytes];
  unsigned long long shoff = 0;
  unsigned entry, number;
  int i;

  if ([out length] < 64 || memcmp(b, "\x7f" "ELF", 4) != 0 || b[4] != 2 || b[5] != 1)
    {
      return nil;
    }
  for (i = 7; i >= 0; i--)
    {
      shoff = (shoff << 8) | b[0x28 + i];
    }
  entry = b[0x3a] | (b[0x3b] << 8);
  number = b[0x3c] | (b[0x3d] << 8);
  if (shoff + (unsigned long long)entry * number != [out length])
    {
      return nil;
    }
  memcpy((unsigned char *)[out mutableBytes] + 8, "AI\x02", 3);
  [out appendData: fs];
  return out;
}

/* A square PNG of one colour (RGBA, 8 bits), stored with zlib. */
static inline NSData *AIFSolidPNG(unsigned side, unsigned char r, unsigned char g,
                                  unsigned char b, unsigned char a)
{
  NSMutableData *raw = [NSMutableData data];
  NSMutableData *png = [NSMutableData dataWithBytes: "\x89PNG\r\n\x1a\n" length: 8];
  NSMutableData *ihdr = [NSMutableData data];
  NSMutableData *idat;
  unsigned char px[4] = { r, g, b, a };
  unsigned x, y;
  uLongf length;
  NSArray *chunks;
  NSUInteger c;

  for (y = 0; y < side; y++)
    {
      [raw appendBytes: "\0" length: 1];
      for (x = 0; x < side; x++)
        {
          [raw appendBytes: px length: 4];
        }
    }
  length = compressBound([raw length]);
  idat = [NSMutableData dataWithLength: length];
  compress2([idat mutableBytes], &length, [raw bytes], [raw length], 9);
  [idat setLength: length];
  {
    unsigned char h[13] = { 0, 0, side >> 8, side & 0xff, 0, 0, side >> 8, side & 0xff,
                            8, 6, 0, 0, 0 };

    [ihdr appendBytes: h length: 13];
  }
  chunks = [NSArray arrayWithObjects: @"IHDR", ihdr, @"IDAT", idat, @"IEND", [NSData data], nil];
  for (c = 0; c < [chunks count]; c += 2)
    {
      NSData *body = [chunks objectAtIndex: c + 1];
      NSMutableData *typed = [NSMutableData dataWithData:
                                   [[chunks objectAtIndex: c] dataUsingEncoding: NSASCIIStringEncoding]];
      unsigned long crc, len = (unsigned long)[body length];
      unsigned char be[4] = { len >> 24, (len >> 16) & 0xff, (len >> 8) & 0xff, len & 0xff };

      [typed appendData: body];
      [png appendBytes: be length: 4];
      [png appendData: typed];
      crc = crc32(0, [typed bytes], (uInt)[typed length]);
      be[0] = crc >> 24; be[1] = (crc >> 16) & 0xff; be[2] = (crc >> 8) & 0xff; be[3] = crc & 0xff;
      [png appendBytes: be length: 4];
    }
  return png;
}
