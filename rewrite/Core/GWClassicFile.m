/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWClassicFile.h"
#import "GSFileMetadata.h"
#import "GWAlias.h"
#import "GWFileCopier.h"
#import "GWStallGuard.h"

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

#pragma mark - Archives

/* A MacBinary header, so that other ".bin" files are left alone. */
static BOOL IsMacBinary(const uint8_t *p, size_t length)
{
  return length >= 128 && p[0] == 0 && p[74] == 0 && p[82] == 0 && p[1] >= 1 && p[1] <= 63 &&
         Big32(p + 83) < 0x800000 && Big32(p + 87) < 0x800000 &&
         (Big32(p + 83) | Big32(p + 87)) != 0;
}

static size_t HeadOf(NSString *path, uint8_t *head, size_t length)
{
  int fd = open([path fileSystemRepresentation], O_RDONLY | O_NONBLOCK);
  if (fd < 0) {
    return 0;
  }
  ssize_t got = read(fd, head, length);
  close(fd);
  return got > 0 ? (size_t)got : 0;
}

BOOL GWIsClassicEncoding(NSString *path)
{
  NSString *extension = [[path pathExtension] lowercaseString];
  return [extension isEqualToString:@"hqx"] || [extension isEqualToString:@"bin"];
}

BOOL GWIsClassicArchive(NSString *path)
{
  NSString *extension = [[path pathExtension] lowercaseString];
  if ([[[path lastPathComponent] stringByDeletingPathExtension] length] == 0) {
    extension = @"";
  }
  if ([@[ @"sit", @"sitx", @"cpt", @"hqx" ] containsObject:extension]) {
    return YES;
  }
  struct stat st;
  /* Menus ask about the selection: nothing is read where that may hang. */
  if ([GWStallGuard mayStallAtPath:path] || stat([path fileSystemRepresentation], &st) != 0 ||
      !S_ISREG(st.st_mode)) {
    return NO;
  }
  uint8_t head[128] = { 0 };
  if ([extension isEqualToString:@"bin"]) {
    return IsMacBinary(head, HeadOf(path, head, sizeof(head)));
  }
  if ([extension isEqualToString:@"sea"]) {
    size_t got = HeadOf(path, head, sizeof(head));
    return (got >= 4 && memcmp(head, "SIT!", 4) == 0) ||
           (got >= 7 && memcmp(head, "StuffIt", 7) == 0);
  }
  if ([extension length] > 0) {
    return NO;
  }
  NSData *info = GWClassicFinderInfo(path);
  if (info == nil) {
    return NO;
  }
  uint32_t type = Big32([info bytes]);
  return type == 0x53495421u /* SIT! */ || type == 0x53495444u /* SITD */ ||
         type == 0x53495435u /* SIT5 */ || type == 0x50414354u /* PACT */;
}

static BOOL SafeMember(NSString *name)
{
  if ([name length] == 0 || [name hasPrefix:@"/"]) {
    return NO;
  }
  return ![[name componentsSeparatedByString:@"/"] containsObject:@".."];
}

static void Put32(uint8_t *p, uint32_t value)
{
  p[0] = (uint8_t)(value >> 24);
  p[1] = (uint8_t)(value >> 16);
  p[2] = (uint8_t)(value >> 8);
  p[3] = (uint8_t)value;
}

NSDictionary *GWClassicArchiveMembers(NSData *listing, BOOL *encrypted, NSString **unsafe)
{
  *encrypted = NO;
  *unsafe = nil;
  id parsed = [listing length] > 0
                  ? [NSJSONSerialization JSONObjectWithData:listing options:0 error:NULL]
                  : nil;
  if (![parsed isKindOfClass:[NSDictionary class]] || [parsed objectForKey:@"lsarError"] != nil ||
      ![[parsed objectForKey:@"lsarContents"] isKindOfClass:[NSArray class]]) {
    return nil;
  }
  NSMutableDictionary *members = [NSMutableDictionary dictionary];
  for (NSDictionary *entry in [parsed objectForKey:@"lsarContents"]) {
    NSString *name = [entry objectForKey:@"XADFileName"];
    if (![name isKindOfClass:[NSString class]] || !SafeMember(name) ||
        [[entry objectForKey:@"XADIsLink"] boolValue]) {
      *unsafe = [name isKindOfClass:[NSString class]] ? name : @"";
      return nil;
    }
    if ([[entry objectForKey:@"XADIsEncrypted"] boolValue]) {
      *encrypted = YES;
      return nil;
    }
    if ([[entry objectForKey:@"XADIsDirectory"] boolValue]) {
      continue;
    }
    NSNumber *type = [entry objectForKey:@"XADFileType"];
    NSData *info = [NSData data];
    if ([type unsignedIntValue] != 0) {
      uint8_t bytes[FinderInfoSize] = { 0 };
      Put32(bytes, [type unsignedIntValue]);
      Put32(bytes + 4, [[entry objectForKey:@"XADFileCreator"] unsignedIntValue]);
      unsigned flags = [[entry objectForKey:@"XADFinderFlags"] unsignedIntValue];
      bytes[8] = (uint8_t)(flags >> 8);
      bytes[9] = (uint8_t)flags;
      info = [NSData dataWithBytes:bytes length:sizeof(bytes)];
    }
    /* A fork is its own entry of the same name. */
    if ([info length] > 0 || [members objectForKey:name] == nil) {
      [members setObject:info forKey:name];
    }
  }
  return members;
}

#pragma mark - Resource forks

/* Calls block for every resource; NO when the fork is damaged. */
static BOOL EachResource(NSData *fork, void (^block)(uint32_t type, int ident, size_t size))
{
  const uint8_t *p = [fork bytes];
  size_t length = [fork length];
  if (length < 16 + 28 + 2) {
    return NO;
  }
  uint32_t dataOffset = Big32(p);
  uint32_t mapOffset = Big32(p + 4);
  uint32_t dataLength = Big32(p + 8);
  uint32_t mapLength = Big32(p + 12);
  if (dataOffset < 16 || mapOffset < 16 || mapLength < 30 || dataOffset > length ||
      dataLength > length - dataOffset || mapOffset > length || mapLength > length - mapOffset) {
    return NO;
  }
  const uint8_t *map = p + mapOffset;
  size_t types = Big16(map + 24);
  if (types + 2 > mapLength) {
    return NO;
  }
  size_t count = (Big16(map + types) + 1) & 0xffff;
  if (types + 2 + 8 * count > mapLength) {
    return NO;
  }
  for (size_t i = 0; i < count; i++) {
    const uint8_t *t = map + types + 2 + 8 * i;
    size_t n = (size_t)Big16(t + 4) + 1;
    size_t refs = types + Big16(t + 6);
    if (refs + 12 * n > mapLength) {
      return NO;
    }
    for (size_t j = 0; j < n; j++) {
      const uint8_t *r = map + refs + 12 * j;
      uint32_t at = ((uint32_t)r[5] << 16) | (r[6] << 8) | r[7];
      if (at + 4 > dataLength) {
        return NO;
      }
      uint32_t size = Big32(p + dataOffset + at);
      if (size > dataLength - at - 4) {
        return NO;
      }
      block(Big32(t), (int16_t)Big16(r), size);
    }
  }
  return YES;
}

static NSString *TypeName(uint32_t type)
{
  uint8_t bytes[4];
  Put32(bytes, type);
  return [[NSString alloc] initWithBytes:bytes length:4 encoding:NSMacOSRomanStringEncoding];
}

NSDictionary *GWClassicResourceTypes(NSData *fork)
{
  NSMutableDictionary *types = [NSMutableDictionary dictionary];
  BOOL sound = EachResource(fork, ^(uint32_t type, int ident, size_t size) {
    (void)ident;
    (void)size;
    NSString *name = TypeName(type);
    [types setObject:@([[types objectForKey:name] intValue] + 1) forKey:name];
  });
  return sound ? types : nil;
}

BOOL GWClassicForkFile(NSData *data, NSData **fork, NSData **info)
{
  *fork = nil;
  *info = nil;
  if ([data length] >= 26 && Big32([data bytes]) == 0x00051607u) {
    *fork = [GWAlias entry:2 inAppleDouble:data];
    *info = [GWAlias entry:9 inAppleDouble:data];
    if ([*info length] < 16) {
      *info = nil;
    }
  }
  else {
    *fork = data;
  }
  if (GWClassicResourceTypes(*fork) == nil) {
    *fork = nil;
    return NO;
  }
  return YES;
}

NSString *GWClassicForkOwner(NSString *path)
{
  if (![[[path pathExtension] lowercaseString] isEqualToString:@"rsrc"]) {
    return nil;
  }
  NSString *owner = [path stringByDeletingPathExtension];
  struct stat st;
  if ([[owner lastPathComponent] length] == 0 || stat([owner fileSystemRepresentation], &st) != 0 ||
      !S_ISREG(st.st_mode)) {
    return nil;
  }
  return owner;
}

/* The fragments of a 'cfrg' resource name the processor each is for. */
static BOOL HasPowerPCFragment(NSData *fork)
{
  NSData *list = [GSFileMetadata firstDataForResourceType:0x63667267u /* cfrg */ inFork:fork];
  const uint8_t *p = [list bytes];
  size_t length = [list length];
  if (length < 32) {
    return NO;
  }
  uint32_t count = Big32(p + 28);
  size_t at = 32;
  for (uint32_t i = 0; i < count && i < 256 && at + 42 <= length; i++) {
    if (Big32(p + at) == 0x70777063u /* pwpc */) {
      return YES;
    }
    size_t size = Big16(p + at + 40);
    if (size < 42) {
      break;
    }
    at += size;
  }
  return NO;
}

/* Code of a 68k program; a PowerPC only program often keeps a stub of a few
 * hundred bytes that says what it needs. */
static size_t CodeBytes(NSData *fork, BOOL *jumpTable)
{
  __block size_t bytes = 0;
  __block BOOL table = NO;
  EachResource(fork, ^(uint32_t type, int ident, size_t size) {
    if (type == 0x434f4445u /* CODE */) {
      if (ident == 0) {
        table = YES;
      }
      else {
        bytes += size;
      }
    }
  });
  *jumpTable = table;
  return bytes;
}

BOOL GWClassicForkIsApplication(NSData *fork, NSData *info)
{
  if ([info length] >= 4) {
    return Big32([info bytes]) == 0x4150504cu /* APPL */;
  }
  BOOL table = NO;
  (void)CodeBytes(fork, &table);
  return table || HasPowerPCFragment(fork);
}

BOOL GWClassicNeedsPowerPC(NSString *path)
{
  path = [path stringByResolvingSymlinksInPath];
  uint8_t head[12] = { 0 };
  if (HeadOf(path, head, sizeof(head)) == sizeof(head) && memcmp(head, "Joy!peff", 8) == 0 &&
      memcmp(head + 8, "pwpc", 4) == 0) {
    BOOL table = NO;
    NSData *fork = GWClassicResourceFork(path);
    return fork == nil || CodeBytes(fork, &table) < 4096;
  }
  NSData *fork = GWClassicResourceFork(path);
  if (fork == nil || !HasPowerPCFragment(fork)) {
    return NO;
  }
  BOOL table = NO;
  return CodeBytes(fork, &table) < 4096;
}

NSString *GWClassicBackendOverride(BOOL needsPowerPC, NSString *chosen, NSArray *available)
{
  /* Previous runs a NeXT, the others without PowerPC a 68k Mac. */
  NSArray *wrong = needsPowerPC ? @[ @"MiniVMac", @"BasiliskII", @"Executor2000", @"Previous" ]
                                : @[ @"Previous" ];
  if (![available containsObject:chosen] || ![wrong containsObject:chosen]) {
    return nil;
  }
  for (NSString *name in @[ @"SheepRazor", @"DingusPPC" ]) {
    if ([available containsObject:name]) {
      return name;
    }
  }
  return nil;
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
