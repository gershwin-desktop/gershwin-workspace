/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* AppImage verdicts in the thumbnail store: a verdict holds while the
 * file's modification time and size are unchanged (Q-B-0010), and what
 * was stored is there again after a restart, a stored icon at once and a
 * failure so a broken image is not opened on every start (Q-B-0016). */

#import "CoreTestSupport.h"
#import "GWThumbnailStore.h"
#import "Testing.h"
#import <Foundation/Foundation.h>
#include <sys/stat.h>
#include <unistd.h>
#include <utime.h>

/* A valid 1x1 PNG. */
static NSData *TinyPNG(void)
{
  static const unsigned char bytes[] = { 0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00,
                                         0x00, 0x0d, 0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01,
                                         0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1f,
                                         0x15, 0xc4, 0x89, 0x00, 0x00, 0x00, 0x0d, 0x49, 0x44, 0x41,
                                         0x54, 0x78, 0x9c, 0x63, 0x60, 0x00, 0x02, 0x00, 0x00, 0x05,
                                         0x00, 0x01, 0xe9, 0xfa, 0xdc, 0xd8, 0x00, 0x00, 0x00, 0x00,
                                         0x49, 0x45, 0x4e, 0x44, 0xae, 0x42, 0x60, 0x82 };
  return [NSData dataWithBytes:bytes length:sizeof(bytes)];
}

static GWThumbnailStore *StoreIn(NSString *folder)
{
  GWThumbnailStore *store = [[[GWThumbnailStore alloc] initWithFolder:folder
                                                             writable:YES] autorelease];
  store.writeDelay = 0;
  return store;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Q-B-0010 a verdict is held by modification time and size")
  {
    NSString *root = MakeTempFolder();
    NSString *app = [root stringByAppendingPathComponent:@"Tool.AppImage"];
    GWThumbnailStore *store = StoreIn([root stringByAppendingPathComponent:@"T"]);
    struct stat st;
    struct utimbuf times;

    [[NSData dataWithBytes:"0123456789" length:10] writeToFile:app atomically:NO];
    stat([app fileSystemRepresentation], &st);
    [store recordAppImageVerdict:YES broken:NO forPath:app];
    PASS([store appImageVerdictForPath:app] == GWAppImageWithoutIcon,
         "a recorded verdict is given back while the file is unchanged");

    /* A longer file with the old time: only the size differs. */
    [[NSData dataWithBytes:"0123456789abc" length:13] writeToFile:app atomically:NO];
    times.actime = st.st_atime;
    times.modtime = st.st_mtime;
    utime([app fileSystemRepresentation], &times);
    PASS([store appImageVerdictForPath:app] == GWAppImageUnknown,
         "a change of size alone makes the file be looked at again");

    [store recordAppImageVerdict:YES broken:NO forPath:app];
    stat([app fileSystemRepresentation], &st);
    times.actime = st.st_atime;
    times.modtime = st.st_mtime + 10;
    utime([app fileSystemRepresentation], &times);
    PASS([store appImageVerdictForPath:app] == GWAppImageUnknown,
         "a change of modification time alone does so too");
    RemoveFolder(root);
  }
  END_SET("Q-B-0010 a verdict is held by modification time and size")

  START_SET("Q-B-0016 stored verdicts are there after a restart")
  {
    NSString *root = MakeTempFolder();
    NSString *folder = [root stringByAppendingPathComponent:@"T"];
    NSString *good = [root stringByAppendingPathComponent:@"Good.AppImage"];
    NSString *bad = [root stringByAppendingPathComponent:@"Bad.AppImage"];
    NSString *none = [root stringByAppendingPathComponent:@"Never.AppImage"];
    GWThumbnailStore *first = StoreIn(folder);
    GWThumbnailStore *second;

    for (NSString *path in @[ good, bad, none ]) {
      [[NSData dataWithBytes:"0123456789" length:10] writeToFile:path atomically:NO];
    }
    PASS([first storePNG:TinyPNG() forSource:good kind:GWThumbnailKindIcon], "an icon is stored");
    [first recordAppImageVerdict:YES broken:YES forPath:bad];
    [first flush];

    second = StoreIn(folder);
    PASS([second appImageVerdictForPath:good] == GWAppImageWithIcon,
         "a new store knows an AppImage with an icon");
    PASS([[NSFileManager defaultManager] fileExistsAtPath:[second imagePathForSource:good]],
         "and has its picture to draw at once");
    PASS([second appImageVerdictForPath:bad] == GWAppImageBroken,
         "a failed AppImage is still recorded as failed");
    PASS([second imagePathForSource:bad] == nil, "and has no picture");
    PASS([second appImageVerdictForPath:none] == GWAppImageUnknown &&
             [second imagePathForSource:none] == nil,
         "a path with no entry is unknown and has no picture");
    RemoveFolder(root);
  }
  END_SET("Q-B-0016 stored verdicts are there after a restart")

  [pool release];
  return 0;
}
