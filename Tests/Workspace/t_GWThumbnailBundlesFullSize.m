/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GWThumbnailBundlesFullSize.m - the image and audio thumbnailer bundles
 * shrank every picture to 64 pixels before handing it to the thumbnail
 * store, which keeps pictures at its own, larger size; the icon view then
 * found the stored thumbnail too small, decoded the file again on the main
 * thread, and large icons were blurry. The audio bundle also drew its copy
 * with lockFocus on the Thumbnailer's worker thread. Both now hand over the
 * picture itself and leave the scaling to the store. The bundles are
 * called on a worker thread, as the Thumbnailer calls them. */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Testing.h"

#include <unistd.h>

#include "../../Workspace/Thumbnailer/ImageThumbnailer/ImageThumbnailer.m"
#include "../../Workspace/Thumbnailer/AVThumbnailer/AVThumbnailer.m"
#import "GWThumbnailPNG.h"
#import "GWThumbnailStore.h"
#import "GWThumbnailFormat.h"

#define PICTURE_WIDTH 300
#define PICTURE_HEIGHT 200
#define STORE_SIZE 256

static NSData *
picturePNG(void)
{
  NSMutableData *rgba = [NSMutableData dataWithLength: PICTURE_WIDTH * PICTURE_HEIGHT * 4];
  unsigned char *p = [rgba mutableBytes];
  NSUInteger i;

  for (i = 0; i < PICTURE_WIDTH * PICTURE_HEIGHT; i++)
    {
      p[i * 4] = (unsigned char)(i % 251);
      p[i * 4 + 3] = 255;
    }
  return GWThumbnailPNGEncodeRGBA(rgba, PICTURE_WIDTH, PICTURE_HEIGHT, nil);
}

static void
appendBigEndian32(NSMutableData *data, uint32_t value, BOOL syncsafe)
{
  unsigned char b[4];

  if (syncsafe)
    {
      b[0] = (value >> 21) & 0x7f;
      b[1] = (value >> 14) & 0x7f;
      b[2] = (value >> 7) & 0x7f;
      b[3] = value & 0x7f;
    }
  else
    {
      b[0] = (value >> 24) & 0xff;
      b[1] = (value >> 16) & 0xff;
      b[2] = (value >> 8) & 0xff;
      b[3] = value & 0xff;
    }
  [data appendBytes: b length: 4];
}

/* An ID3v2.3 tag holding the picture as front cover art, followed by a
 * few silent MPEG-1 layer III frames (the decoder wants two in a row). */
static NSData *
mp3WithCover(NSData *png)
{
  NSMutableData *frame = [NSMutableData data];
  NSMutableData *file = [NSMutableData data];
  NSUInteger i;
  static const unsigned char mpegFrameHeader[4] = { 0xff, 0xfb, 0x90, 0x64 };
  const char *mime = "image/png";

  [frame appendBytes: "\0" length: 1];
  [frame appendBytes: mime length: strlen(mime) + 1];
  [frame appendBytes: "\x03" length: 1];
  [frame appendBytes: "\0" length: 1];
  [frame appendData: png];

  [file appendBytes: "ID3\x03\x00\x00" length: 6];
  appendBigEndian32(file, (uint32_t)([frame length] + 10), YES);
  [file appendBytes: "APIC" length: 4];
  appendBigEndian32(file, (uint32_t)[frame length], NO);
  [file appendBytes: "\0\0" length: 2];
  [file appendData: frame];
  for (i = 0; i < 8; i++)
    {
      [file appendBytes: mpegFrameHeader length: 4];
      [file appendData: [NSMutableData dataWithLength: 413]];
    }
  return file;
}

static NSData *results[2];

@interface Worker : NSObject
+ (void)run:(NSArray *)job;
@end

@implementation Worker
+ (void)run:(NSArray *)job
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  id<TMBProtocol> tmb = [job objectAtIndex: 0];
  NSUInteger slot = [[job objectAtIndex: 2] unsignedIntegerValue];

  results[slot] = [[tmb makeThumbnailForPath: [job objectAtIndex: 1]] retain];
  [arp release];
}
@end

static NSData *
thumbnailOnWorkerThread(id<TMBProtocol> tmb, NSString *path, NSUInteger slot)
{
  NSArray *job = [NSArray arrayWithObjects: tmb, path,
                          [NSNumber numberWithUnsignedInteger: slot], nil];
  NSThread *thread = [[[NSThread alloc] initWithTarget: [Worker class]
                                              selector: @selector(run:)
                                                object: job] autorelease];
  NSUInteger i;

  [thread start];
  for (i = 0; i < 1000 && [thread isFinished] == NO; i++)
    {
      usleep(10000);
    }
  return results[slot];
}

static BOOL
storedSize(GWThumbnailStore *store, NSData *data, NSString *path,
           NSUInteger *w, NSUInteger *h)
{
  NSData *png;

  if (data == nil
      || [store storeImageData: data forPath: path kind: GWThumbnailKindThumbnail source: nil]
           == nil)
    {
      return NO;
    }
  png = [store dataForPath: path kind: GWThumbnailKindThumbnail source: nil];
  return png != nil && GWThumbnailPNGDimensions(png, w, h);
}

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"t_GWThumbnailBundlesFullSize_%d", (int)getpid()]];
  NSString *thumbs = [root stringByAppendingPathComponent: @"Thumbnails"];
  NSString *image = [root stringByAppendingPathComponent: @"picture.png"];
  NSString *song = [root stringByAppendingPathComponent: @"song.mp3"];
  NSData *png = picturePNG();
  GWThumbnailStore *store;
  NSUInteger w = 0, h = 0, fitW = 0, fitH = 0;

  GWThumbnailFitSize(PICTURE_WIDTH, PICTURE_HEIGHT, STORE_SIZE, &fitW, &fitH);
  [NSApplication sharedApplication];
  [fm removeFileAtPath: root handler: nil];
  [fm createDirectoryAtPath: root attributes: nil];
  [fm createDirectoryAtPath: thumbs attributes: nil];
  [png writeToFile: image atomically: YES];
  [mp3WithCover(png) writeToFile: song atomically: YES];
  store = [[[GWThumbnailStore alloc] initWithDirectory: thumbs
                                             pixelSize: STORE_SIZE] autorelease];

  PASS(storedSize(store, thumbnailOnWorkerThread([[ImageThumbnailer new] autorelease], image, 0),
                  image, &w, &h)
         && w == fitW && h == fitH,
       "an image's thumbnail is kept at the store's size, not shrunk first (got %lux%lu)",
       (unsigned long)w, (unsigned long)h);

  w = h = 0;
  PASS(storedSize(store, thumbnailOnWorkerThread([[AVThumbnailer new] autorelease], song, 1),
                  song, &w, &h)
         && w == fitW && h == fitH,
       "a song's cover art is kept at the store's size, not shrunk first (got %lux%lu)",
       (unsigned long)w, (unsigned long)h);

  [fm removeFileAtPath: root handler: nil];
  [arp release];
  return 0;
}
