/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWAppImage.h"
#import "GWThumbnailStore.h"

#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>
#include <zlib.h>
#if GW_HAVE_ZSTD
#include <zstd.h>
#endif
#if GW_HAVE_LZMA
#include <lzma.h>
#endif

const NSUInteger GWAppImageMaxIconBytes = 2 * 1024 * 1024;
const NSUInteger GWAppImageMaxIconSide = 1024;

/* Limits against hostile files.  A real AppImage needs a few dozen
 * metadata blocks and one icon; these leave room for large images and
 * still stop a crafted one after a bounded amount of work. */
static const uint64_t WorkBudget = 32ULL * 1024 * 1024; /* bytes decompressed or read */
static const NSUInteger MaxMetadataBlocks = 4096;
static const uint32_t MaxListingBytes = 1024 * 1024;
static const uint32_t MaxLinkTarget = 1024;
static const NSUInteger MaxLinkHops = 8;
static const NSUInteger MaxPathSteps = 64;
static const NSUInteger MaxDesktopBytes = 64 * 1024;

/* The squashfs 4.0 format. */
static const uint32_t SquashMagic = 0x73717368;
static const size_t SuperblockSize = 96;
static const size_t MetadataSize = 8192;
static const uint32_t NoFragment = 0xffffffff;
static const uint32_t BlockUncompressed = 1u << 24;
static const uint16_t MetadataUncompressed = 0x8000;
enum {
  CompressionGzip = 1,
  CompressionXz = 4,
  CompressionZstd = 6,
};
enum {
  TypeDirectory = 1,
  TypeFile = 2,
  TypeSymlink = 3,
  TypeLongDirectory = 8,
  TypeLongFile = 9,
  TypeLongSymlink = 10,
};

BOOL GWAppImageReadsCompression(NSUInteger compression)
{
  switch (compression) {
    case CompressionGzip:
      return YES;
#if GW_HAVE_LZMA
    case CompressionXz:
      return YES;
#endif
#if GW_HAVE_ZSTD
    case CompressionZstd:
      return YES;
#endif
    default:
      return NO;
  }
}

typedef struct Image Image;

/* A reader of one table of metadata blocks. */
typedef struct {
  Image *image;
  uint64_t next; /* where the following block starts, in the file system */
  size_t length; /* bytes in data */
  size_t at;     /* read position in data */
  uint8_t data[8192];
} Cursor;

struct Image {
  int fd;
  uint64_t base;   /* where the file system starts in the file */
  uint64_t length; /* bytes of the file system that may be read */
  uint32_t blockSize;
  unsigned compression;
  uint64_t rootReference;
  uint64_t inodeTable;
  uint64_t directoryTable;
  uint64_t fragmentTable;
  uint32_t fragmentCount;
  uint64_t budget;
  NSUInteger metadataBlocks;
  BOOL damaged;
  uint8_t *packed; /* one data block as stored */
  uint8_t *block;  /* one data block expanded */
  Cursor listing;
  Cursor inodes;
};

typedef struct {
  unsigned type;
  /* Directories. */
  uint32_t listingBlock;
  uint16_t listingOffset;
  uint32_t listingSize;
  /* Regular files; their block sizes follow in the inode cursor. */
  uint64_t blocksStart;
  uint64_t size;
  uint32_t fragment;
  uint32_t fragmentOffset;
  /* Symbolic links. */
  char target[1025];
} Inode;

static BOOL Damaged(Image *image)
{
  image->damaged = YES;
  return NO;
}

static uint16_t LE16(const uint8_t *b)
{
  return (uint16_t)(b[0] | (b[1] << 8));
}

static uint32_t LE32(const uint8_t *b)
{
  return (uint32_t)b[0] | ((uint32_t)b[1] << 8) | ((uint32_t)b[2] << 16) | ((uint32_t)b[3] << 24);
}

static uint64_t LE64(const uint8_t *b)
{
  return (uint64_t)LE32(b) | ((uint64_t)LE32(b + 4) << 32);
}

/* n bytes at offset at of the file system; outside it the image is damaged. */
static BOOL ReadRaw(Image *image, uint64_t at, void *buffer, size_t n)
{
  if (at > image->length || n > image->length - at || n > image->budget) {
    return Damaged(image);
  }
  image->budget -= n;
  uint8_t *to = buffer;
  off_t from = (off_t)(image->base + at);
  while (n > 0) {
    ssize_t got = pread(image->fd, to, n, from);
    if (got < 0 && errno == EINTR) {
      continue;
    }
    if (got <= 0) {
      return Damaged(image);
    }
    to += got;
    from += got;
    n -= (size_t)got;
  }
  return YES;
}

/* Expands one compressed block into at most capacity bytes. */
static BOOL Expand(Image *image, const uint8_t *in, size_t inLength, uint8_t *out, size_t capacity,
                   size_t *outLength)
{
  if (capacity > image->budget) {
    return Damaged(image);
  }
  BOOL ok = NO;
  size_t produced = 0;
  switch (image->compression) {
    case CompressionGzip: {
      uLongf length = capacity;
      ok = uncompress(out, &length, in, inLength) == Z_OK;
      produced = length;
      break;
    }
#if GW_HAVE_LZMA
    case CompressionXz: {
      /* The dictionary of a squashfs block is at most the block size. */
      uint64_t memoryLimit = 64ULL * 1024 * 1024;
      size_t inPosition = 0, outPosition = 0;
      ok = lzma_stream_buffer_decode(&memoryLimit, 0, NULL, in, &inPosition, inLength, out,
                                     &outPosition, capacity) == LZMA_OK;
      produced = outPosition;
      break;
    }
#endif
#if GW_HAVE_ZSTD
    case CompressionZstd: {
      size_t length = ZSTD_decompress(out, capacity, in, inLength);
      ok = !ZSTD_isError(length);
      produced = ok ? length : 0;
      break;
    }
#endif
    default:
      break;
  }
  if (!ok) {
    return Damaged(image);
  }
  image->budget -= produced;
  *outLength = produced;
  return YES;
}

/* Reads the metadata block at the cursor's next position. */
static BOOL LoadMetadata(Cursor *cursor)
{
  Image *image = cursor->image;
  uint8_t header[2];
  if (++image->metadataBlocks > MaxMetadataBlocks ||
      !ReadRaw(image, cursor->next, header, sizeof(header))) {
    return Damaged(image);
  }
  uint16_t word = LE16(header);
  size_t size = word & ~MetadataUncompressed;
  if (size == 0 || size > MetadataSize) {
    return Damaged(image);
  }
  uint8_t stored[8192];
  if (!ReadRaw(image, cursor->next + sizeof(header), stored, size)) {
    return NO;
  }
  cursor->next += sizeof(header) + size;
  cursor->at = 0;
  if (word & MetadataUncompressed) {
    memcpy(cursor->data, stored, size);
    cursor->length = size;
    return YES;
  }
  return Expand(image, stored, size, cursor->data, MetadataSize, &cursor->length) &&
         (cursor->length > 0 || Damaged(image));
}

static BOOL OpenCursor(Cursor *cursor, Image *image, uint64_t table, uint64_t block,
                       uint16_t offset)
{
  cursor->image = image;
  if (block > image->length || table > image->length - block) {
    return Damaged(image);
  }
  cursor->next = table + block;
  if (!LoadMetadata(cursor)) {
    return NO;
  }
  if (offset >= cursor->length) {
    return Damaged(image);
  }
  cursor->at = offset;
  return YES;
}

static BOOL ReadCursor(Cursor *cursor, void *buffer, size_t n)
{
  uint8_t *to = buffer;
  while (n > 0) {
    if (cursor->at == cursor->length && !LoadMetadata(cursor)) {
      return NO;
    }
    size_t part = MIN(n, cursor->length - cursor->at);
    memcpy(to, cursor->data + cursor->at, part);
    cursor->at += part;
    to += part;
    n -= part;
  }
  return YES;
}

/* The inode at reference; a regular file leaves image->inodes at its list
 * of block sizes. */
static BOOL ReadInode(Image *image, uint64_t reference, Inode *inode)
{
  uint8_t b[40];
  if ((reference >> 16) > UINT32_MAX ||
      !OpenCursor(&image->inodes, image, image->inodeTable, reference >> 16,
                  (uint16_t)(reference & 0xffff)) ||
      !ReadCursor(&image->inodes, b, 16)) {
    return NO;
  }
  memset(inode, 0, sizeof(*inode));
  inode->type = LE16(b);
  switch (inode->type) {
    case TypeDirectory:
      if (!ReadCursor(&image->inodes, b, 16)) {
        return NO;
      }
      inode->listingBlock = LE32(b);
      inode->listingSize = LE16(b + 8);
      inode->listingOffset = LE16(b + 10);
      break;
    case TypeLongDirectory:
      if (!ReadCursor(&image->inodes, b, 24)) {
        return NO;
      }
      inode->listingSize = LE32(b + 4);
      inode->listingBlock = LE32(b + 8);
      inode->listingOffset = LE16(b + 18);
      break;
    case TypeFile:
      if (!ReadCursor(&image->inodes, b, 16)) {
        return NO;
      }
      inode->blocksStart = LE32(b);
      inode->fragment = LE32(b + 4);
      inode->fragmentOffset = LE32(b + 8);
      inode->size = LE32(b + 12);
      break;
    case TypeLongFile:
      if (!ReadCursor(&image->inodes, b, 40)) {
        return NO;
      }
      inode->blocksStart = LE64(b);
      inode->size = LE64(b + 8);
      inode->fragment = LE32(b + 28);
      inode->fragmentOffset = LE32(b + 32);
      break;
    case TypeSymlink:
    case TypeLongSymlink: {
      if (!ReadCursor(&image->inodes, b, 8)) {
        return NO;
      }
      uint32_t length = LE32(b + 4);
      if (length == 0 || length > MaxLinkTarget) {
        return Damaged(image);
      }
      if (!ReadCursor(&image->inodes, inode->target, length)) {
        return NO;
      }
      inode->target[length] = '\0';
      if (strlen(inode->target) != length) {
        return Damaged(image);
      }
      break;
    }
    default:
      /* Devices, pipes and sockets are never an icon. */
      break;
  }
  if (inode->type == TypeDirectory || inode->type == TypeLongDirectory) {
    /* The stored size counts three bytes more than the listing has. */
    if (inode->listingSize < 3 || inode->listingSize - 3 > MaxListingBytes) {
      return Damaged(image);
    }
    inode->listingSize -= 3;
  }
  return YES;
}

static BOOL IsDirectory(const Inode *inode)
{
  return inode->type == TypeDirectory || inode->type == TypeLongDirectory;
}

static BOOL IsFile(const Inode *inode)
{
  return inode->type == TypeFile || inode->type == TypeLongFile;
}

static BOOL IsSymlink(const Inode *inode)
{
  return inode->type == TypeSymlink || inode->type == TypeLongSymlink;
}

/* Calls visit with each name of the directory and its inode reference
 * until visit answers YES; answers whether one did. */
static BOOL EachEntry(Image *image, const Inode *directory,
                      BOOL (^visit)(const char *name, size_t length, uint64_t reference))
{
  uint32_t left = directory->listingSize;
  if (left == 0) {
    return NO;
  }
  Cursor *cursor = &image->listing;
  if (!OpenCursor(cursor, image, image->directoryTable, directory->listingBlock,
                  directory->listingOffset)) {
    return NO;
  }
  while (left > 0) {
    uint8_t header[12];
    if (left < sizeof(header) || !ReadCursor(cursor, header, sizeof(header))) {
      return Damaged(image);
    }
    left -= sizeof(header);
    uint32_t count = LE32(header) + 1;
    uint32_t start = LE32(header + 4);
    if (count > 256) {
      return Damaged(image);
    }
    for (uint32_t i = 0; i < count; i++) {
      uint8_t entry[8];
      char name[257];
      if (left < sizeof(entry) || !ReadCursor(cursor, entry, sizeof(entry))) {
        return Damaged(image);
      }
      left -= sizeof(entry);
      size_t length = (size_t)LE16(entry + 6) + 1;
      if (length > 256 || left < length || !ReadCursor(cursor, name, length)) {
        return Damaged(image);
      }
      left -= (uint32_t)length;
      name[length] = '\0';
      if (visit(name, length, ((uint64_t)start << 16) | LE16(entry))) {
        return YES;
      }
    }
  }
  return NO;
}

static BOOL Lookup(Image *image, const Inode *directory, const char *wanted, uint64_t *reference)
{
  size_t wantedLength = strlen(wanted);
  __block uint64_t found = 0;
  BOOL hit = EachEntry(image, directory, ^BOOL(const char *name, size_t length, uint64_t ref) {
    if (length == wantedLength && memcmp(name, wanted, length) == 0) {
      found = ref;
      return YES;
    }
    return NO;
  });
  *reference = found;
  return hit;
}

/* The inode that path names, following links inside the image: an
 * absolute target starts again at the image's root, and ".." never climbs
 * above it. */
static BOOL Resolve(Image *image, NSString *path, Inode *result)
{
  NSMutableArray *pending = [[path componentsSeparatedByString:@"/"] mutableCopy];
  /* References of the directories walked through, the root first. */
  uint64_t trail[64];
  NSUInteger depth = 1, hops = 0, steps = 0;
  trail[0] = image->rootReference;
  if (!ReadInode(image, image->rootReference, result) || !IsDirectory(result)) {
    return Damaged(image);
  }
  while ([pending count] > 0) {
    NSString *component = [pending objectAtIndex:0];
    [pending removeObjectAtIndex:0];
    if (++steps > MaxPathSteps) {
      return Damaged(image);
    }
    if ([component length] == 0 || [component isEqualToString:@"."]) {
      continue;
    }
    if ([component isEqualToString:@".."]) {
      depth = depth > 1 ? depth - 1 : 1;
      if (!ReadInode(image, trail[depth - 1], result)) {
        return NO;
      }
      continue;
    }
    Inode directory = *result;
    uint64_t reference = 0;
    const char *name = [component UTF8String];
    if (!IsDirectory(&directory) || name == NULL || !Lookup(image, &directory, name, &reference) ||
        !ReadInode(image, reference, result)) {
      return NO;
    }
    if (IsSymlink(result)) {
      if (++hops > MaxLinkHops) {
        return Damaged(image);
      }
      NSString *target = [NSString stringWithUTF8String:result->target];
      if (target == nil) {
        return NO;
      }
      NSArray *parts = [target componentsSeparatedByString:@"/"];
      [pending replaceObjectsInRange:NSMakeRange(0, 0) withObjectsFromArray:parts];
      if ([target hasPrefix:@"/"]) {
        depth = 1;
      }
      if (!ReadInode(image, trail[depth - 1], result)) {
        return NO;
      }
      continue;
    }
    if (IsDirectory(result)) {
      if (depth == sizeof(trail) / sizeof(trail[0])) {
        return Damaged(image);
      }
      trail[depth++] = reference;
      continue;
    }
    if ([pending count] > 0) {
      /* A file in the middle of a path. */
      return NO;
    }
  }
  return YES;
}

/* The fragment entry: where the fragment block is and its stored size. */
static BOOL ReadFragmentEntry(Image *image, uint32_t index, uint64_t *start, uint32_t *size)
{
  if (index >= image->fragmentCount) {
    return Damaged(image);
  }
  uint8_t pointer[8], entry[16];
  if (!ReadRaw(image, image->fragmentTable + (uint64_t)(index / 512) * 8, pointer, 8)) {
    return NO;
  }
  Cursor *cursor = &image->listing;
  if (!OpenCursor(cursor, image, 0, LE64(pointer), (uint16_t)((index % 512) * 16)) ||
      !ReadCursor(cursor, entry, sizeof(entry))) {
    return NO;
  }
  *start = LE64(entry);
  *size = LE32(entry + 8);
  return YES;
}

/* One data block as stored at start with the size word, expanded into
 * image->block; answers its length. */
static BOOL ReadBlock(Image *image, uint64_t start, uint32_t word, size_t *length)
{
  size_t stored = word & (BlockUncompressed - 1);
  if (stored == 0 || stored > image->blockSize) {
    return Damaged(image);
  }
  if (word & BlockUncompressed) {
    *length = stored;
    return ReadRaw(image, start, image->block, stored);
  }
  return ReadRaw(image, start, image->packed, stored) &&
         Expand(image, image->packed, stored, image->block, image->blockSize, length);
}

/* The contents of a regular file of at most limit bytes; nil when larger
 * or damaged. */
static NSData *ReadFile(Image *image, const Inode *file, NSUInteger limit)
{
  if (file->size > limit) {
    return nil;
  }
  BOOL hasFragment = file->fragment != NoFragment;
  uint64_t blockSize = image->blockSize;
  uint64_t blocks = hasFragment ? file->size / blockSize : (file->size + blockSize - 1) / blockSize;
  NSMutableData *data = [NSMutableData dataWithLength:(NSUInteger)file->size];
  uint8_t *out = [data mutableBytes];
  uint64_t position = file->blocksStart, done = 0;
  for (uint64_t i = 0; i < blocks; i++) {
    uint8_t word[4];
    if (!ReadCursor(&image->inodes, word, sizeof(word))) {
      return nil;
    }
    uint32_t size = LE32(word);
    size_t expected = (size_t)MIN(blockSize, file->size - done), length = 0;
    /* A hole (stored size 0) reads as zeros, which data holds already. */
    if ((size & (BlockUncompressed - 1)) != 0) {
      if (!ReadBlock(image, position, size, &length) || length != expected) {
        Damaged(image);
        return nil;
      }
      memcpy(out + done, image->block, expected);
    }
    position += size & (BlockUncompressed - 1);
    done += expected;
  }
  if (hasFragment && done < file->size) {
    uint64_t start = 0;
    uint32_t size = 0;
    size_t length = 0, tail = (size_t)(file->size - done);
    if (!ReadFragmentEntry(image, file->fragment, &start, &size) ||
        !ReadBlock(image, start, size, &length) || file->fragmentOffset > length ||
        tail > length - file->fragmentOffset) {
      Damaged(image);
      return nil;
    }
    memcpy(out + done, image->block + file->fragmentOffset, tail);
  }
  return data;
}

/* The file at path in the image when it is a regular file of at most
 * limit bytes. */
static NSData *FileAtPath(Image *image, NSString *path, NSUInteger limit)
{
  Inode inode;
  if (!Resolve(image, path, &inode) || !IsFile(&inode)) {
    return nil;
  }
  return ReadFile(image, &inode, limit);
}

static BOOL IsUsablePNG(NSData *data)
{
  NSUInteger width = 0, height = 0;
  return [data length] > 8 && memcmp([data bytes], "\x89PNG\r\n\x1a\n", 8) == 0 &&
         GWImageHeadSize(data, &width, &height) && width > 0 && height > 0 &&
         width <= GWAppImageMaxIconSide && height <= GWAppImageMaxIconSide;
}

/* The Icon= name of the desktop entry at the top of the image. */
static NSString *DesktopIconName(Image *image)
{
  Inode root;
  if (!ReadInode(image, image->rootReference, &root)) {
    return nil;
  }
  __block NSString *desktop = nil;
  EachEntry(image, &root, ^BOOL(const char *name, size_t length, uint64_t reference) {
    if (length > 8 && memcmp(name + length - 8, ".desktop", 8) == 0) {
      desktop = [[NSString alloc] initWithBytes:name length:length encoding:NSUTF8StringEncoding];
      return desktop != nil;
    }
    return NO;
  });
  NSData *data = desktop != nil ? FileAtPath(image, desktop, MaxDesktopBytes) : nil;
  NSString *text =
      data != nil ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
  BOOL inEntry = NO;
  for (NSString *raw in [text componentsSeparatedByString:@"\n"]) {
    NSString *line =
        [raw stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([line hasPrefix:@"["]) {
      inEntry = [line isEqualToString:@"[Desktop Entry]"];
    }
    else if (inEntry && [line hasPrefix:@"Icon="]) {
      NSString *icon = [[line substringFromIndex:5]
          stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
      if ([[[icon pathExtension] lowercaseString] isEqualToString:@"png"]) {
        icon = [icon stringByDeletingPathExtension];
      }
      /* A bare name: a path would lead anywhere in the image. */
      if ([icon length] == 0 || [icon length] > 255 ||
          [icon rangeOfString:@"/"].location != NSNotFound || [icon hasPrefix:@"."]) {
        return nil;
      }
      return icon;
    }
  }
  return nil;
}

static NSData *IconOfImage(Image *image)
{
  NSData *icon = FileAtPath(image, @".DirIcon", GWAppImageMaxIconBytes);
  if (IsUsablePNG(icon)) {
    return icon;
  }
  /* `.DirIcon` is missing or another format (often SVG): the entry's icon
   * by name, at the top and where icon themes keep it. */
  NSString *name = DesktopIconName(image);
  if (name == nil) {
    return nil;
  }
  NSMutableArray *candidates = [NSMutableArray arrayWithObject:name];
  for (NSString *size in @[ @"256x256", @"512x512", @"128x128", @"64x64", @"48x48" ]) {
    [candidates
        addObject:[NSString stringWithFormat:@"usr/share/icons/hicolor/%@/apps/%@", size, name]];
  }
  [candidates addObject:[@"usr/share/pixmaps/" stringByAppendingString:name]];
  for (NSString *candidate in candidates) {
    icon = FileAtPath(image, [candidate stringByAppendingPathExtension:@"png"],
                      GWAppImageMaxIconBytes);
    if (IsUsablePNG(icon)) {
      return icon;
    }
    if (image->damaged) {
      return nil;
    }
  }
  return nil;
}

/* Reads the superblock at offset; NO with result set when the image is
 * not one this reader takes. */
static BOOL OpenImage(Image *image, uint64_t fileSize, uint64_t offset,
                      GWAppImageIconResult *result)
{
  uint8_t b[96];
  *result = GWAppImageIconDamaged;
  if (offset > fileSize || fileSize - offset < SuperblockSize) {
    return NO;
  }
  image->base = offset;
  image->length = fileSize - offset;
  image->budget = WorkBudget;
  if (!ReadRaw(image, 0, b, SuperblockSize) || LE32(b) != SquashMagic || LE16(b + 28) != 4 ||
      LE16(b + 30) != 0) {
    return NO;
  }
  uint32_t blockSize = LE32(b + 12);
  unsigned blockLog = LE16(b + 22);
  uint64_t bytesUsed = LE64(b + 40);
  if (blockLog < 12 || blockLog > 20 || blockSize != (1u << blockLog) ||
      bytesUsed > image->length || bytesUsed < SuperblockSize) {
    return NO;
  }
  image->compression = LE16(b + 20);
  if (!GWAppImageReadsCompression(image->compression)) {
    *result = GWAppImageIconUnsupported;
    return NO;
  }
  image->length = bytesUsed;
  image->blockSize = blockSize;
  image->fragmentCount = LE32(b + 16);
  image->rootReference = LE64(b + 32);
  image->inodeTable = LE64(b + 64);
  image->directoryTable = LE64(b + 72);
  image->fragmentTable = LE64(b + 80);
  if (image->inodeTable < SuperblockSize || image->inodeTable >= image->directoryTable ||
      image->directoryTable >= bytesUsed) {
    return NO;
  }
  image->packed = malloc(blockSize);
  image->block = malloc(blockSize);
  return image->packed != NULL && image->block != NULL;
}

NSData *GWAppImageIconOfFile(NSString *path, GWAppImageIconResult *result)
{
  GWAppImageIconResult ignored;
  if (result == NULL) {
    result = &ignored;
  }
  *result = GWAppImageIconNotAppImage;
  const char *name = [path fileSystemRepresentation];
  /* Not blocking on open: a pipe named like an AppImage would wait for a
   * writer forever. */
  int fd = name != NULL ? open(name, O_RDONLY | O_NONBLOCK) : -1;
  if (fd < 0) {
    return nil;
  }
  struct stat info;
  uint8_t head[64];
  NSData *icon = nil;
  Image *image = NULL;
  if (fstat(fd, &info) != 0 || !S_ISREG(info.st_mode) ||
      pread(fd, head, sizeof(head), 0) != (ssize_t)sizeof(head)) {
    close(fd);
    return nil;
  }
  NSData *headData = [NSData dataWithBytes:head length:sizeof(head)];
  if (!GWIsAppImageHead(headData)) {
    close(fd);
    return nil;
  }
  if (head[10] != 2) {
    /* Type 1: an ISO 9660 image, whose icon is not read. */
    *result = GWAppImageIconMissing;
    close(fd);
    return nil;
  }
  image = calloc(1, sizeof(Image));
  if (image != NULL) {
    image->fd = fd;
    if (OpenImage(image, (uint64_t)info.st_size, GWAppImagePayloadOffset(headData), result)) {
      icon = IconOfImage(image);
      *result = icon != nil      ? GWAppImageIconRead
                : image->damaged ? GWAppImageIconDamaged
                                 : GWAppImageIconMissing;
    }
    free(image->packed);
    free(image->block);
    free(image);
  }
  close(fd);
  return icon;
}
