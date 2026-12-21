/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Q-A-0295 (S-LOOK-407): the index is written through a temporary file
 * claimed exclusively, then renamed over. */

#import "CoreTestSupport.h"
#import "GWThumbnailStore.h"
#import "Testing.h"
#import <Foundation/Foundation.h>
#include <unistd.h>

/* A valid 1x1 PNG: signature, IHDR, one IDAT, IEND. */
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

int main(void)
{
  @autoreleasepool {
    NSFileManager *fm = [NSFileManager defaultManager];

    START_SET("Q-A-0295 the index temp file is claimed exclusively")
    NSString *root = MakeTempFolder();
    NSString *folder = [root stringByAppendingPathComponent:@"Thumbnails"];
    NSString *index = [folder stringByAppendingPathComponent:@"thumbnails.plist"];
    NSString *victim = [root stringByAppendingPathComponent:@"victim.txt"];
    [@"precious" writeToFile:victim atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    [fm createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
    /* Another user plants the name the old code would have used. */
    NSString *guess = [index stringByAppendingFormat:@".%d.tmp", (int)getpid()];
    symlink([victim fileSystemRepresentation], [guess fileSystemRepresentation]);
    NSString *source = [root stringByAppendingPathComponent:@"photo.png"];
    [@"x" writeToFile:source atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    GWThumbnailStore *store = [[GWThumbnailStore alloc] initWithFolder:folder writable:YES];
    store.writeDelay = 0;
    [store storePNG:TinyPNG() forSource:source kind:GWThumbnailKindThumbnail];
    [store flush];
    NSString *after = [NSString stringWithContentsOfFile:victim
                                                encoding:NSUTF8StringEncoding
                                                   error:NULL];
    PASS([after isEqualToString:@"precious"], "a planted name is not written through")
    PASS([fm fileExistsAtPath:index], "the index is written")
    NSMutableArray *leftovers = [NSMutableArray array];
    for (NSString *name in [fm contentsOfDirectoryAtPath:folder error:NULL]) {
      if ([name hasSuffix:@".tmp"] && ![name isEqualToString:[guess lastPathComponent]]) {
        [leftovers addObject:name];
      }
    }
    PASS([leftovers count] == 0, "no temporary file is left behind")
    RemoveFolder(root);
    END_SET("Q-A-0295 the index temp file is claimed exclusively")
  }
  return 0;
}
