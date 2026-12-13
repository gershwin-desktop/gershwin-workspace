/* t_MetadataCacheScope.m - a change in one folder drops the cached Finder
 * metadata of that folder's items only.  Any change used to drop it for
 * every item of every window, which read each again, one round trip per
 * attribute on a network volume.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import <AppKit/AppKit.h>

#import "GSFileMetadata.h"
#import "Testing.h"

/* Gives the item a label without going through the cache, as another
 * program would: the sidecar is written for a stand-in and moved in. */
static void labelBehindTheCache(NSString *path, NSInteger label)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [path stringByDeletingLastPathComponent];
  NSString *standIn = [dir stringByAppendingPathComponent:@"stand-in"];
  GSFileMetadata *md = AUTORELEASE([GSFileMetadata new]);
  NSString *sidecar = [GSFileMetadata sidecarPathForFilePath:path];

  [@"" writeToFile:standIn atomically:NO];
  [md setLabelNumber:label];
  [md writeSidecarToFileAtPath:standIn error:NULL];
  [fm removeItemAtPath:sidecar error:NULL];
  [fm moveItemAtPath:[GSFileMetadata sidecarPathForFilePath:standIn] toPath:sidecar error:NULL];
  [fm removeItemAtPath:standIn error:NULL];
}

static NSInteger cachedLabel(NSString *path)
{
  return [[GSFileMetadata metadataForFileAtPath:path] labelNumber];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *base = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_MetadataCacheScope_%d",
                                                                (int)getpid()]];
  NSString *changed = [base stringByAppendingPathComponent:@"changed"];
  NSString *other = [base stringByAppendingPathComponent:@"other"];
  NSString *a = [changed stringByAppendingPathComponent:@"a"];
  NSString *b = [changed stringByAppendingPathComponent:@"b"];
  NSString *c = [other stringByAppendingPathComponent:@"c"];
  NSString *path;

  [fm createDirectoryAtPath:changed withIntermediateDirectories:YES attributes:nil error:NULL];
  [fm createDirectoryAtPath:other withIntermediateDirectories:YES attributes:nil error:NULL];
  for (path in [NSArray arrayWithObjects:a, b, c, nil]) {
    [@"" writeToFile:path atomically:NO];
    labelBehindTheCache(path, GSFileLabelRed);
    cachedLabel(path);
  }
  for (path in [NSArray arrayWithObjects:a, b, c, nil]) {
    labelBehindTheCache(path, GSFileLabelBlue);
  }

  [GSFileMetadata invalidateCachedMetadataInDirectory:changed names:[NSArray arrayWithObject:@"a"]];
  PASS(cachedLabel(a) == GSFileLabelBlue, "a changed item is read again");
  PASS(cachedLabel(b) == GSFileLabelRed, "the rest of its folder stays cached");
  [GSFileMetadata invalidateCachedMetadataInDirectory:changed
                                                names:[NSArray arrayWithObject:@"._b"]];
  PASS(cachedLabel(b) == GSFileLabelBlue, "a changed sidecar reads its item again");
  PASS(cachedLabel(c) == GSFileLabelRed, "another folder's items stay cached");
  [GSFileMetadata invalidateCachedMetadataInDirectory:other names:nil];
  PASS(cachedLabel(c) == GSFileLabelBlue, "a folder read again reads all its items again");

  {
    GSFileMetadata *md = AUTORELEASE([GSFileMetadata new]);

    [md setLabelNumber:GSFileLabelGreen];
    [md writeToFileAtPath:a error:NULL];
    PASS(cachedLabel(a) == GSFileLabelGreen, "what Workspace writes it reads back at once");
    [md setLabelNumber:GSFileLabelPurple];
    [md writeSidecarToFileAtPath:b error:NULL];
    PASS(cachedLabel(b) == GSFileLabelPurple, "also when it writes the sidecar only");
  }

  [fm removeItemAtPath:base error:NULL];
  [arp release];
  return 0;
}
