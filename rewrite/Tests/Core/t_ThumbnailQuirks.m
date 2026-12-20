/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Quirk cards about when the thumbnail store opens, writes and refuses:
 * Q-A-0281, Q-A-0292, Q-A-0293, Q-A-0304. */

#import "CoreTestSupport.h"
#import "GWThumbnailStore.h"
#import "Testing.h"
#import <Foundation/Foundation.h>
#include <sys/stat.h>
#include <unistd.h>

/* A valid 1x1 PNG: signature, IHDR, one IDAT, IEND. */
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

int main(void)
{
  @autoreleasepool {
    NSFileManager *fm = [NSFileManager defaultManager];

    START_SET("Q-A-0281 thumbnail store opened lazily")
    NSString *root = MakeTempFolder();
    NSString *folder = [root stringByAppendingPathComponent:@"Thumbnails"];
    NSString *source = [root stringByAppendingPathComponent:@"photo.png"];
    [TinyPNG() writeToFile:source atomically:NO];
    /* A reader made before anything exists on disk. */
    GWThumbnailStore *reader = [[GWThumbnailStore alloc] initWithFolder:folder writable:NO];
    PASS(![fm fileExistsAtPath:folder], "making a store touches nothing on disk")
    GWThumbnailStore *writer = [[GWThumbnailStore alloc] initWithFolder:folder writable:YES];
    writer.writeDelay = 0;
    PASS([writer storePNG:TinyPNG() forSource:source kind:GWThumbnailKindThumbnail],
         "another store writes an entry")
    PASS([reader imagePathForSource:source] != nil,
         "the first store only looks at the disk when first asked, so it sees the entry")
    RemoveFolder(root);
    END_SET("Q-A-0281 thumbnail store opened lazily")

    START_SET("Q-A-0292 thumbnail index changes batched for a second and flushed on demand")
    NSString *root = MakeTempFolder();
    NSString *folder = [root stringByAppendingPathComponent:@"Thumbnails"];
    NSString *index = [folder stringByAppendingPathComponent:@"thumbnails.plist"];
    NSString *source = [root stringByAppendingPathComponent:@"photo.png"];
    [TinyPNG() writeToFile:source atomically:NO];
    GWThumbnailStore *store = [[GWThumbnailStore alloc] initWithFolder:folder writable:YES];
    PASS(store.writeDelay == 1.0, "the index waits a second before it is written")
    PASS([store storePNG:TinyPNG() forSource:source kind:GWThumbnailKindThumbnail],
         "a thumbnail is stored")
    PASS(![fm fileExistsAtPath:index], "the index is not written at once")
    PASS([store imagePathForSource:source] != nil, "the change is already visible to the store")
    [store flush];
    PASS([fm fileExistsAtPath:index], "a flush, as the application makes on quit, writes it")
    NSDictionary *disk = [NSDictionary dictionaryWithContentsOfFile:index];
    PASS([disk objectForKey:source] != nil, "the written index holds the entry")
    RemoveFolder(root);
    END_SET("Q-A-0292 thumbnail index changes batched for a second and flushed on demand")

    START_SET("Q-A-0293 unreadable files never recorded as failed thumbnails")
    NSString *root = MakeTempFolder();
    NSString *folder = [root stringByAppendingPathComponent:@"Thumbnails"];
    NSString *secret = [root stringByAppendingPathComponent:@"secret.png"];
    [TinyPNG() writeToFile:secret atomically:NO];
    chmod([secret fileSystemRepresentation], 0);
    if (access([secret fileSystemRepresentation], R_OK) == 0) {
      /* Root reads everything, so the file is not unreadable here. */
      chmod([secret fileSystemRepresentation], 0600);
      RemoveFolder(root);
      SKIP("file permissions do not bind this user")
    }
    GWThumbnailStore *store = [[GWThumbnailStore alloc] initWithFolder:folder writable:YES];
    store.writeDelay = 0;
    PASS([GWThumbnailStore stampOfPath:secret] == nil, "an unreadable file has no stamp")
    PASS(![store storePNG:TinyPNG() forSource:secret kind:GWThumbnailKindThumbnail],
         "nothing is stored for it")
    [store recordFailureForSource:secret];
    PASS(![store hasFailureForSource:secret] && [[store entries] count] == 0,
         "and no failure is recorded for it")
    chmod([secret fileSystemRepresentation], 0600);
    RemoveFolder(root);
    END_SET("Q-A-0293 unreadable files never recorded as failed thumbnails")

    START_SET("Q-A-0304 store's own files never stored")
    NSString *root = MakeTempFolder();
    NSString *folder = [root stringByAppendingPathComponent:@"Thumbnails"];
    GWThumbnailStore *store = [[GWThumbnailStore alloc] initWithFolder:folder writable:YES];
    store.writeDelay = 0;
    NSString *source = [root stringByAppendingPathComponent:@"photo.png"];
    [TinyPNG() writeToFile:source atomically:NO];
    PASS([store storePNG:TinyPNG() forSource:source kind:GWThumbnailKindThumbnail],
         "a picture outside the store is stored")
    NSString *own = [store imagePathForSource:source];
    PASS(own != nil && [own hasPrefix:folder], "its thumbnail lives inside the store")
    PASS(![store storePNG:TinyPNG() forSource:own kind:GWThumbnailKindThumbnail],
         "the thumbnail itself is never given a thumbnail")
    PASS([[store entries] objectForKey:own] == nil, "and has no entry")
    RemoveFolder(root);
    END_SET("Q-A-0304 store's own files never stored")
  }
  return 0;
}
