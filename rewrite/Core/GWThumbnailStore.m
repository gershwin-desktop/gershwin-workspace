/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWThumbnailStore.h"

#include <fcntl.h>
#include <limits.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <unistd.h>

NSString *const GWThumbnailKindThumbnail = @"thumbnail";
NSString *const GWThumbnailKindIcon = @"icon";
NSString *const GWThumbnailKindFailure = @"failure";
NSString *const GWThumbnailsDidChangeNotification = @"GWThumbnailsDidChangeNotification";
NSString *const GWThumbnailCreatedKey = @"created";
NSString *const GWThumbnailDeletedKey = @"deleted";
const NSUInteger GWThumbnailPixelSize = 512;

static NSString *const IndexName = @"thumbnails.plist";
static NSString *const Software = @"Gershwin Workspace";

#pragma mark - PNG

static uint32_t ReadBE32(const unsigned char *b)
{
  return ((uint32_t)b[0] << 24) | ((uint32_t)b[1] << 16) | ((uint32_t)b[2] << 8) | (uint32_t)b[3];
}

static void AppendBE32(NSMutableData *d, uint32_t v)
{
  unsigned char b[4] = { (unsigned char)(v >> 24), (unsigned char)(v >> 16),
                         (unsigned char)(v >> 8), (unsigned char)v };
  [d appendBytes:b length:4];
}

/* The CRC of the PNG chunk format (ISO 3309 polynomial, reflected). */
static uint32_t ChunkCRC(const unsigned char *bytes, NSUInteger length)
{
  static uint32_t table[256];
  static BOOL ready;
  /* Workers write thumbnails on several threads at once. */
  @synchronized([GWThumbnailStore class]) {
    if (!ready) {
      for (uint32_t n = 0; n < 256; n++) {
        uint32_t c = n;
        for (int k = 0; k < 8; k++) {
          c = (c & 1) ? 0xEDB88320U ^ (c >> 1) : c >> 1;
        }
        table[n] = c;
      }
      ready = YES;
    }
  }
  uint32_t c = 0xFFFFFFFFU;
  for (NSUInteger i = 0; i < length; i++) {
    c = table[(c ^ bytes[i]) & 0xFF] ^ (c >> 8);
  }
  return c ^ 0xFFFFFFFFU;
}

static void AppendChunk(NSMutableData *out, const char *type, NSData *body)
{
  AppendBE32(out, (uint32_t)[body length]);
  NSMutableData *crcPart = [NSMutableData dataWithBytes:type length:4];
  [crcPart appendData:body];
  [out appendData:crcPart];
  AppendBE32(out, ChunkCRC([crcPart bytes], [crcPart length]));
}

static BOOL IsPNG(NSData *png)
{
  return [png length] >= 8 && memcmp([png bytes], "\x89PNG\r\n\x1a\n", 8) == 0;
}

NSData *GWPNGWithText(NSData *png, NSDictionary *text)
{
  if (!IsPNG(png)) {
    return nil;
  }
  const unsigned char *b = [png bytes];
  NSUInteger n = [png length], o = 8;
  NSMutableData *out = [NSMutableData dataWithBytes:b length:8];
  BOOL written = NO;
  /* Keywords in a fixed order, so equal facts give equal bytes. */
  NSArray *keys = [[text allKeys] sortedArrayUsingSelector:@selector(compare:)];
  while (o + 12 <= n) {
    uint32_t length = ReadBE32(b + o);
    if (o + 12 + length > n) {
      return nil;
    }
    const unsigned char *type = b + o + 4;
    if (!written && memcmp(type, "IDAT", 4) == 0) {
      for (NSString *key in keys) {
        NSMutableData *body = [[key dataUsingEncoding:NSISOLatin1StringEncoding
                                 allowLossyConversion:YES] mutableCopy];
        [body appendBytes:"" length:1];
        NSString *value = [[text objectForKey:key] description];
        /* tEXt is Latin-1; a path that is not keeps its UTF-8 bytes. */
        NSData *bytes = [value dataUsingEncoding:NSISOLatin1StringEncoding]
                            ?: [value dataUsingEncoding:NSUTF8StringEncoding];
        [body appendData:bytes];
        AppendChunk(out, "tEXt", body);
      }
      written = YES;
    }
    if (memcmp(type, "tEXt", 4) != 0 && memcmp(type, "zTXt", 4) != 0 &&
        memcmp(type, "iTXt", 4) != 0) {
      [out appendBytes:b + o length:12 + length];
    }
    o += 12 + length;
  }
  return written ? out : nil;
}

NSDictionary *GWPNGText(NSData *png)
{
  if (!IsPNG(png)) {
    return nil;
  }
  NSMutableDictionary *text = [NSMutableDictionary dictionary];
  const unsigned char *b = [png bytes];
  NSUInteger n = [png length], o = 8;
  while (o + 12 <= n) {
    uint32_t length = ReadBE32(b + o);
    if (o + 12 + length > n || memcmp(b + o + 4, "IDAT", 4) == 0) {
      break;
    }
    if (memcmp(b + o + 4, "tEXt", 4) == 0) {
      const unsigned char *body = b + o + 8;
      const unsigned char *zero = memchr(body, 0, length);
      if (zero != NULL) {
        NSString *key = [[NSString alloc] initWithBytes:body
                                                 length:(NSUInteger)(zero - body)
                                               encoding:NSISOLatin1StringEncoding];
        NSUInteger valueLength = length - (NSUInteger)(zero - body) - 1;
        NSString *value = [[NSString alloc] initWithBytes:zero + 1
                                                   length:valueLength
                                                 encoding:NSUTF8StringEncoding]
                              ?: [[NSString alloc] initWithBytes:zero + 1
                                                          length:valueLength
                                                        encoding:NSISOLatin1StringEncoding];
        if (key != nil && value != nil) {
          [text setObject:value forKey:key];
        }
      }
    }
    o += 12 + length;
  }
  return text;
}

NSFileHandle *GWRegularFileHandle(NSString *path)
{
  /* Opening without blocking lets the check run before any read. */
  int fd = open([path fileSystemRepresentation], O_RDONLY | O_NONBLOCK);
  struct stat info;
  if (fd < 0) {
    return nil;
  }
  if (fstat(fd, &info) != 0 || !S_ISREG(info.st_mode)) {
    close(fd);
    return nil;
  }
  return [[NSFileHandle alloc] initWithFileDescriptor:fd closeOnDealloc:YES];
}

BOOL GWImageHeadSize(NSData *head, NSUInteger *width, NSUInteger *height)
{
  const unsigned char *b = [head bytes];
  NSUInteger n = [head length];
  if (n >= 24 && IsPNG(head) && memcmp(b + 12, "IHDR", 4) == 0) {
    *width = ReadBE32(b + 16);
    *height = ReadBE32(b + 20);
    return YES;
  }
  if (n >= 10 && memcmp(b, "GIF8", 4) == 0) {
    *width = b[6] | (b[7] << 8);
    *height = b[8] | (b[9] << 8);
    return YES;
  }
  if (n >= 26 && b[0] == 'B' && b[1] == 'M') {
    int32_t w = (int32_t)(b[18] | (b[19] << 8) | (b[20] << 16) | ((uint32_t)b[21] << 24));
    int32_t h = (int32_t)(b[22] | (b[23] << 8) | (b[24] << 16) | ((uint32_t)b[25] << 24));
    *width = (NSUInteger)(w < 0 ? -w : w);
    *height = (NSUInteger)(h < 0 ? -h : h);
    return YES;
  }
  if (n >= 4 && b[0] == 0xFF && b[1] == 0xD8) {
    /* Walk the markers to the first start-of-frame. */
    NSUInteger o = 2;
    while (o + 9 < n) {
      if (b[o] != 0xFF) {
        return NO;
      }
      unsigned char marker = b[o + 1];
      NSUInteger length = ((NSUInteger)b[o + 2] << 8) | b[o + 3];
      BOOL frame =
          marker >= 0xC0 && marker <= 0xCF && marker != 0xC4 && marker != 0xC8 && marker != 0xCC;
      if (frame) {
        *height = ((NSUInteger)b[o + 5] << 8) | b[o + 6];
        *width = ((NSUInteger)b[o + 7] << 8) | b[o + 8];
        return YES;
      }
      o += 2 + length;
    }
  }
  return NO;
}

#pragma mark - Store

@implementation GWThumbnailStore {
  NSMutableDictionary *_entries; /* nil until first use */
  NSMutableDictionary *_pending; /* source -> entry or NSNull */
  NSMutableArray *_created;
  NSMutableArray *_deleted;
  BOOL _flushScheduled;
  NSCondition *_cleanupWake; /* names the running cleanup thread; nil when stopped */
}

+ (instancetype)sharedStore
{
  static GWThumbnailStore *shared;
  @synchronized(self) {
    if (shared == nil) {
      NSString *folder = [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Thumbnails"];
      shared = [[self alloc] initWithFolder:folder writable:NO];
    }
  }
  return shared;
}

- (instancetype)initWithFolder:(NSString *)folder writable:(BOOL)writable
{
  self = [super init];
  if (self != nil) {
    _folder = [folder copy];
    _writable = writable;
    _writeDelay = 1.0;
    _pending = [NSMutableDictionary dictionary];
    _created = [NSMutableArray array];
    _deleted = [NSMutableArray array];
  }
  return self;
}

+ (NSDictionary *)stampOfPath:(NSString *)path
{
  struct stat st;
  const char *p = [path fileSystemRepresentation];
  if (p == NULL || stat(p, &st) != 0 || access(p, R_OK) != 0) {
    return nil;
  }
  return @{ @"mtime" : @((double)st.st_mtime), @"size" : @((unsigned long long)st.st_size) };
}

- (NSString *)indexPath
{
  return [_folder stringByAppendingPathComponent:IndexName];
}

- (NSMutableDictionary *)loadedEntries
{
  if (_entries == nil) {
    NSDictionary *disk = [NSDictionary dictionaryWithContentsOfFile:[self indexPath]];
    _entries = [disk isKindOfClass:[NSDictionary class]] ? [disk mutableCopy]
                                                         : [NSMutableDictionary dictionary];
    /* An earlier index kept a bare file name: an entry without a stamp,
     * adopted when first looked up (S-LOOK-410). */
    for (NSString *source in [_entries allKeys]) {
      id entry = [_entries objectForKey:source];
      if ([entry isKindOfClass:[NSString class]]) {
        [_entries setObject:@{ @"file" : entry, @"kind" : GWThumbnailKindThumbnail } forKey:source];
      }
      else if (![entry isKindOfClass:[NSDictionary class]]) {
        [_entries removeObjectForKey:source];
      }
    }
  }
  return _entries;
}

- (NSDictionary *)entries
{
  @synchronized(self) {
    return [[self loadedEntries] copy];
  }
}

static BOOL StampMatches(NSDictionary *entry, NSDictionary *stamp)
{
  return stamp != nil && [[entry objectForKey:@"mtime"] isEqual:[stamp objectForKey:@"mtime"]] &&
         [[entry objectForKey:@"size"] isEqual:[stamp objectForKey:@"size"]];
}

- (NSDictionary *)currentEntryForSource:(NSString *)source
{
  NSDictionary *stamp = [GWThumbnailStore stampOfPath:source];
  if (stamp == nil) {
    return nil;
  }
  @synchronized(self) {
    NSDictionary *entry = [[self loadedEntries] objectForKey:source];
    if (entry != nil && [entry objectForKey:@"mtime"] == nil && _writable) {
      /* Adopted: the entry takes the source's stamp of now (S-LOOK-410). */
      NSMutableDictionary *adopted = [entry mutableCopy];
      [adopted addEntriesFromDictionary:stamp];
      [self setEntry:adopted forSource:source];
      return adopted;
    }
    return StampMatches(entry, stamp) ? entry : nil;
  }
}

- (NSString *)imagePathForSource:(NSString *)source
{
  NSDictionary *entry = [self currentEntryForSource:source];
  NSString *file = [entry objectForKey:@"file"];
  if ([[entry objectForKey:@"kind"] isEqual:GWThumbnailKindFailure] || [file length] == 0) {
    return nil;
  }
  NSString *path = [_folder stringByAppendingPathComponent:file];
  return [[NSFileManager defaultManager] fileExistsAtPath:path] ? path : nil;
}

- (BOOL)hasFailureForSource:(NSString *)source
{
  return
      [[[self currentEntryForSource:source] objectForKey:@"kind"] isEqual:GWThumbnailKindFailure];
}

/* A stable file name per source; FNV-1a of the path. */
static NSString *FileNameForSource(NSString *source)
{
  const char *p = [source fileSystemRepresentation];
  uint64_t h = 1469598103934665603ULL;
  for (; p != NULL && *p != '\0'; p++) {
    h ^= (unsigned char)*p;
    h *= 1099511628211ULL;
  }
  return [NSString stringWithFormat:@"%016llx.png", (unsigned long long)h];
}

- (void)setEntry:(id)entry forSource:(NSString *)source
{
  /* Called with the lock held. */
  if (entry == [NSNull null]) {
    [[self loadedEntries] removeObjectForKey:source];
    [_deleted addObject:source];
  }
  else {
    [[self loadedEntries] setObject:entry forKey:source];
    [_created addObject:source];
  }
  [_pending setObject:entry forKey:source];
  [self scheduleFlush];
}

- (BOOL)storePNG:(NSData *)png forSource:(NSString *)source kind:(NSString *)kind
{
  NSDictionary *stamp = [GWThumbnailStore stampOfPath:source];
  if (!_writable || stamp == nil) {
    return NO;
  }
  /* The store's own files are never stored (S-LOOK-408). */
  if ([source hasPrefix:[_folder stringByAppendingString:@"/"]]) {
    return NO;
  }
  NSDictionary *text = @{
    @"GW::Path" : source,
    @"GW::Kind" : kind,
    @"GW::MTime" : [stamp objectForKey:@"mtime"],
    @"GW::Size" : [stamp objectForKey:@"size"],
    @"Software" : Software
  };
  NSData *tagged = GWPNGWithText(png, text);
  if (tagged == nil) {
    return NO;
  }
  NSString *file = FileNameForSource(source);
  [[NSFileManager defaultManager] createDirectoryAtPath:_folder
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  if (![tagged writeToFile:[_folder stringByAppendingPathComponent:file] atomically:YES]) {
    return NO;
  }
  NSMutableDictionary *entry = [stamp mutableCopy];
  [entry setObject:file forKey:@"file"];
  [entry setObject:kind forKey:@"kind"];
  @synchronized(self) {
    [self setEntry:entry forSource:source];
  }
  return YES;
}

- (void)recordFailureForSource:(NSString *)source
{
  NSDictionary *stamp = [GWThumbnailStore stampOfPath:source];
  if (!_writable || stamp == nil) {
    return;
  }
  NSMutableDictionary *entry = [stamp mutableCopy];
  [entry setObject:GWThumbnailKindFailure forKey:@"kind"];
  @synchronized(self) {
    [self setEntry:entry forSource:source];
  }
}

/* Whether path or one of the folders above it is in paths. */
static BOOL IsUnderOneOf(NSString *path, NSSet *paths)
{
  for (; [path length] > 1; path = [path stringByDeletingLastPathComponent]) {
    if ([paths containsObject:path]) {
      return YES;
    }
  }
  return NO;
}

- (void)removeEntriesUnderPaths:(NSArray *)paths
{
  if (!_writable || [paths count] == 0) {
    return;
  }
  NSSet *taken = [NSSet setWithArray:paths];
  @synchronized(self) {
    for (NSString *source in [[self loadedEntries] allKeys]) {
      if (!IsUnderOneOf(source, taken)) {
        continue;
      }
      NSString *file = [[[self loadedEntries] objectForKey:source] objectForKey:@"file"];
      if ([file length] > 0) {
        [[NSFileManager defaultManager]
            removeItemAtPath:[_folder stringByAppendingPathComponent:file]
                       error:NULL];
      }
      [self setEntry:[NSNull null] forSource:source];
    }
  }
}

#pragma mark Earlier layouts (S-LOOK-410)

static NSData *FileHead(NSString *path, NSUInteger length)
{
  NSFileHandle *file = [NSFileHandle fileHandleForReadingAtPath:path];
  NSData *head = [file readDataOfLength:length];
  [file closeFile];
  return head;
}

/* The source path a thumbnail of the freedesktop layout names. */
static NSString *SourceOfText(NSDictionary *text)
{
  NSString *path = [text objectForKey:@"GW::Path"];
  if ([path length] > 0) {
    return path;
  }
  NSString *uri = [text objectForKey:@"Thumb::URI"];
  if ([uri hasPrefix:@"file://"]) {
    return [[NSURL URLWithString:uri] path];
  }
  return nil;
}

/* Whether the text chunks of a stored picture describe the source as its
 * stamp is now; a chunk the picture lacks does not count against it. */
static BOOL TextDescribesStamp(NSDictionary *text, NSDictionary *stamp)
{
  id mtime = [text objectForKey:@"Thumb::MTime"] ?: [text objectForKey:@"GW::MTime"];
  id length = [text objectForKey:@"Thumb::Size"] ?: [text objectForKey:@"GW::Size"];
  return stamp != nil &&
         (mtime == nil || [mtime doubleValue] == [[stamp objectForKey:@"mtime"] doubleValue]) &&
         (length == nil || [length longLongValue] == [[stamp objectForKey:@"size"] longLongValue]);
}

- (NSUInteger)migrateFreedesktopFolder:(NSString *)cacheFolder
{
  if (!_writable) {
    return 0;
  }
  NSFileManager *manager = [NSFileManager defaultManager];
  NSUInteger adopted = 0;
  for (NSString *size in @[ @"normal", @"large", @"x-large", @"xx-large", @"fail" ]) {
    NSString *folder = [cacheFolder stringByAppendingPathComponent:size];
    NSMutableArray *files = [NSMutableArray array];
    for (NSString *name in [manager contentsOfDirectoryAtPath:folder error:NULL]) {
      if ([[[name pathExtension] lowercaseString] isEqualToString:@"png"]) {
        [files addObject:[folder stringByAppendingPathComponent:name]];
      }
    }
    /* The failure folder holds one folder per program. */
    if ([size isEqualToString:@"fail"]) {
      for (NSString *program in [manager contentsOfDirectoryAtPath:folder error:NULL]) {
        NSString *inner = [folder stringByAppendingPathComponent:program];
        for (NSString *name in [manager contentsOfDirectoryAtPath:inner error:NULL]) {
          if ([[[name pathExtension] lowercaseString] isEqualToString:@"png"]) {
            [files addObject:[inner stringByAppendingPathComponent:name]];
          }
        }
      }
    }
    for (NSString *file in files) {
      @autoreleasepool {
        NSDictionary *text = GWPNGText(FileHead(file, 64 * 1024));
        /* Entries of other programs are left alone. */
        if ([[text objectForKey:@"Software"] rangeOfString:@"Workspace"
                                                   options:NSCaseInsensitiveSearch]
                .location == NSNotFound) {
          continue;
        }
        NSString *source = SourceOfText(text);
        NSDictionary *stamp = source != nil ? [GWThumbnailStore stampOfPath:source] : nil;
        /* Only a picture that still describes its source moves; one the
         * store already has stays the store's. */
        BOOL current = TextDescribesStamp(text, stamp);
        BOOL known = NO;
        @synchronized(self) {
          known = source != nil && [[self loadedEntries] objectForKey:source] != nil;
        }
        if (current && !known) {
          BOOL failure = [file rangeOfString:@"/fail/"].location != NSNotFound;
          if (failure) {
            [self recordFailureForSource:source];
            adopted++;
          }
          else if ([self storePNG:[NSData dataWithContentsOfFile:file]
                        forSource:source
                             kind:GWThumbnailKindThumbnail]) {
            adopted++;
          }
        }
        [manager removeItemAtPath:file error:NULL];
      }
    }
  }
  return adopted;
}

#pragma mark Cleanup (S-LOOK-408)

const NSTimeInterval GWThumbnailMissingGrace = 30.0 * 24 * 3600;
/* A PNG this young may be one whose entry is about to be set. */
static const NSTimeInterval OrphanGrace = 60;

static BOOL PathExists(NSString *path)
{
  struct stat st;
  return stat([path fileSystemRepresentation], &st) == 0;
}

/* NO when the entry's source is gone for good or changed; sets *since to
 * the time a missing directory was first seen (0 when it is there). */
- (BOOL)keepEntry:(NSDictionary *)entry
        forSource:(NSString *)source
               at:(NSTimeInterval)now
            since:(NSTimeInterval *)since
{
  *since = 0;
  if (!PathExists(source)) {
    if (PathExists([source stringByDeletingLastPathComponent])) {
      return NO;
    }
    *since = [[entry objectForKey:@"missingSince"] doubleValue] ?: now;
    return now - *since < GWThumbnailMissingGrace;
  }
  NSDictionary *stamp = [GWThumbnailStore stampOfPath:source];
  /* An adopted entry has no stamp yet; an unreadable source cannot be judged. */
  return [entry objectForKey:@"mtime"] == nil || stamp == nil || StampMatches(entry, stamp);
}

- (NSUInteger)cleanupAtTime:(NSTimeInterval)now
{
  if (!_writable) {
    return 0;
  }
  /* The sources and files are judged without the lock, so lookups from
   * the main thread are not held up by a slow disk; a change is applied
   * only to an entry nobody replaced meanwhile. */
  NSFileManager *manager = [NSFileManager defaultManager];
  NSDictionary *all = [self entries];
  NSMutableDictionary *changes = [NSMutableDictionary dictionary];
  NSMutableSet *named = [NSMutableSet set];
  for (NSString *source in all) {
    NSDictionary *entry = [all objectForKey:source];
    NSTimeInterval since = 0;
    if (![self keepEntry:entry forSource:source at:now since:&since]) {
      [changes setObject:[NSNull null] forKey:source];
      continue;
    }
    if ([entry objectForKey:@"file"] != nil) {
      [named addObject:[entry objectForKey:@"file"]];
    }
    if (since != [[entry objectForKey:@"missingSince"] doubleValue]) {
      NSMutableDictionary *marked = [entry mutableCopy];
      [marked setObject:@(since) forKey:@"missingSince"];
      if (since == 0) {
        [marked removeObjectForKey:@"missingSince"];
      }
      [changes setObject:marked forKey:source];
    }
  }
  /* Files no entry names: adopted when their text still describes a live
   * source (an index update lost in a crash), else removed.  Only PNG
   * files are looked at, never the index, lock or marker. */
  NSMutableArray *orphans = [NSMutableArray array];
  for (NSString *name in [manager contentsOfDirectoryAtPath:_folder error:NULL]) {
    NSString *path = [_folder stringByAppendingPathComponent:name];
    NSDate *modified = [[manager attributesOfItemAtPath:path error:NULL] fileModificationDate];
    if (![[name pathExtension] isEqualToString:@"png"] || [named containsObject:name] ||
        now - [modified timeIntervalSince1970] < OrphanGrace) {
      continue;
    }
    NSDictionary *text = GWPNGText(FileHead(path, 64 * 1024));
    NSString *source = [text objectForKey:@"GW::Path"];
    NSMutableDictionary *entry = [[GWThumbnailStore stampOfPath:source] mutableCopy];
    if (entry != nil && [all objectForKey:source] == nil && TextDescribesStamp(text, entry)) {
      [entry setObject:name forKey:@"file"];
      [entry setObject:[text objectForKey:@"GW::Kind"] ?: GWThumbnailKindThumbnail
                forKey:@"kind"];
      [changes setObject:entry forKey:source];
    }
    else {
      [orphans addObject:path];
    }
  }
  NSUInteger dropped = 0;
  NSMutableArray *gone = [NSMutableArray arrayWithArray:orphans];
  @synchronized(self) {
    for (NSString *source in changes) {
      NSDictionary *before = [all objectForKey:source];
      NSDictionary *current = [[self loadedEntries] objectForKey:source];
      if (current != before && ![current isEqual:before]) {
        continue;
      }
      id change = [changes objectForKey:source];
      if (change == [NSNull null] && [before objectForKey:@"file"] != nil) {
        [gone addObject:[_folder stringByAppendingPathComponent:[before objectForKey:@"file"]]];
      }
      dropped += change == [NSNull null] ? 1 : 0;
      [self setEntry:change forSource:source];
    }
  }
  for (NSString *path in gone) {
    [manager removeItemAtPath:path error:NULL];
  }
  return dropped;
}

- (void)startCleanupAfter:(NSTimeInterval)delay interval:(NSTimeInterval)interval
{
  [self stopCleanup];
  _cleanupWake = [[NSCondition alloc] init];
  [NSThread detachNewThreadSelector:@selector(cleanupLoop:)
                           toTarget:self
                         withObject:@[ @(delay), @(interval) ]];
}

- (void)stopCleanup
{
  NSCondition *wake = _cleanupWake;
  [wake lock];
  _cleanupWake = nil;
  [wake broadcast];
  [wake unlock];
}

- (void)cleanupLoop:(NSArray *)times
{
  @autoreleasepool {
    [NSThread setThreadPriority:0.1];
    NSCondition *wake = _cleanupWake;
    NSTimeInterval wait = [[times objectAtIndex:0] doubleValue];
    for (;;) {
      [wake lock];
      NSDate *until = [NSDate dateWithTimeIntervalSinceNow:wait];
      while (_cleanupWake == wake && [until timeIntervalSinceNow] > 0) {
        [wake waitUntilDate:until];
      }
      BOOL run = _cleanupWake == wake;
      [wake unlock];
      if (!run) {
        return;
      }
      @autoreleasepool {
        [self cleanupAtTime:_clock != nil ? _clock() : [[NSDate date] timeIntervalSince1970]];
      }
      wait = [[times objectAtIndex:1] doubleValue];
    }
  }
}

#pragma mark AppImages (S-LOOK-411)

BOOL GWIsAppImageHead(NSData *head)
{
  const unsigned char *b = [head bytes];
  /* An ELF file with the AppImage magic of type 1 or 2 at offset 8. */
  return [head length] >= 11 &&
         memcmp(b,
                "\x7f"
                "ELF",
                4) == 0 &&
         b[8] == 'A' && b[9] == 'I' && (b[10] == 1 || b[10] == 2);
}

static unsigned long long ELFField(const unsigned char *b, NSUInteger at, NSUInteger width,
                                   BOOL little)
{
  unsigned long long v = 0;
  for (NSUInteger i = 0; i < width; i++) {
    NSUInteger index = little ? at + width - 1 - i : at + i;
    v = (v << 8) | b[index];
  }
  return v;
}

unsigned long long GWAppImagePayloadOffset(NSData *head)
{
  const unsigned char *b = [head bytes];
  if ([head length] < 64 || memcmp(b,
                                   "\x7f"
                                   "ELF",
                                   4) != 0) {
    return 0;
  }
  BOOL wide = b[4] == 2;
  BOOL little = b[5] == 1;
  unsigned long long table = ELFField(b, wide ? 0x28 : 0x20, wide ? 8 : 4, little);
  unsigned long long entry = ELFField(b, wide ? 0x3a : 0x2e, 2, little);
  unsigned long long count = ELFField(b, wide ? 0x3c : 0x30, 2, little);
  return table + entry * count;
}

- (GWAppImageVerdict)appImageVerdictForPath:(NSString *)path
{
  NSDictionary *entry = [self currentEntryForSource:path];
  NSString *kind = [entry objectForKey:@"kind"];
  if ([kind isEqual:GWThumbnailKindFailure] && [[entry objectForKey:@"appimage"] boolValue]) {
    return GWAppImageBroken;
  }
  if ([kind isEqual:GWThumbnailKindIcon]) {
    return GWAppImageWithIcon;
  }
  if ([entry objectForKey:@"appimage"] != nil) {
    return [[entry objectForKey:@"appimage"] boolValue] ? GWAppImageWithoutIcon : GWAppImageNot;
  }
  return GWAppImageUnknown;
}

- (void)recordAppImageVerdict:(BOOL)isAppImage broken:(BOOL)broken forPath:(NSString *)path
{
  NSDictionary *stamp = [GWThumbnailStore stampOfPath:path];
  if (!_writable || stamp == nil) {
    return;
  }
  NSMutableDictionary *entry = [stamp mutableCopy];
  [entry setObject:@(isAppImage) forKey:@"appimage"];
  [entry setObject:broken ? GWThumbnailKindFailure : @"verdict" forKey:@"kind"];
  @synchronized(self) {
    [self setEntry:entry forSource:path];
  }
}

#pragma mark Writing

- (void)scheduleFlush
{
  if (_writeDelay <= 0) {
    [self flushLocked];
    return;
  }
  if (_flushScheduled) {
    return;
  }
  _flushScheduled = YES;
  [self performSelectorOnMainThread:@selector(startFlushTimer) withObject:nil waitUntilDone:NO];
}

- (void)startFlushTimer
{
  [NSTimer scheduledTimerWithTimeInterval:_writeDelay
                                   target:self
                                 selector:@selector(flushTimerFired:)
                                 userInfo:nil
                                  repeats:NO];
}

- (void)flushTimerFired:(NSTimer *)timer
{
  [self flush];
}

- (void)flush
{
  NSDictionary *info = nil;
  @synchronized(self) {
    _flushScheduled = NO;
    [self flushLocked];
    if ([_created count] > 0 || [_deleted count] > 0) {
      info = @{ GWThumbnailCreatedKey : [_created copy], GWThumbnailDeletedKey : [_deleted copy] };
      [_created removeAllObjects];
      [_deleted removeAllObjects];
    }
  }
  if (info != nil && [NSThread isMainThread]) {
    [[NSNotificationCenter defaultCenter] postNotificationName:GWThumbnailsDidChangeNotification
                                                        object:self
                                                      userInfo:info];
  }
}

/* Merges the waiting changes into the file as it is now, under a lock, so
 * changes another process wrote meanwhile stay (S-LOOK-407). */
- (void)flushLocked
{
  if ([_pending count] == 0 || !_writable) {
    [_pending removeAllObjects];
    return;
  }
  [[NSFileManager defaultManager] createDirectoryAtPath:_folder
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  NSString *lockPath = [_folder stringByAppendingPathComponent:@".thumbnails.lock"];
  int lock = open([lockPath fileSystemRepresentation], O_RDWR | O_CREAT, 0600);
  if (lock >= 0) {
    flock(lock, LOCK_EX);
  }
  NSDictionary *disk = [NSDictionary dictionaryWithContentsOfFile:[self indexPath]];
  NSMutableDictionary *merged = [disk isKindOfClass:[NSDictionary class]]
                                    ? [disk mutableCopy]
                                    : [NSMutableDictionary dictionary];
  [_pending enumerateKeysAndObjectsUsingBlock:^(id source, id entry, BOOL *stop) {
    if (entry == [NSNull null]) {
      [merged removeObjectForKey:source];
    }
    else {
      [merged setObject:entry forKey:source];
    }
  }];
  [_pending removeAllObjects];
  /* A temporary file claimed exclusively in the same folder, then renamed
   * over the index (S-LOOK-407): a name planted beforehand is never used. */
  NSString *index = [self indexPath];
  NSData *plist = [NSPropertyListSerialization dataWithPropertyList:merged
                                                             format:NSPropertyListXMLFormat_v1_0
                                                            options:0
                                                              error:NULL];
  char temporary[PATH_MAX];
  snprintf(temporary, sizeof(temporary), "%s.XXXXXX", [index fileSystemRepresentation]);
  int out = plist != nil ? mkstemp(temporary) : -1;
  if (out >= 0) {
    /* mkstemp makes it private; the index is for readers like before. */
    fchmod(out, 0644);
    const char *bytes = [plist bytes];
    size_t left = [plist length];
    while (left > 0) {
      ssize_t n = write(out, bytes, left);
      if (n <= 0) {
        break;
      }
      bytes += n;
      left -= (size_t)n;
    }
    BOOL written = left == 0;
    close(out);
    if (!written || rename(temporary, [index fileSystemRepresentation]) != 0) {
      unlink(temporary);
    }
  }
  _entries = merged;
  if (lock >= 0) {
    flock(lock, LOCK_UN);
    close(lock);
  }
}

@end
