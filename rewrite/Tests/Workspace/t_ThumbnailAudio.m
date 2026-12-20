/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-LOOK-303: the thumbnail of an audio file is its embedded cover art; a
 * file without cover art keeps its type icon. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWThumbnails.h"
#import "Testing.h"
#include <sys/stat.h>
#include <unistd.h>

static NSData *SmallPNG(void)
{
  NSBitmapImageRep *rep =
      [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                              pixelsWide:8
                                              pixelsHigh:8
                                           bitsPerSample:8
                                         samplesPerPixel:4
                                                hasAlpha:YES
                                                isPlanar:NO
                                          colorSpaceName:NSCalibratedRGBColorSpace
                                             bytesPerRow:32
                                            bitsPerPixel:32];
  memset([rep bitmapData], 0x80, 8 * 32);
  NSData *png = [rep representationUsingType:NSPNGFileType properties:@{}];
  [rep release];
  return png;
}

/* Runs the loop until the thumbnail is there or seconds pass. */
static NSImage *Thumbnail(GWItem *item, NSTimeInterval seconds)
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:seconds];
  NSImage *image = GWThumbnailForItem(item, 64);
  while (image == nil && [limit timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
    image = GWThumbnailForItem(item, 64);
  }
  return image;
}

int main(void)
{
  char home[64];
  snprintf(home, sizeof(home), "/tmp/gw-thumbaudio-home-%d", getpid());
  mkdir(home, 0700);
  setenv("HOME", home, 1);
  setenv("GNUSTEP_USER_DEFAULTS_DIR", home, 1);
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  if (!StartApplicationServer()) {
    printf("SKIP: no private X server\n");
    return 0;
  }

  START_SET("S-LOOK-303 audio cover art is a thumbnail")
  NSString *folder = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gw-thumbaudio-%d", getpid()]];
  [[NSFileManager defaultManager] createDirectoryAtPath:folder
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  /* An ID3v2.3 tag holding one front cover. */
  NSMutableData *front = [NSMutableData dataWithBytes:"\0image/png\0\x03\0" length:13];
  [front appendData:SmallPNG()];
  NSMutableData *tag = [NSMutableData dataWithBytes:"APIC\0\0\0" length:7];
  unsigned char length = (unsigned char)[front length];
  [tag appendBytes:&length length:1];
  [tag appendBytes:"\0\0" length:2];
  [tag appendData:front];
  NSMutableData *file = [NSMutableData dataWithBytes:"ID3\x03\0\0" length:6];
  unsigned char size[4] = { 0, 0, (unsigned char)([tag length] >> 7),
                            (unsigned char)([tag length] & 0x7f) };
  [file appendBytes:size length:4];
  [file appendData:tag];
  [file appendBytes:"\xff\xfb audio" length:8];
  NSString *song = [folder stringByAppendingPathComponent:@"song.mp3"];
  NSString *bare = [folder stringByAppendingPathComponent:@"bare.mp3"];
  [file writeToFile:song atomically:NO];
  [[NSData dataWithBytes:"\xff\xfb audio" length:8] writeToFile:bare atomically:NO];

  NSImage *cover = Thumbnail([GWItem itemAtPath:song], 10);
  PASS(cover != nil && [cover size].width == 64, "the cover art of a song is its thumbnail");
  PASS(Thumbnail([GWItem itemAtPath:bare], 1) == nil, "a song without cover art keeps its icon");
  [[NSFileManager defaultManager] removeItemAtPath:folder error:NULL];
  END_SET("S-LOOK-303 audio cover art is a thumbnail")

  [[NSFileManager defaultManager] removeItemAtPath:[NSString stringWithUTF8String:home] error:NULL];
  [pool release];
  return 0;
}
