/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWClassicFile.h"
#import "GSFileMetadata.h"
#import "GWAlias.h"
#import "GWFileCopier.h"

#include <errno.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

enum { FinderInfoSize = 32 };
/* Icons come out of forks this large at most. */
static const off_t ForkMax = 64 << 20;

static uint32_t Big32(const uint8_t *p)
{
  return ((uint32_t)p[0] << 24) | (p[1] << 16) | (p[2] << 8) | p[3];
}

static uint16_t Big16(const uint8_t *p)
{
  return (uint16_t)((p[0] << 8) | p[1]);
}

#pragma mark - Helper files

NSArray *GWClassicHelperNames(void)
{
  return @[ @".finf", @".rsrc" ];
}

BOOL GWIsClassicHelperName(NSString *name)
{
  return [name isEqualToString:@".finf"] || [name isEqualToString:@".rsrc"];
}

NSString *GWClassicHelperPath(NSString *path, NSString *kind)
{
  return [[[path stringByDeletingLastPathComponent] stringByAppendingPathComponent:kind]
      stringByAppendingPathComponent:[path lastPathComponent]];
}

BOOL GWCarryClassicHelpers(NSString *source, NSString *destination, BOOL move)
{
  BOOL all = YES;
  int failure = 0;
  for (NSString *kind in GWClassicHelperNames()) {
    NSString *from = GWClassicHelperPath(source, kind);
    NSString *to = GWClassicHelperPath(destination, kind);
    const char *f = [from fileSystemRepresentation];
    const char *t = [to fileSystemRepresentation];
    struct stat fs;
    struct stat ts;
    BOOL has = lstat(f, &fs) == 0 && S_ISREG(fs.st_mode);
    /* A change of case on a folding file system: one file, two names. */
    if (has && lstat(t, &ts) == 0 && fs.st_dev == ts.st_dev && fs.st_ino == ts.st_ino) {
      if (move && rename(f, t) != 0) {
        failure = errno;
        all = NO;
      }
      continue;
    }
    unlink(t);
    if (!has) {
      continue;
    }
    NSString *folder = [to stringByDeletingLastPathComponent];
    if (mkdir([folder fileSystemRepresentation], 0777) != 0 && errno != EEXIST) {
      failure = errno;
      all = NO;
      continue;
    }
    if (!move || rename(f, t) != 0) {
      NSError *error = nil;
      if (!GWCopyFileData(from, to, nil, nil, NULL, &error)) {
        failure = error != nil ? (int)[error code] : EIO;
        all = NO;
        continue;
      }
      if (move) {
        unlink(f);
      }
    }
    if (move) {
      /* Fails while other items keep helpers there. */
      rmdir([[from stringByDeletingLastPathComponent] fileSystemRepresentation]);
    }
  }
  errno = failure;
  return all;
}

void GWRemoveClassicHelpers(NSString *path)
{
  for (NSString *kind in GWClassicHelperNames()) {
    NSString *helper = GWClassicHelperPath(path, kind);
    unlink([helper fileSystemRepresentation]);
    rmdir([[helper stringByDeletingLastPathComponent] fileSystemRepresentation]);
  }
}

#pragma mark - Metadata

static NSData *Contents(NSString *path, off_t limit)
{
  struct stat st;
  if (lstat([path fileSystemRepresentation], &st) != 0 || !S_ISREG(st.st_mode) || st.st_size <= 0 ||
      st.st_size > limit) {
    return nil;
  }
  return [NSData dataWithContentsOfFile:path];
}

/* The order Blue reads them in. */
NSData *GWClassicFinderInfo(NSString *path)
{
  NSData *info = Contents(GWClassicHelperPath(path, @".finf"), 4096);
  if ([info length] < 16) {
    info = [GWAlias finderInfoAtPath:path];
  }
  if ([info length] < 16) {
    return nil;
  }
  return [info length] > FinderInfoSize ? [info subdataWithRange:NSMakeRange(0, FinderInfoSize)]
                                        : info;
}

NSData *GWClassicResourceFork(NSString *path)
{
  NSData *fork = Contents(GWClassicHelperPath(path, @".rsrc"), ForkMax);
  return fork ?: [GWAlias resourceForkAtPath:path];
}

/* A program or script of this system, whatever its metadata says. */
static BOOL RunsHere(NSString *path)
{
  int fd = open([path fileSystemRepresentation], O_RDONLY | O_NONBLOCK);
  if (fd < 0) {
    return NO;
  }
  unsigned char head[4] = { 0 };
  ssize_t got = read(fd, head, sizeof(head));
  close(fd);
  return (got == 4 && memcmp(head, "\177ELF", 4) == 0) || (got >= 2 && memcmp(head, "#!", 2) == 0);
}

GWClassicRole GWClassicRoleOfFile(NSString *path)
{
  struct stat st;
  path = [path stringByResolvingSymlinksInPath];
  if (stat([path fileSystemRepresentation], &st) != 0 || !S_ISREG(st.st_mode)) {
    return GWClassicRoleNone;
  }
  NSData *info = GWClassicFinderInfo(path);
  if (info == nil) {
    return GWClassicRoleNone;
  }
  const uint8_t *p = [info bytes];
  uint32_t type = Big32(p);
  /* Aliases are the file manager's own to follow. */
  if (type == 0 || type == 0x20202020u || type == 0x3f3f3f3fu || type == 0x616c6973u ||
      (Big16(p + 8) & 0x8000) != 0 || RunsHere(path)) {
    return GWClassicRoleNone;
  }
  return type == 0x4150504cu ? GWClassicRoleApplication : GWClassicRoleDocument;
}

#pragma mark - Disk images

static BOOL ReadAt(int fd, off_t offset, void *buffer, size_t length)
{
  return pread(fd, buffer, length, offset) == (ssize_t)length;
}

/* The master directory block of a volume that starts at base. */
static BOOL VolumeAt(int fd, off_t base)
{
  unsigned char signature[2];
  if (!ReadAt(fd, base + 1024, signature, 2)) {
    return NO;
  }
  uint16_t word = Big16(signature);
  return word == 0x4244 /* BD, HFS */ || word == 0x482b /* H+ */ || word == 0xd2d7 /* MFS */;
}

/* A partition map with an HFS partition in it. */
static BOOL PartitionedHFS(int fd)
{
  unsigned char block[512];
  if (!ReadAt(fd, 0, block, 2) || Big16(block) != 0x4552 /* ER */) {
    return NO;
  }
  uint32_t count = 1;
  for (uint32_t i = 0; i < count && i < 64; i++) {
    if (!ReadAt(fd, 512 * (off_t)(i + 1), block, sizeof(block)) || Big16(block) != 0x504d) {
      return NO;
    }
    count = Big32(block + 4);
    if (strncmp((const char *)block + 48, "Apple_HFS", 32) == 0) {
      return YES;
    }
  }
  return NO;
}

BOOL GWIsClassicDiskImage(NSString *path)
{
  NSString *extension = [[path pathExtension] lowercaseString];
  if (![@[ @"dsk", @"iso", @"toast", @"img" ] containsObject:extension]) {
    return NO;
  }
  int fd = open([path fileSystemRepresentation], O_RDONLY | O_NONBLOCK);
  if (fd < 0) {
    return NO;
  }
  struct stat st;
  BOOL classic = NO;
  if (fstat(fd, &st) == 0 && S_ISREG(st.st_mode)) {
    unsigned char header[84];
    /* DiskCopy 4.2: an 84 byte header, a short name first. */
    BOOL diskCopy = ReadAt(fd, 0, header, sizeof(header)) && header[0] >= 1 && header[0] < 64 &&
                    Big16(header + 82) == 0x0100;
    classic = PartitionedHFS(fd) || VolumeAt(fd, 0) || (diskCopy && VolumeAt(fd, 84));
    char cd[5];
    if (classic && ([extension isEqualToString:@"iso"] || [extension isEqualToString:@"img"]) &&
        ReadAt(fd, 32769, cd, 5) && memcmp(cd, "CD001", 5) == 0) {
      classic = NO;
    }
  }
  close(fd);
  return classic;
}

#pragma mark - Icons

static NSData *Resource(const char *type, int ident, NSData *fork)
{
  const uint8_t *t = (const uint8_t *)type;
  return [GSFileMetadata dataForResourceType:Big32(t) resourceID:ident inFork:fork];
}

/* The id of the 'ICN#' the bundle gives the application's own type. */
static BOOL BundleIcon(NSData *fork, int *ident)
{
  NSData *bundle = [GSFileMetadata firstDataForResourceType:0x424e444cu /* BNDL */ inFork:fork];
  const uint8_t *p = [bundle bytes];
  NSUInteger length = [bundle length];
  if (length < 8) {
    return NO;
  }
  NSUInteger types = (NSUInteger)Big16(p + 6) + 1;
  NSUInteger at = 8;
  /* Local id and resource id pairs of the file references and icons. */
  const uint8_t *refs = NULL;
  const uint8_t *icons = NULL;
  NSUInteger refCount = 0;
  NSUInteger iconCount = 0;
  for (NSUInteger i = 0; i < types && at + 6 <= length; i++) {
    uint32_t type = Big32(p + at);
    NSUInteger count = (NSUInteger)Big16(p + at + 4) + 1;
    at += 6;
    if (count > (length - at) / 4) {
      return NO;
    }
    if (type == 0x46524546u /* FREF */) {
      refs = p + at;
      refCount = count;
    }
    else if (type == 0x49434e23u /* ICN# */) {
      icons = p + at;
      iconCount = count;
    }
    at += 4 * count;
  }
  for (NSUInteger i = 0; i < refCount; i++) {
    NSData *ref = Resource("FREF", (int16_t)Big16(refs + 4 * i + 2), fork);
    const uint8_t *r = [ref bytes];
    if ([ref length] < 6 || Big32(r) != 0x4150504cu /* APPL */) {
      continue;
    }
    for (NSUInteger j = 0; j < iconCount; j++) {
      if (Big16(icons + 4 * j) == Big16(r + 4)) {
        *ident = (int16_t)Big16(icons + 4 * j + 2);
        return YES;
      }
    }
  }
  return NO;
}

/* The standard colors of 16 and 256 color icons. */
static void Color(unsigned index, BOOL deep, uint8_t *rgb)
{
  static const uint32_t four[16] = { 0xffffff, 0xfcf305, 0xff6403, 0xdd0907, 0xf20884, 0x4700a5,
                                     0x0000d3, 0x02abea, 0x1fb714, 0x006412, 0x562c05, 0x90713a,
                                     0xc0c0c0, 0x808080, 0x404040, 0x000000 };
  uint32_t c = 0;
  if (!deep) {
    c = four[index & 15];
  }
  else if (index < 215) {
    unsigned r = 255 - 51 * (index / 36);
    unsigned g = 255 - 51 * (index / 6 % 6);
    unsigned b = 255 - 51 * (index % 6);
    c = (r << 16) | (g << 8) | b;
  }
  else if (index < 255) {
    static const uint8_t ramp[10] = { 0xee, 0xdd, 0xbb, 0xaa, 0x88, 0x77, 0x55, 0x44, 0x22, 0x11 };
    unsigned v = ramp[(index - 215) % 10];
    unsigned which = (index - 215) / 10;
    c = which == 0 ? v << 16 : which == 1 ? v << 8 : which == 2 ? v : (v << 16) | (v << 8) | v;
  }
  rgb[0] = (uint8_t)(c >> 16);
  rgb[1] = (uint8_t)(c >> 8);
  rgb[2] = (uint8_t)c;
}

static NSData *IconPixels(NSData *fork, int ident)
{
  NSData *mono = Resource("ICN#", ident, fork);
  if ([mono length] < 256) {
    return nil;
  }
  NSData *deep = Resource("icl8", ident, fork);
  NSData *four = Resource("icl4", ident, fork);
  const uint8_t *bits = [mono bytes];
  NSMutableData *pixels = [NSMutableData dataWithLength:32 * 32 * 4];
  uint8_t *out = [pixels mutableBytes];
  for (unsigned i = 0; i < 32 * 32; i++, out += 4) {
    uint8_t bit = (uint8_t)(0x80 >> (i % 8));
    if ((bits[128 + i / 8] & bit) == 0) {
      continue;
    }
    if ([deep length] >= 1024) {
      Color(((const uint8_t *)[deep bytes])[i], YES, out);
    }
    else if ([four length] >= 512) {
      uint8_t pair = ((const uint8_t *)[four bytes])[i / 2];
      Color(i % 2 == 0 ? pair >> 4 : pair & 15, NO, out);
    }
    else {
      memset(out, (bits[i / 8] & bit) != 0 ? 0 : 255, 3);
    }
    out[3] = 255;
  }
  return pixels;
}

NSData *GWClassicIconPixels(NSString *path)
{
  path = [path stringByResolvingSymlinksInPath];
  NSData *info = GWClassicFinderInfo(path);
  if (info == nil) {
    return nil;
  }
  const uint8_t *p = [info bytes];
  BOOL custom = (Big16(p + 8) & 0x0400) != 0;
  BOOL application = Big32(p) == 0x4150504cu;
  if (!custom && !application) {
    return nil;
  }
  NSData *fork = GWClassicResourceFork(path);
  if (fork == nil) {
    return nil;
  }
  NSData *pixels = custom ? IconPixels(fork, -16455) : nil;
  if (pixels == nil && application) {
    int ident = 128;
    (void)BundleIcon(fork, &ident);
    pixels = IconPixels(fork, ident) ?: (ident != 128 ? IconPixels(fork, 128) : nil);
  }
  return pixels;
}
