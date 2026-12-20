/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The thumbnail store cleanup (S-LOOK-408): stale entries, orphan files,
 * the 30 day grace of a missing directory and the background thread. */

#import "CoreTestSupport.h"
#import "GWThumbnailStore.h"
#import "Testing.h"
#import <Foundation/Foundation.h>
#include <unistd.h>

static NSData *TinyPNG(void)
{
  static const unsigned char bytes[] = {
    0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d, 0x49, 0x48, 0x44,
    0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1f,
    0x15, 0xc4, 0x89, 0x00, 0x00, 0x00, 0x0d, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9c, 0x63, 0x60,
    0x00, 0x02, 0x00, 0x00, 0x05, 0x00, 0x01, 0xe9, 0xfa, 0xdc, 0xd8, 0x00, 0x00, 0x00, 0x00,
    0x49, 0x45, 0x4e, 0x44, 0xae, 0x42, 0x60, 0x82
  };
  return [NSData dataWithBytes:bytes length:sizeof(bytes)];
}

static NSString *Write(NSString *dir, NSString *name, NSData *data)
{
  NSString *path = [dir stringByAppendingPathComponent:name];
  [[NSFileManager defaultManager] createDirectoryAtPath:dir
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  [data writeToFile:path atomically:NO];
  return path;
}

int main(void)
{
  @autoreleasepool {
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *root = MakeTempFolder();
    NSString *folder = [root stringByAppendingPathComponent:@"Thumbnails"];
    NSString *docs = [root stringByAppendingPathComponent:@"docs"];
    NSString *media = [root stringByAppendingPathComponent:@"media"];
    GWThumbnailStore *store = [[GWThumbnailStore alloc] initWithFolder:folder writable:YES];
    store.writeDelay = 0;
    NSTimeInterval now = [[NSDate date] timeIntervalSince1970];

    START_SET("S-LOOK-408 cleanup")
    NSString *live = Write(docs, @"live.png", TinyPNG());
    NSString *gone = Write(docs, @"gone.png", TinyPNG());
    NSString *changed = Write(docs, @"changed.png", TinyPNG());
    NSString *away = Write(media, @"away.png", TinyPNG());
    for (NSString *source in @[ live, gone, changed, away ]) {
      [store storePNG:TinyPNG() forSource:source kind:GWThumbnailKindThumbnail];
    }
    NSString *goneImage = [store imagePathForSource:gone];
    [fm removeItemAtPath:gone error:NULL];
    [[NSData dataWithBytes:"longer than a pixel" length:19] writeToFile:changed atomically:NO];
    [fm moveItemAtPath:media toPath:[root stringByAppendingPathComponent:@"unmounted"] error:NULL];

    PASS([store cleanupAtTime:now] == 2, "a gone and a changed source are dropped")
    PASS([store imagePathForSource:live] != nil, "a live entry stays")
    PASS([store entries][gone] == nil && [store entries][changed] == nil, "their entries are gone")
    PASS(![fm fileExistsAtPath:goneImage], "and their files")
    PASS([store entries][away] != nil, "a source in a missing directory stays at first")
    PASS([store cleanupAtTime:now + 29 * 86400] == 0 && [store entries][away] != nil,
         "and for 29 days")
    PASS([store cleanupAtTime:now + 31 * 86400] == 1 && [store entries][away] == nil,
         "but not past 30 days")
    NSString *back = [root stringByAppendingPathComponent:@"unmounted"];
    NSString *again = Write(media, @"again.png", TinyPNG());
    [store storePNG:TinyPNG() forSource:again kind:GWThumbnailKindThumbnail];
    [fm removeItemAtPath:media error:NULL];
    [store cleanupAtTime:now];
    [fm createDirectoryAtPath:media withIntermediateDirectories:YES attributes:nil error:NULL];
    [TinyPNG() writeToFile:again atomically:NO];
    [fm removeItemAtPath:back error:NULL];
    [store cleanupAtTime:now + 20 * 86400];
    PASS([store entries][again][@"missingSince"] == nil, "a source that returns clears its mark")

    NSString *lonely = Write(folder, @"lonely.png", TinyPNG());
    NSString *adoptable = Write(docs, @"adopt.png", TinyPNG());
    /* The index update was lost: the PNG remains and no entry names it. */
    NSDictionary *stamp = [GWThumbnailStore stampOfPath:adoptable];
    NSData *tagged = GWPNGWithText(TinyPNG(), @{
      @"GW::Path" : adoptable,
      @"GW::Kind" : GWThumbnailKindThumbnail,
      @"GW::MTime" : stamp[@"mtime"],
      @"GW::Size" : stamp[@"size"]
    });
    Write(folder, @"0000000000000001.png", tagged);
    NSString *marker = Write(folder, @".freedesktop-migrated", [NSData data]);
    [store cleanupAtTime:now];
    PASS([fm fileExistsAtPath:lonely], "a young unnamed file is left (its entry may be coming)")
    [store cleanupAtTime:now + 3600];
    PASS(![fm fileExistsAtPath:lonely], "a file no entry names and no text explains goes")
    PASS([store imagePathForSource:adoptable] != nil,
         "one whose text names a live source is adopted")
    PASS([fm fileExistsAtPath:marker] &&
             [fm fileExistsAtPath:[folder stringByAppendingPathComponent:@"thumbnails.plist"]],
         "the store's own files are not touched")
    GWThumbnailStore *reader = [[GWThumbnailStore alloc] initWithFolder:folder writable:NO];
    PASS([reader cleanupAtTime:now + 99 * 86400] == 0, "a read-only store cleans nothing")
    END_SET("S-LOOK-408 cleanup")

    START_SET("S-LOOK-408 thread")
    NSString *doomed = Write(docs, @"doomed.png", TinyPNG());
    [store storePNG:TinyPNG() forSource:doomed kind:GWThumbnailKindThumbnail];
    [fm removeItemAtPath:doomed error:NULL];
    __block NSTimeInterval clockNow = now;
    store.clock = ^NSTimeInterval {
      return clockNow;
    };
    [store startCleanupAfter:0.2 interval:0.2];
    PASS([store entries][doomed] != nil, "nothing runs before the first delay")
    for (int i = 0; i < 40 && [store entries][doomed] != nil; i++) {
      usleep(100000);
    }
    PASS([store entries][doomed] == nil, "the background job dropped the stale entry")
    NSString *later = Write(docs, @"later.png", TinyPNG());
    [store storePNG:TinyPNG() forSource:later kind:GWThumbnailKindThumbnail];
    [fm removeItemAtPath:later error:NULL];
    for (int i = 0; i < 40 && [store entries][later] != nil; i++) {
      usleep(100000);
    }
    PASS([store entries][later] == nil, "and runs again after the interval")
    [store stopCleanup];
    END_SET("S-LOOK-408 thread")

    RemoveFolder(root);
  }
  return 0;
}
