/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* MiscSupport.h - fixture and parsing helpers shared by the tests in this
 * directory.  Header-only (static functions) so each test stays one
 * translation unit.  It names no class of either application. */

#import <Foundation/Foundation.h>
#import <unistd.h>
#import <sys/stat.h>
#import <DSStore/DSStore.h>
#import "WTPClient.h"

/* The remote answers arrive as distributed-object proxies; copy them into
 * local property lists so they can be compared and printed. */
static inline id MSPlain(id o)
{
  if (o == nil)
    {
      return nil;
    }
  if ([o respondsToSelector: @selector(characterAtIndex:)])
    {
      return [NSString stringWithString: o];
    }
  if ([o respondsToSelector: @selector(allKeys)])
    {
      NSMutableDictionary *d = [NSMutableDictionary dictionary];
      NSEnumerator *e = [[o allKeys] objectEnumerator];
      id k;

      while ((k = [e nextObject]) != nil)
        {
          [d setObject: MSPlain([o objectForKey: k]) forKey: MSPlain(k)];
        }
      return d;
    }
  if ([o respondsToSelector: @selector(objectEnumerator)])
    {
      NSMutableArray *a = [NSMutableArray array];
      NSEnumerator *e = [o objectEnumerator];
      id x;

      while ((x = [e nextObject]) != nil)
        {
          [a addObject: MSPlain(x)];
        }
      return a;
    }
  if ([o respondsToSelector: @selector(doubleValue)])
    {
      return [NSNumber numberWithDouble: [o doubleValue]];
    }
  return o;
}

static inline NSString *MSFreshRoot(NSString *tag)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [[NSTemporaryDirectory()
      stringByAppendingPathComponent: [NSString stringWithFormat: @"wtp-%@-%d", tag, (int)getpid()]]
      stringByResolvingSymlinksInPath];

  [fm removeItemAtPath: root error: NULL];
  [fm createDirectoryAtPath: root withIntermediateDirectories: YES attributes: nil error: NULL];
  return root;
}

static inline void MSWriteFile(NSString *dir, NSString *name, NSString *content)
{
  [[NSFileManager defaultManager]
      createFileAtPath: [dir stringByAppendingPathComponent: name]
              contents: [content dataUsingEncoding: NSUTF8StringEncoding]
            attributes: nil];
}

static inline NSString *MSStorePath(NSString *dir)
{
  return [dir stringByAppendingPathComponent: @".DS_Store"];
}

/* The store of a folder as a fresh read, or nil when none can be loaded. */
static inline DSStore *MSLoadStore(NSString *dir)
{
  DSStore *s = [DSStore storeWithPath: MSStorePath(dir)];

  return [s load] ? s : nil;
}

/* The raw value of record code for filename ("." is the folder itself). */
static inline id MSRecord(NSString *dir, NSString *filename, NSString *code)
{
  return [[MSLoadStore(dir) entryForFilename: filename code: code] value];
}

/* Every record code stored for filename, sorted. */
static inline NSArray *MSCodes(NSString *dir, NSString *filename)
{
  return [[MSLoadStore(dir) allCodesForFilename: filename]
      sortedArrayUsingSelector: @selector(compare:)];
}

static inline NSDictionary *MSPlistRecord(NSString *dir, NSString *code)
{
  id v = MSRecord(dir, @".", code);

  if (![v isKindOfClass: [NSData class]])
    {
      return nil;
    }
  return [NSPropertyListSerialization propertyListFromData: v
                                          mutabilityOption: NSPropertyListImmutable
                                                    format: NULL
                                          errorDescription: NULL];
}

static inline NSNumber *MSInode(NSString *path)
{
  struct stat st;

  if (stat([path fileSystemRepresentation], &st) != 0)
    {
      return nil;
    }
  return [NSNumber numberWithUnsignedLongLong: (unsigned long long)st.st_ino];
}

/* Rect string of a window dictionary as an NSRect. */
static inline NSRect MSFrameOf(NSDictionary *d, NSString *key)
{
  return NSRectFromString([d objectForKey: key]);
}

/* The window without title bar and border; the old application does not
 * report it, so its frame stands in (and fails Finder's rule, which the
 * test states with WTP_PASS_FIXED). */
static inline NSRect MSContentOf(NSDictionary *d)
{
  NSString *content = [d objectForKey: WTPWindowContentRect];

  return NSRectFromString(content != nil ? content : [d objectForKey: WTPWindowFrame]);
}

/* A valid w x h 8-bit RGB PNG with a gradient, deflated with stored blocks
 * so no compressor is needed. */
static inline uint32_t MSCrc32(const unsigned char *p, size_t n, uint32_t crc)
{
  static uint32_t table[256];
  static BOOL ready = NO;
  size_t i;

  if (!ready)
    {
      uint32_t c;
      int k;
      uint32_t n2;

      for (n2 = 0; n2 < 256; n2++)
        {
          c = n2;
          for (k = 0; k < 8; k++)
            {
              c = (c & 1) ? (0xEDB88320u ^ (c >> 1)) : (c >> 1);
            }
          table[n2] = c;
        }
      ready = YES;
    }
  crc = ~crc;
  for (i = 0; i < n; i++)
    {
      crc = table[(crc ^ p[i]) & 0xff] ^ (crc >> 8);
    }
  return ~crc;
}

static inline void MSAppendBE32(NSMutableData *d, uint32_t v)
{
  unsigned char b[4] = { (unsigned char)(v >> 24), (unsigned char)(v >> 16),
                         (unsigned char)(v >> 8), (unsigned char)v };

  [d appendBytes: b length: 4];
}

static inline void MSAppendChunk(NSMutableData *png, const char *type, NSData *payload)
{
  NSMutableData *body = [NSMutableData dataWithBytes: type length: 4];

  [body appendData: payload];
  MSAppendBE32(png, (uint32_t)[payload length]);
  [png appendData: body];
  MSAppendBE32(png, MSCrc32([body bytes], [body length], 0));
}

static inline NSData *MSMakePNG(int w, int h)
{
  NSMutableData *png = [NSMutableData dataWithBytes: "\x89PNG\r\n\x1a\n" length: 8];
  NSMutableData *ihdr = [NSMutableData data];
  NSMutableData *raw = [NSMutableData data];
  NSMutableData *z = [NSMutableData dataWithBytes: "\x78\x01" length: 2];
  const unsigned char *rb;
  size_t rl, off = 0;
  uint32_t a = 1, b = 0;
  size_t i;
  int x, y;

  MSAppendBE32(ihdr, (uint32_t)w);
  MSAppendBE32(ihdr, (uint32_t)h);
  [ihdr appendBytes: "\x08\x02\x00\x00\x00" length: 5];
  MSAppendChunk(png, "IHDR", ihdr);
  for (y = 0; y < h; y++)
    {
      unsigned char filter = 0;

      [raw appendBytes: &filter length: 1];
      for (x = 0; x < w; x++)
        {
          unsigned char px[3] = { (unsigned char)(x * 255 / w), (unsigned char)(y * 255 / h), 128 };

          [raw appendBytes: px length: 3];
        }
    }
  rb = [raw bytes];
  rl = [raw length];
  while (off < rl)
    {
      size_t n = MIN((size_t)65535, rl - off);
      unsigned char hdr[5] = { (unsigned char)(off + n >= rl ? 1 : 0), (unsigned char)(n & 0xff),
                               (unsigned char)(n >> 8), (unsigned char)(~n & 0xff),
                               (unsigned char)((~n >> 8) & 0xff) };

      [z appendBytes: hdr length: 5];
      [z appendBytes: rb + off length: n];
      off += n;
    }
  for (i = 0; i < rl; i++)
    {
      a = (a + rb[i]) % 65521;
      b = (b + a) % 65521;
    }
  MSAppendBE32(z, (b << 16) | a);
  MSAppendChunk(png, "IDAT", z);
  MSAppendChunk(png, "IEND", [NSData data]);
  return png;
}

/* Polls cond (an expression) every 50 ms until it holds or secs elapse. */
#define MS_POLL(cond, secs)                                                                       \
  do {                                                                                            \
    NSDate *_msDeadline = [NSDate dateWithTimeIntervalSinceNow: (secs)];                          \
    while (!(cond) && [_msDeadline timeIntervalSinceNow] > 0) {                                   \
      [NSThread sleepForTimeInterval: 0.05];                                                      \
    }                                                                                             \
  } while (0)

/* Process id of the application under test: a process called Workspace
 * owned by the user this test runs as.  0 when none is found. */
/* The process of the application under test, named by run-contract.sh
 * (the old and the new application differ). */
static inline int MSAppPid(void)
{
  NSArray *procs = [[NSFileManager defaultManager] contentsOfDirectoryAtPath: @"/proc" error: NULL];
  NSString *name = [[[NSProcessInfo processInfo] environment] objectForKey: @"WTP_APP_NAME"];
  NSUInteger i;

  if ([name length] == 0)
    {
      name = @"Workspace";
    }

  for (i = 0; i < [procs count]; i++)
    {
      NSString *pid = [procs objectAtIndex: i];
      NSString *comm;
      struct stat st;

      if ([pid intValue] <= 0)
        {
          continue;
        }
      comm = [NSString stringWithContentsOfFile: [NSString stringWithFormat: @"/proc/%@/comm", pid]
                                       encoding: NSUTF8StringEncoding
                                          error: NULL];
      comm = [comm stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
      if (comm != nil && [comm isEqualToString: name]
          && stat([[@"/proc/" stringByAppendingString: pid] fileSystemRepresentation], &st) == 0
          && st.st_uid == getuid())
        {
          return [pid intValue];
        }
    }
  return 0;
}

/* utime + stime of a process in clock ticks (usually 10 ms), -1 on error. */
static inline long MSCpuTicks(int pid)
{
  NSString *s = [NSString stringWithContentsOfFile: [NSString stringWithFormat: @"/proc/%d/stat", pid]
                                          encoding: NSUTF8StringEncoding
                                             error: NULL];
  NSRange r = [s rangeOfString: @")" options: NSBackwardsSearch];
  NSArray *f;

  if (s == nil || r.location == NSNotFound)
    {
      return -1;
    }
  f = [[s substringFromIndex: r.location + 2] componentsSeparatedByString: @" "];
  if ([f count] < 13)
    {
      return -1;
    }
  /* After the command name, field 0 is the state; utime and stime are 11 and 12. */
  return strtol([[f objectAtIndex: 11] UTF8String], NULL, 10)
         + strtol([[f objectAtIndex: 12] UTF8String], NULL, 10);
}

/* The first viewer window the application opened for path via the answer of
 * -openFolder:newBrowser:, or nil. */
static inline NSDictionary *MSOpen(WTPClient *c, NSString *path, BOOL newBrowser, NSNumber **number)
{
  NSDictionary *a = [c.app openFolder: path newBrowser: newBrowser];
  NSNumber *n = [a objectForKey: WTPKeyWindow];

  [c waitUntilIdle: 30.0];
  if (number != NULL)
    {
      *number = n != nil ? [NSNumber numberWithInt: [n intValue]] : nil;
    }
  return n != nil ? MSPlain([c windowNumbered: [NSNumber numberWithInt: [n intValue]]]) : nil;
}

/* Everything the viewers of the application showed as selected. */
static inline NSArray *MSSelectedNames(WTPClient *c, NSNumber *win)
{
  NSArray *items = MSPlain([c.app itemsInWindow: win]);
  NSMutableArray *names = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      NSDictionary *it = [items objectAtIndex: i];

      if ([[it objectForKey: WTPItemSelected] boolValue])
        {
          [names addObject: [it objectForKey: WTPItemName]];
        }
    }
  return names;
}

/* Name of the first item inside the visible rect. */
static inline NSString *MSFirstVisible(WTPClient *c, NSNumber *win)
{
  NSArray *items = MSPlain([c.app itemsInWindow: win]);
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      NSDictionary *it = [items objectAtIndex: i];

      if ([[it objectForKey: WTPItemVisible] boolValue])
        {
          return [it objectForKey: WTPItemName];
        }
    }
  return nil;
}
