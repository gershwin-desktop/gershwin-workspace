/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GWThumbnailerQueuedRequests.m - makeThumbnails: and removeThumbnails:
 * returned at once when a worker was already busy with the same folder,
 * so a removal asked for during a scan was lost, and so was a file created
 * in an open folder while its thumbnails were being made: the scan had
 * already listed the folder. A request that arrives while its folder is
 * busy now runs once the busy worker is done.
 *
 * The store is a private one in a scratch tree, made shared before the
 * Thumbnailer exists, as in t_GWThumbnailerConcurrency. */

#import <Foundation/Foundation.h>
#import "Testing.h"

#include <unistd.h>

#include "../../Workspace/Thumbnailer/GWThumbnailer.m"
#import "GWThumbnailPNG.h"

/* Holds the first thumbnail it is asked for until the test opens the gate,
 * so the test can send a second request while the folder is busy. */
@interface GatedThumbnailer : NSObject <TMBProtocol>
{
  NSCondition *_gate;
  BOOL _entered;
  BOOL _open;
}
- (void)waitUntilEntered;
- (void)open;
- (void)close;
@end

@implementation GatedThumbnailer
- (id)init
{
  if ((self = [super init]) != nil)
    {
      _gate = [NSCondition new];
    }
  return self;
}
- (void)dealloc
{
  [_gate release];
  [super dealloc];
}
- (BOOL)canProvideThumbnailForPath:(NSString *)path
{
  return YES;
}
- (NSData *)makeThumbnailForPath:(NSString *)path
{
  [_gate lock];
  _entered = YES;
  [_gate broadcast];
  while (_open == NO)
    {
      [_gate wait];
    }
  [_gate unlock];
  return GWThumbnailPNGEncodeRGBA([NSMutableData dataWithLength: 16], 2, 2, nil);
}
- (void)waitUntilEntered
{
  [_gate lock];
  while (_entered == NO)
    {
      [_gate waitUntilDate: [NSDate dateWithTimeIntervalSinceNow: 10]];
    }
  [_gate unlock];
}
- (void)open
{
  [_gate lock];
  _open = YES;
  [_gate broadcast];
  [_gate unlock];
}
- (void)close
{
  [_gate lock];
  _open = NO;
  _entered = NO;
  [_gate unlock];
}
- (NSString *)fileNameExtension
{
  return @"stub";
}
@end

static BOOL
waitForIdle(Thumbnailer *t)
{
  NSUInteger i;

  for (i = 0; i < 1000; i++)
    {
      if ([[t valueForKey: @"pathsInProcessing"] count] == 0)
        {
          return YES;
        }
      usleep(10000);
    }
  return NO;
}

static BOOL
hasThumbnail(NSString *path)
{
  return [[GWThumbnailStore sharedStore] fileForPath: path
                                                kind: GWThumbnailKindThumbnail
                                              source: nil] != nil;
}

static NSString *
makeFile(NSString *dir, NSString *name)
{
  NSString *path = [dir stringByAppendingPathComponent: name];

  [@"x" writeToFile: path atomically: YES];
  return path;
}

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"t_GWThumbnailerQueuedRequests_%d", (int)getpid()]];
  NSString *thumbs = [root stringByAppendingPathComponent: @"Thumbnails"];
  NSString *dirA = [root stringByAppendingPathComponent: @"a"];
  NSString *dirB = [root stringByAppendingPathComponent: @"b"];
  GatedThumbnailer *gated = [[GatedThumbnailer new] autorelease];
  NSString *a1, *a2, *b1, *b2;
  Thumbnailer *t;

  [fm removeFileAtPath: root handler: nil];
  [fm createDirectoryAtPath: root attributes: nil];
  [fm createDirectoryAtPath: thumbs attributes: nil];
  [fm createDirectoryAtPath: dirA attributes: nil];
  [fm createDirectoryAtPath: dirB attributes: nil];
  a1 = makeFile(dirA, @"a1.txt");
  a2 = makeFile(dirA, @"a2.txt");
  b1 = makeFile(dirB, @"b1.txt");

  [GWThumbnailStore setSharedStore: [[[GWThumbnailStore alloc]
    initWithDirectory: thumbs pixelSize: 64] autorelease]];
  [[NSDistributedNotificationCenter defaultCenter]
    postNotificationName: @"GWThumbnailerQueuedRequestsWarmup" object: nil];
  t = [Thumbnailer sharedThumbnailer];
  [t addThumbnailer: gated];

  /* A removal asked for while the folder's thumbnails are being made. */
  [t makeThumbnails: dirA];
  [gated waitUntilEntered];
  [t removeThumbnails: dirA];
  [gated open];
  PASS(waitForIdle(t), "the make and the queued removal finish");
  PASS(hasThumbnail(a1) == NO && hasThumbnail(a2) == NO,
       "a removal asked for during a scan of the folder is carried out after it");

  /* A file created while the folder's scan is already under way. */
  [gated close];
  [t makeThumbnails: dirB];
  [gated waitUntilEntered];
  b2 = makeFile(dirB, @"b2.txt");
  [t makeThumbnails: dirB];
  [gated open];
  PASS(waitForIdle(t), "the scan and the queued scan finish");
  PASS(hasThumbnail(b1), "the file the first scan saw has a thumbnail");
  PASS(hasThumbnail(b2), "a file created during the scan gets its thumbnail from the queued scan");

  [fm removeFileAtPath: root handler: nil];
  [arp release];
  return 0;
}
