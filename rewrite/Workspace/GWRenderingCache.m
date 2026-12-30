/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWRenderingCache.h"
#import <GWCore/GWCore.h>

#include <stdint.h>
#include <string.h>

/* The start of a kept rendering.  The numbers are written as the machine
 * has them: the file is read by the machine that wrote it, and a file
 * that does not fit is made again. */
typedef struct {
  char magic[8];
  uint64_t stamp; /* of the key and the sources */
  uint32_t pixelsWide, pixelsHigh, bitsPerSample, samplesPerPixel, hasAlpha, bytesPerRow,
      bitsPerPixel, format;
  double width, height;
  char colorSpace[64];
} Header;

static const char Magic[8] = "GWREND1";
/* More renderings than a few monitors and pictures need are old ones. */
static const NSUInteger KeptFiles = 12;

static NSString *Folder;
static NSLock *Lock;
static NSCondition *Writing;
static NSUInteger Writes;

static void Prepare(void)
{
  @synchronized([NSBitmapImageRep class]) {
    if (Lock == nil) {
      Lock = [[NSLock alloc] init];
      Writing = [[NSCondition alloc] init];
    }
  }
}

void GWSetRenderingFolder(NSString *folder)
{
  Prepare();
  [Lock lock];
  Folder = [folder copy];
  [Lock unlock];
}

static NSString *RenderingFolder(void)
{
  Prepare();
  [Lock lock];
  NSString *folder = Folder;
  [Lock unlock];
  if (folder != nil) {
    return folder;
  }
  NSString *caches =
      [NSSearchPathForDirectoriesInDomains(NSCachesDirectory, NSUserDomainMask, YES) firstObject];
  return [[caches stringByAppendingPathComponent:@"WorkspaceNext"]
      stringByAppendingPathComponent:@"Renderings"];
}

static uint64_t Mix(uint64_t hash, const void *bytes, size_t length)
{
  const unsigned char *b = bytes;
  for (size_t i = 0; i < length; i++) {
    hash = (hash ^ b[i]) * 1099511628211ULL;
  }
  return hash;
}

static uint64_t HashOfString(uint64_t hash, NSString *string)
{
  const char *text = [string UTF8String] ?: "";
  /* The end counts too, so two strings never run into each other. */
  return Mix(hash, text, strlen(text) + 1);
}

/* The key and every source as it is now; 0 when a source cannot be seen. */
static uint64_t Stamp(NSString *key, NSArray *sources)
{
  uint64_t hash = HashOfString(14695981039346656037ULL, key);
  for (NSString *path in sources) {
    NSDictionary *attributes = [[NSFileManager defaultManager] attributesOfItemAtPath:path
                                                                                error:NULL];
    if (attributes == nil) {
      return 0;
    }
    double numbers[2] = { (double)[attributes fileSize],
                          [[attributes fileModificationDate] timeIntervalSinceReferenceDate] };
    hash = Mix(HashOfString(hash, path), numbers, sizeof numbers);
  }
  return hash != 0 ? hash : 1;
}

static NSString *FileOfKey(NSString *key)
{
  NSString *name =
      [NSString stringWithFormat:@"%016llx.rendering",
                                 (unsigned long long)HashOfString(14695981039346656037ULL, key)];
  return [RenderingFolder() stringByAppendingPathComponent:name];
}

NSBitmapImageRep *GWKeptRendering(NSString *key, NSArray *sources)
{
  NSString *file = FileOfKey(key);
  /* Asked first: reading a file that is not there is reported in the log. */
  NSData *data = [[NSFileManager defaultManager] fileExistsAtPath:file]
                     ? [NSData dataWithContentsOfFile:file]
                     : nil;
  Header header;
  if ([data length] < sizeof header) {
    return nil;
  }
  memcpy(&header, [data bytes], sizeof header);
  uint64_t stamp = Stamp(key, sources);
  size_t bytes = (size_t)header.bytesPerRow * header.pixelsHigh;
  header.colorSpace[sizeof header.colorSpace - 1] = '\0';
  if (memcmp(header.magic, Magic, sizeof Magic) != 0 || stamp == 0 || header.stamp != stamp ||
      header.pixelsWide == 0 || header.pixelsHigh == 0 ||
      header.bytesPerRow < (uint64_t)header.pixelsWide * header.bitsPerPixel / 8 ||
      [data length] != sizeof header + bytes) {
    return nil;
  }
  NSBitmapImageRep *rep = [[NSBitmapImageRep alloc]
      initWithBitmapDataPlanes:NULL
                    pixelsWide:header.pixelsWide
                    pixelsHigh:header.pixelsHigh
                 bitsPerSample:header.bitsPerSample
               samplesPerPixel:header.samplesPerPixel
                      hasAlpha:header.hasAlpha != 0
                      isPlanar:NO
                colorSpaceName:[NSString stringWithUTF8String:header.colorSpace]
                  bitmapFormat:(NSBitmapFormat)header.format
                   bytesPerRow:header.bytesPerRow
                  bitsPerPixel:header.bitsPerPixel];
  if (rep == nil || (size_t)[rep bytesPerRow] * (size_t)[rep pixelsHigh] != bytes) {
    return nil;
  }
  memcpy([rep bitmapData], (const char *)[data bytes] + sizeof header, bytes);
  [rep setSize:NSMakeSize(header.width, header.height)];
  return rep;
}

/* The oldest files beyond the few that are kept go. */
static void Prune(NSString *folder)
{
  NSFileManager *files = [NSFileManager defaultManager];
  NSMutableArray *kept = [NSMutableArray array];
  for (NSString *name in [files contentsOfDirectoryAtPath:folder error:NULL]) {
    NSString *path = [folder stringByAppendingPathComponent:name];
    NSDate *written = [[files attributesOfItemAtPath:path error:NULL] fileModificationDate];
    if ([[name pathExtension] isEqualToString:@"rendering"] && written != nil) {
      [kept addObject:@[ written, path ]];
    }
  }
  [kept sortUsingComparator:^NSComparisonResult(NSArray *a, NSArray *b) {
    return [[b objectAtIndex:0] compare:[a objectAtIndex:0]];
  }];
  for (NSUInteger i = KeptFiles; i < [kept count]; i++) {
    [files removeItemAtPath:[[kept objectAtIndex:i] objectAtIndex:1] error:NULL];
  }
}

void GWKeepRendering(NSBitmapImageRep *pixels, NSString *key, NSArray *sources)
{
  if (pixels == nil || [pixels isPlanar] || [pixels bitmapData] == NULL) {
    return;
  }
  Header header;
  memset(&header, 0, sizeof header);
  memcpy(header.magic, Magic, sizeof Magic);
  header.stamp = Stamp(key, sources);
  header.pixelsWide = (uint32_t)[pixels pixelsWide];
  header.pixelsHigh = (uint32_t)[pixels pixelsHigh];
  header.bitsPerSample = (uint32_t)[pixels bitsPerSample];
  header.samplesPerPixel = (uint32_t)[pixels samplesPerPixel];
  header.hasAlpha = [pixels hasAlpha] ? 1 : 0;
  header.bytesPerRow = (uint32_t)[pixels bytesPerRow];
  header.bitsPerPixel = (uint32_t)[pixels bitsPerPixel];
  header.format = (uint32_t)[pixels bitmapFormat];
  header.width = [pixels size].width;
  header.height = [pixels size].height;
  const char *space = [[pixels colorSpaceName] UTF8String] ?: "";
  if (header.stamp == 0 || strlen(space) >= sizeof header.colorSpace) {
    return;
  }
  memcpy(header.colorSpace, space, strlen(space) + 1);
  NSMutableData *data = [NSMutableData dataWithBytes:&header length:sizeof header];
  [data appendBytes:[pixels bitmapData] length:(NSUInteger)header.bytesPerRow * header.pixelsHigh];
  NSString *file = FileOfKey(key);
  Prepare();
  [Writing lock];
  Writes++;
  [Writing unlock];
  GWDetach(
      ^{
        NSString *folder = [file stringByDeletingLastPathComponent];
        [[NSFileManager defaultManager] createDirectoryAtPath:folder
                                  withIntermediateDirectories:YES
                                                   attributes:nil
                                                        error:NULL];
        /* Whole or not at all: a start never reads half a rendering. */
        [data writeToFile:file atomically:YES];
        Prune(folder);
        [Writing lock];
        Writes--;
        [Writing broadcast];
        [Writing unlock];
      },
      nil);
}

void GWWaitForKeptRenderings(void)
{
  Prepare();
  [Writing lock];
  while (Writes > 0) {
    [Writing wait];
  }
  [Writing unlock];
}
