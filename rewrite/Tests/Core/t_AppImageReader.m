/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-LOOK-411: the icon of an AppImage is read from its squashfs image in
 * process, without running or mounting it.  Images come from the tests'
 * own writer (Tests/Contract/AppImageFixture.h) and from the real squashfs
 * tools (AppImageRealFixtures.h).  Damaged and hostile images cost a
 * bounded amount of work, never read outside the image, and are told
 * apart from an AppImage that simply has no icon. */

#import "AppImageFixture.h"
#import "AppImageRealFixtures.h"
#import "GWAppImage.h"
#import "GWItem.h"
#import "Testing.h"
#include <sys/stat.h>
#include <unistd.h>

static NSString *root;

static NSString *Write(NSString *name, NSData *data)
{
  NSString *path = [root stringByAppendingPathComponent:name];
  [data writeToFile:path atomically:NO];
  return path;
}

static NSData *Icon(NSData *appImage, GWAppImageIconResult *result)
{
  return GWAppImageIconOfFile(Write(@"Test.AppImage", appImage), result);
}

static NSData *Magenta(void)
{
  return AIFSolidPNG(64, 255, 0, 255, 255);
}

static NSData *Text(NSString *s)
{
  return [s dataUsingEncoding:NSUTF8StringEncoding];
}

/* A PNG whose header claims side by side pixels. */
static NSData *ClaimedPNG(unsigned side)
{
  NSMutableData *png = [[Magenta() mutableCopy] autorelease];
  unsigned char *b = [png mutableBytes];
  b[16] = side >> 24;
  b[17] = (side >> 16) & 0xff;
  b[18] = (side >> 8) & 0xff;
  b[19] = side & 0xff;
  b[20] = b[16];
  b[21] = b[17];
  b[22] = b[18];
  b[23] = b[19];
  return png;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *files = [NSFileManager defaultManager];
  root = [[NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gw-appimage-reader-%d", getpid()]]
      retain];
  [files removeItemAtPath:root error:NULL];
  [files createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:NULL];
  GWAppImageIconResult result;
  NSData *icon;

  NSDictionary *tree = @{
    @".DirIcon" : @"icon.png",
    @"icon.png" : Magenta(),
    @"AppRun" : Text(@"#!/bin/sh\n"),
    @"tool.desktop" : Text(@"[Desktop Entry]\nIcon=icon\n")
  };
  NSMutableDictionary *many = [NSMutableDictionary dictionary];
  for (int i = 0; i < 400; i++) {
    [many setObject:Text(@"x") forKey:[NSString stringWithFormat:@"file-with-a-long-name-%03d", i]];
  }
  [many setObject:@"../icons/a/../b/icon.png" forKey:@".DirIcon"];
  NSDictionary *wide = @{
    @"many" : many,
    @".DirIcon" : @"many/.DirIcon",
    @"icons" : @{ @"a" : @{}, @"b" : @{ @"icon.png" : Magenta() } }
  };
  NSData *good = AIFAppImage(AIFSquashFS(tree, YES));
  NSDate *start;

  START_SET("S-LOOK-411 the icon is read from the image")
  icon = Icon(AIFAppImage(AIFSquashFS(tree, NO)), &result);
  PASS(result == GWAppImageIconRead && [icon isEqual:Magenta()],
       ".DirIcon, a link to a PNG, gives that PNG (plain metadata)");
  icon = Icon(AIFAppImage(AIFSquashFS(tree, YES)), &result);
  PASS(result == GWAppImageIconRead && [icon isEqual:Magenta()],
       ".DirIcon gives the PNG from gzip compressed blocks and metadata");

  icon = Icon(AIFAppImage(AIFSquashFS(wide, NO)), &result);
  PASS(result == GWAppImageIconRead && [icon isEqual:Magenta()],
       "links through folders, '..' and a listing that spans metadata blocks are followed");

  icon = Icon(AIFAppImage(AIFSquashFS(
                  @{@".DirIcon" : @"/share/icon.png",
                    @"share" : @{ @"icon.png" : Magenta() }},
                  YES)),
              &result);
  PASS(result == GWAppImageIconRead && [icon isEqual:Magenta()],
       "an absolute link target is taken inside the image");

  /* A PNG with bytes that do not compress after its end: the reader reads
   * the file, it does not decode it. */
  NSMutableData *large = [NSMutableData dataWithData:Magenta()];
  srandom(7);
  for (int i = 0; i < 20000; i++) {
    unsigned char byte = (unsigned char)random();
    [large appendBytes:&byte length:1];
  }
  icon = Icon(AIFAppImage(AIFSquashFS(@{ @".DirIcon" : large }, NO)), &result);
  PASS(result == GWAppImageIconRead && [icon isEqual:large] && [large length] > 4096 * 2,
       "an icon of several blocks is read whole (%lu bytes)", (unsigned long)[large length]);
  END_SET("S-LOOK-411 the icon is read from the image")

  START_SET("S-LOOK-411 images made by the squashfs tools")
  struct {
    const char *name;
    unsigned compression;
    const unsigned char *bytes;
    size_t length;
  } real[] = {
    { "gzip", 1, AIReal_gzip, sizeof(AIReal_gzip) },
    { "xz", 4, AIReal_xz, sizeof(AIReal_xz) },
    { "zstd", 6, AIReal_zstd, sizeof(AIReal_zstd) },
  };
  for (size_t i = 0; i < sizeof(real) / sizeof(real[0]); i++) {
    NSData *fs = [NSData dataWithBytes:real[i].bytes length:real[i].length];
    icon = Icon(AIFAppImage(fs), &result);
    if (!GWAppImageReadsCompression(real[i].compression)) {
      PASS(icon == nil && result == GWAppImageIconUnsupported,
           "%s: this build has no decoder, the generic icon stays", real[i].name);
      continue;
    }
    PASS(result == GWAppImageIconRead && [icon length] == AIRealIconLength &&
             crc32(0, [icon bytes], (uInt)[icon length]) == AIRealIconCRC,
         "%s: the icon (a block and a fragment) reads as the tool stored it", real[i].name);
  }
  PASS(GWAppImageReadsCompression(1), "gzip is always read");
  icon = Icon(AIFAppImage([NSData dataWithBytes:AIReal_lzo length:sizeof(AIReal_lzo)]), &result);
  PASS(icon == nil && result == GWAppImageIconUnsupported,
       "lzo is not read: the generic icon, and nothing counts as damaged");
  END_SET("S-LOOK-411 images made by the squashfs tools")

  START_SET("S-LOOK-411 the desktop entry's icon when .DirIcon is no PNG")
  NSDictionary *svg = @{
    @".DirIcon" : Text(@"<svg xmlns='http://www.w3.org/2000/svg'/>"),
    @"tool.desktop" : Text(@"[Desktop Action x]\nIcon=wrong\n[Desktop Entry]\nName=T\nIcon=tool\n"),
    @"usr" : @{
      @"share" : @{
        @"icons" : @{ @"hicolor" : @{ @"256x256" : @{ @"apps" : @{ @"tool.png" : Magenta() } } } }
      }
    }
  };
  icon = Icon(AIFAppImage(AIFSquashFS(svg, YES)), &result);
  PASS(result == GWAppImageIconRead && [icon isEqual:Magenta()],
       "an SVG .DirIcon falls back to the theme icon the entry names");
  icon = Icon(AIFAppImage(AIFSquashFS(@{ @".DirIcon" : ClaimedPNG(4096) }, NO)), &result);
  PASS(icon == nil && result == GWAppImageIconMissing, "a PNG larger than %lu pixels is not used",
       (unsigned long)GWAppImageMaxIconSide);
  icon = Icon(AIFAppImage(AIFSquashFS(
                  @{ @"tool.desktop" : Text(@"[Desktop Entry]\nIcon=../../etc/x\n") }, NO)),
              &result);
  PASS(icon == nil && result == GWAppImageIconMissing, "an Icon= path is not followed");
  icon = Icon(AIFAppImage(AIFSquashFS(@{ @"AppRun" : Text(@"x") }, NO)), &result);
  PASS(icon == nil && result == GWAppImageIconMissing, "an AppImage without icon has none");
  END_SET("S-LOOK-411 the desktop entry's icon when .DirIcon is no PNG")

  START_SET("S-LOOK-411 hostile images")
  NSString *outside = [root stringByAppendingPathComponent:@"outside.png"];
  [Magenta() writeToFile:outside atomically:NO];
  icon =
      Icon(AIFAppImage(AIFSquashFS(
               @{ @".DirIcon" : [@"../../../../../../.." stringByAppendingString:outside] }, NO)),
           &result);
  PASS(icon == nil && result == GWAppImageIconMissing,
       "a link that climbs out of the image stays inside it and finds nothing");
  icon = Icon(AIFAppImage(AIFSquashFS(@{ @".DirIcon" : @"a", @"a" : @"b", @"b" : @"a" }, NO)),
              &result);
  PASS(icon == nil && result == GWAppImageIconDamaged, "a loop of links is damaged");
  icon = Icon(AIFAppImage(AIFSquashFS(
                  @{@".DirIcon" : @"d/x",
                    @"d" : @{ @"x" : @"../d/x" }},
                  NO)),
              &result);
  PASS(icon == nil && result == GWAppImageIconDamaged, "a loop through a folder is damaged");
  start = [NSDate date];
  icon = Icon(AIFAppImage(AIFSquashFS(@{@".DirIcon" : @(3000000000ULL)}, NO)), &result);
  PASS(icon == nil && result == GWAppImageIconMissing && [start timeIntervalSinceNow] > -1,
       "an icon that claims gigabytes is not read");

  icon = Icon([good subdataWithRange:NSMakeRange(0, [good length] - 40)], &result);
  PASS(icon == nil && result == GWAppImageIconDamaged, "a cut short image is damaged");
  NSMutableData *bad = [[good mutableCopy] autorelease];
  ((unsigned char *)[bad mutableBytes])[128 + 20] = 3;
  icon = Icon(bad, &result);
  PASS(icon == nil && result == GWAppImageIconUnsupported, "an lzo id is unsupported");
  bad = [[good mutableCopy] autorelease];
  ((unsigned char *)[bad mutableBytes])[128 + 47] = 0x7f;
  icon = Icon(bad, &result);
  PASS(icon == nil && result == GWAppImageIconDamaged, "a size beyond the file is damaged");
  bad = [[good mutableCopy] autorelease];
  memset((unsigned char *)[bad mutableBytes] + 128 + 32, 0xff, 8);
  icon = Icon(bad, &result);
  PASS(icon == nil && result == GWAppImageIconDamaged,
       "a root reference beyond the table is damaged");
  bad = [[good mutableCopy] autorelease];
  ((unsigned char *)[bad mutableBytes])[128 + 12] = 0;
  ((unsigned char *)[bad mutableBytes])[128 + 15] = 0x40;
  icon = Icon(bad, &result);
  PASS(icon == nil && result == GWAppImageIconDamaged, "a block size of a gigabyte is damaged");

  /* Every byte of the image changed at random, many times: never a crash,
   * never more than a bounded time. */
  NSData *fuzzBase = AIFAppImage(AIFSquashFS(wide, YES));
  srandom(411);
  start = [NSDate date];
  BOOL sane = YES;
  for (int round = 0; round < 600; round++) {
    NSMutableData *m = [[fuzzBase mutableCopy] autorelease];
    unsigned char *b = [m mutableBytes];
    int changes = 1 + (int)(random() % 8);
    for (int c = 0; c < changes; c++) {
      NSUInteger at = 128 + (NSUInteger)random() % ([m length] - 128);
      b[at] = (unsigned char)random();
    }
    NSAutoreleasePool *inner = [NSAutoreleasePool new];
    icon = Icon(m, &result);
    sane = sane && result >= GWAppImageIconRead && result <= GWAppImageIconUnsupported &&
           (icon == nil) == (result != GWAppImageIconRead) &&
           (icon == nil || [icon length] <= GWAppImageMaxIconBytes);
    [inner release];
  }
  PASS(sane && [start timeIntervalSinceNow] > -60,
       "600 randomly damaged images give a sane answer each (%.1f s)",
       -[start timeIntervalSinceNow]);
  END_SET("S-LOOK-411 hostile images")

  START_SET("S-LOOK-411 what is no AppImage")
  NSMutableData *plain = [[AIFAppImage(AIFSquashFS(tree, NO)) mutableCopy] autorelease];
  memset((unsigned char *)[plain mutableBytes] + 8, 0, 3);
  icon = Icon(plain, &result);
  PASS(icon == nil && result == GWAppImageIconNotAppImage, "an ELF file without the magic is none");
  NSMutableData *typeOne = [[AIFAppImage(AIFSquashFS(tree, NO)) mutableCopy] autorelease];
  ((unsigned char *)[typeOne mutableBytes])[10] = 1;
  icon = Icon(typeOne, &result);
  PASS(icon == nil && result == GWAppImageIconMissing,
       "a type 1 AppImage is one, its ISO icon is not read");
  NSString *fifo = [root stringByAppendingPathComponent:@"Pipe.AppImage"];
  mkfifo([fifo fileSystemRepresentation], 0600);
  start = [NSDate date];
  icon = GWAppImageIconOfFile(fifo, &result);
  PASS(icon == nil && result == GWAppImageIconNotAppImage && [start timeIntervalSinceNow] > -1,
       "a pipe named like an AppImage is not waited on");
  icon = GWAppImageIconOfFile([root stringByAppendingPathComponent:@"none"], &result);
  PASS(icon == nil && result == GWAppImageIconNotAppImage, "a missing file is none");
  END_SET("S-LOOK-411 what is no AppImage")

  START_SET("S-LOOK-411 the kind")
  NSString *app = Write(@"Tool-x86_64.AppImage", good);
  NSString *lower = Write(@"tool.appimage", good);
  PASS([[[GWItem itemAtPath:app] kindDescription] isEqualToString:@"AppImage Application"],
       "an AppImage is an AppImage Application (%s)",
       [[[GWItem itemAtPath:app] kindDescription] UTF8String]);
  chmod([lower fileSystemRepresentation], 0755);
  PASS([[[GWItem itemAtPath:lower] kindDescription] isEqualToString:@"AppImage Application"],
       "with the executable bit and a lower case name as well");
  END_SET("S-LOOK-411 the kind")

  [files removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
