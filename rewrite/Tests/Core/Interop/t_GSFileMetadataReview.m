/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GSFileMetadataReview - regressions found when the metadata code was
 * reviewed for reuse in GWCore (T-041). */

#import "GSFileMetadata.h"
#import "GWExtendedAttributes.h"
#import "Testing.h"
#import <Foundation/Foundation.h>
#include <unistd.h>

static NSData *finderInfoWithFlags(uint16_t flags)
{
  uint8_t fi[32] = { 0 };

  fi[8] = (uint8_t)(flags >> 8);
  fi[9] = (uint8_t)flags;
  return [NSData dataWithBytes:fi length:32];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_mdreview.%d", getpid()]];

  [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];

  START_SET("FinderInfo handed in is not shared")
  {
    NSMutableData *buf = [NSMutableData dataWithLength:32];
    GSFileMetadata *md = [[GSFileMetadata new] autorelease];
    GSFileMetadata *copy;

    [md setFinderInfo:buf];
    [md setTypeCode:0x54455854]; /* TEXT */
    PASS([buf isEqual:[NSMutableData dataWithLength:32]], "the caller's buffer is left alone");
    copy = [[md copy] autorelease];
    [copy setCreatorCode:0x74747874]; /* ttxt */
    PASS([md creatorCode] == 0, "a copy changes only itself");
    PASS([copy typeCode] == 0x54455854, "the copy has the original's fields");
  }
  END_SET("FinderInfo handed in is not shared")

  START_SET("a new label replaces the colour tag of the label read")
  {
    GSFileMetadata *md = [[GSFileMetadata new] autorelease];
    NSString *red = [GSFileMetadata tagNameForLabel:GSFileLabelRed];
    NSString *blue = [GSFileMetadata tagNameForLabel:GSFileLabelBlue];

    /* Red is colour 6 in the flag bits. */
    [md setFinderInfo:finderInfoWithFlags(6 << 1)];
    [md setUserTags:[NSArray arrayWithObjects:red, @"Work", nil]];
    [md setLabelNumber:GSFileLabelBlue];
    PASS([[md userTags] containsObject:blue] && ![[md userTags] containsObject:red] &&
             [[md userTags] containsObject:@"Work"],
         "Red gives way to Blue, other tags stay");
  }
  END_SET("a new label replaces the colour tag of the label read")

  START_SET("a comment is kept in the sidecar where attributes are refused")
  {
    NSString *file = [dir stringByAppendingPathComponent:@"c.txt"];
    GSFileMetadata *md = [[GSFileMetadata new] autorelease];
    GSFileMetadata *back;

    [fm createFileAtPath:file contents:[NSData data] attributes:nil];
    GWXattrSetRefusedForTesting(YES);
    [md setFinderComment:@"kept"];
    PASS([md writeToFileAtPath:file error:NULL], "write reports success");
    GWXattrSetRefusedForTesting(NO);
    back = [GSFileMetadata metadataForFileAtPath:file];
    PASS_EQUAL([back finderComment], @"kept", "the comment reads back");
    PASS([fm fileExistsAtPath:[dir stringByAppendingPathComponent:@"._c.txt"]],
         "it went to the sidecar");

    GWXattrSetRefusedForTesting(YES);
    md = [GSFileMetadata metadataForFileAtPath:file];
    [md setUserTags:[NSArray arrayWithObject:@"Work"]];
    PASS([md writeToFileAtPath:file error:NULL], "tags write reports success");
    GWXattrSetRefusedForTesting(NO);
    back = [GSFileMetadata metadataForFileAtPath:file];
    PASS_EQUAL([back userTags], [NSArray arrayWithObject:@"Work"], "the tags read back");
    PASS_EQUAL([back finderComment], @"kept", "the comment is still there");
  }
  END_SET("a comment is kept in the sidecar where attributes are refused")

  [fm removeItemAtPath:dir error:NULL];
  [arp release];
  return 0;
}
