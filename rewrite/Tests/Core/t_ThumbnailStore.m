/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The thumbnail store (Search.md 2.5): text chunks ahead of the image
 * data, stamps, failures, read-only processes and the merged index. */

#import "CoreTestSupport.h"
#import "GWThumbnailStore.h"
#import "Testing.h"
#import <Foundation/Foundation.h>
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

static NSUInteger OffsetOf(NSData *data, const char *type)
{
  const unsigned char *b = [data bytes];
  for (NSUInteger i = 0; i + 4 <= [data length]; i++) {
    if (memcmp(b + i, type, 4) == 0) {
      return i;
    }
  }
  return NSNotFound;
}

int main(void)
{
  @autoreleasepool {
    START_SET("PNG text")
    NSData *tagged = GWPNGWithText(TinyPNG(), @{ @"GW::Path" : @"/tmp/a.png", @"Software" : @"x" });
    PASS(tagged != nil, "text chunks go into a PNG")
    PASS(OffsetOf(tagged, "tEXt") < OffsetOf(tagged, "IDAT"),
         "S-LOOK-402 the text precedes the image data")
    PASS([[GWPNGText(tagged) objectForKey:@"GW::Path"] isEqual:@"/tmp/a.png"],
         "the text reads back from the head")
    NSData *again = GWPNGWithText(tagged, @{ @"GW::Path" : @"/b" });
    PASS([GWPNGText(again) count] == 1, "tagging again replaces the old text")
    PASS(GWPNGWithText([NSData dataWithBytes:"GIF89a" length:6], @{}) == nil,
         "a file that is no PNG is refused")
    NSUInteger w = 0, h = 0;
    PASS(GWImageHeadSize(TinyPNG(), &w, &h) && w == 1 && h == 1, "the PNG head gives its size")
    END_SET("PNG text")

    START_SET("store")
    NSString *root = MakeTempFolder();
    NSString *folder = [root stringByAppendingPathComponent:@"Thumbnails"];
    NSString *source = [root stringByAppendingPathComponent:@"photo.png"];
    [TinyPNG() writeToFile:source atomically:NO];
    GWThumbnailStore *reader = [[GWThumbnailStore alloc] initWithFolder:folder writable:NO];
    PASS(![reader storePNG:TinyPNG() forSource:source kind:GWThumbnailKindThumbnail],
         "S-LOOK-407 a read-only store stores nothing")
    GWThumbnailStore *store = [[GWThumbnailStore alloc] initWithFolder:folder writable:YES];
    store.writeDelay = 0;
    PASS([store storePNG:TinyPNG() forSource:source kind:GWThumbnailKindThumbnail],
         "a writable store keeps a thumbnail")
    NSString *image = [store imagePathForSource:source];
    PASS(image != nil && [[GWPNGText([NSData dataWithContentsOfFile:image])
                              objectForKey:@"GW::Path"] isEqual:source],
         "S-LOOK-402 the stored PNG names its source")
    PASS([[NSFileManager defaultManager]
             fileExistsAtPath:[folder stringByAppendingPathComponent:@"thumbnails.plist"]],
         "S-LOOK-401 the index is written")
    GWThumbnailStore *other = [[GWThumbnailStore alloc] initWithFolder:folder writable:NO];
    PASS([other imagePathForSource:source] != nil, "another process reads the entry")
    sleep(1);
    [[NSData dataWithBytes:"changed" length:7] writeToFile:source atomically:NO];
    PASS([store imagePathForSource:source] == nil, "S-LOOK-403 a changed source has no thumbnail")
    [store recordFailureForSource:source];
    PASS([store hasFailureForSource:source], "S-LOOK-405 a failure is recorded for its stamp")
    sleep(1);
    [TinyPNG() writeToFile:source atomically:NO];
    PASS(![store hasFailureForSource:source], "S-LOOK-405 changing the file clears it")
    NSString *second = [root stringByAppendingPathComponent:@"second.png"];
    [TinyPNG() writeToFile:second atomically:NO];
    GWThumbnailStore *rival = [[GWThumbnailStore alloc] initWithFolder:folder writable:YES];
    rival.writeDelay = 0;
    [rival storePNG:TinyPNG() forSource:second kind:GWThumbnailKindThumbnail];
    [store storePNG:TinyPNG() forSource:source kind:GWThumbnailKindThumbnail];
    NSDictionary *disk = [NSDictionary
        dictionaryWithContentsOfFile:[folder stringByAppendingPathComponent:@"thumbnails.plist"]];
    PASS([disk objectForKey:second] != nil && [disk objectForKey:source] != nil,
         "S-LOOK-407 two writers merge their entries")
    [store removeEntriesUnderPaths:@[ root ]];
    PASS([store imagePathForSource:source] == nil && [store imagePathForSource:second] == nil,
         "S-LOOK-408 entries below a moved folder go at once")
    PASS([GWThumbnailStore stampOfPath:[root stringByAppendingPathComponent:@"none"]] == nil,
         "S-LOOK-403 a missing source has no stamp")
    RemoveFolder(root);
    END_SET("store")

    START_SET("S-LOOK-410 earlier layouts")
    NSString *root = MakeTempFolder();
    NSString *folder = [root stringByAppendingPathComponent:@"Thumbnails"];
    NSString *cache = [root stringByAppendingPathComponent:@"cache"];
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath:[cache stringByAppendingPathComponent:@"normal"]
        withIntermediateDirectories:YES
                         attributes:nil
                              error:NULL];
    [fm createDirectoryAtPath:[cache stringByAppendingPathComponent:@"fail/gershwin"]
        withIntermediateDirectories:YES
                         attributes:nil
                              error:NULL];
    NSString *ours = [root stringByAppendingPathComponent:@"ours.png"];
    NSString *theirs = [root stringByAppendingPathComponent:@"theirs.png"];
    NSString *broken = [root stringByAppendingPathComponent:@"broken.png"];
    [TinyPNG() writeToFile:ours atomically:NO];
    [TinyPNG() writeToFile:theirs atomically:NO];
    [@"x" writeToFile:broken atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    NSDictionary *stamp = [GWThumbnailStore stampOfPath:ours];
    NSString *oursFile = [cache stringByAppendingPathComponent:@"normal/a.png"];
    NSString *theirsFile = [cache stringByAppendingPathComponent:@"normal/b.png"];
    NSString *failFile = [cache stringByAppendingPathComponent:@"fail/gershwin/c.png"];
    [GWPNGWithText(TinyPNG(), @{
      @"Thumb::URI" : [[NSURL fileURLWithPath:ours] absoluteString],
      @"Thumb::MTime" : [[stamp objectForKey:@"mtime"] description],
      @"Software" : @"Gershwin Workspace"
    }) writeToFile:oursFile
        atomically:NO];
    [GWPNGWithText(TinyPNG(), @{
      @"Thumb::URI" : [[NSURL fileURLWithPath:theirs] absoluteString],
      @"Software" : @"Another Viewer"
    }) writeToFile:theirsFile
        atomically:NO];
    [GWPNGWithText(TinyPNG(), @{ @"GW::Path" : broken, @"Software" : @"Gershwin Workspace" })
        writeToFile:failFile
         atomically:NO];
    GWThumbnailStore *store = [[[GWThumbnailStore alloc] initWithFolder:folder
                                                               writable:YES] autorelease];
    store.writeDelay = 0;
    NSUInteger moved = [store migrateFreedesktopFolder:cache];
    PASS(moved == 2 && [store imagePathForSource:ours] != nil,
         "a picture of this application moves into the store")
    PASS([store hasFailureForSource:broken], "a recorded failure moves as a failure")
    PASS(![fm fileExistsAtPath:oursFile] && ![fm fileExistsAtPath:failFile],
         "what moved is gone from the old layout")
    PASS([fm fileExistsAtPath:theirsFile] && [store imagePathForSource:theirs] == nil,
         "pictures of other programs are left alone")

    /* An index that kept a bare file name. */
    NSString *bare = [root stringByAppendingPathComponent:@"bare"];
    NSString *bareSource = [root stringByAppendingPathComponent:@"old.png"];
    [TinyPNG() writeToFile:bareSource atomically:NO];
    [fm createDirectoryAtPath:bare withIntermediateDirectories:YES attributes:nil error:NULL];
    [TinyPNG() writeToFile:[bare stringByAppendingPathComponent:@"x.png"] atomically:NO];
    [@{ bareSource : @"x.png" }
        writeToFile:[bare stringByAppendingPathComponent:@"thumbnails.plist"]
         atomically:NO];
    GWThumbnailStore *old = [[[GWThumbnailStore alloc] initWithFolder:bare
                                                             writable:YES] autorelease];
    old.writeDelay = 0;
    PASS([[old imagePathForSource:bareSource] hasSuffix:@"x.png"],
         "a bare file name in an old index is adopted")
    PASS([[[old entries] objectForKey:bareSource] objectForKey:@"mtime"] != nil,
         "and stamped from then on")
    RemoveFolder(root);
    END_SET("S-LOOK-410 earlier layouts")

    START_SET("S-LOOK-411 AppImages")
    unsigned char elf[64] = { 0x7f, 'E', 'L', 'F', 2, 1, 1, 0, 'A', 'I', 2 };
    elf[0x28] = 0x00;
    elf[0x29] = 0x10; /* section headers at 0x1000 */
    elf[0x3a] = 64;   /* 64 bytes each */
    elf[0x3c] = 3;    /* three of them */
    NSData *head = [NSData dataWithBytes:elf length:sizeof(elf)];
    PASS(GWIsAppImageHead(head), "the AppImage magic is recognised")
    PASS(GWAppImagePayloadOffset(head) == 0x1000 + 3 * 64,
         "the file system starts after the section headers")
    elf[8] = 0;
    PASS(!GWIsAppImageHead([NSData dataWithBytes:elf length:sizeof(elf)]),
         "a plain program is no AppImage")
    NSString *root2 = MakeTempFolder();
    NSString *app = [root2 stringByAppendingPathComponent:@"Tool.AppImage"];
    [head writeToFile:app atomically:NO];
    GWThumbnailStore *apps =
        [[[GWThumbnailStore alloc] initWithFolder:[root2 stringByAppendingPathComponent:@"T"]
                                         writable:YES] autorelease];
    apps.writeDelay = 0;
    PASS([apps appImageVerdictForPath:app] == GWAppImageUnknown, "a new path is not known")
    [apps recordAppImageVerdict:YES broken:YES forPath:app];
    PASS([apps appImageVerdictForPath:app] == GWAppImageBroken,
         "a broken AppImage is recorded so it is not opened again")
    sleep(1);
    [[NSData dataWithBytes:elf length:sizeof(elf)] writeToFile:app atomically:NO];
    [[NSFileManager defaultManager] setAttributes:@{ NSFileModificationDate : [NSDate date] }
                                     ofItemAtPath:app
                                            error:NULL];
    PASS([apps appImageVerdictForPath:app] == GWAppImageUnknown,
         "a changed file is looked at again")
    RemoveFolder(root2);
    END_SET("S-LOOK-411 AppImages")
  }
  return 0;
}
