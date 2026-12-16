/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Info model's comment, tags and Finder information where a volume
 * refuses extended attributes (FAT, SMB, OpenBSD): they go to the "._"
 * sidecar, the attributes in its entry 9 included, and what another system
 * left in a sidecar survives (T-041). */

#import "CoreTestSupport.h"
#import "GSAppleDouble.h"
#import "GSFileMetadata.h"
#import "GWExtendedAttributes.h"
#import "GWItemInfo.h"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *folder = MakeTempFolder();
  NSString *file = [folder stringByAppendingPathComponent:@"note.txt"];
  NSString *sidecar = [folder stringByAppendingPathComponent:@"._note.txt"];
  NSString *red = [GSFileMetadata tagNameForLabel:GSFileLabelRed];
  WriteFile(folder, @"note.txt", 10);

  GWXattrSetRefusedForTesting(YES);

  START_SET("comment")
  NSString *reason = nil;
  PASS([GWItemInfo setComment:@"kept aside" ofPath:file error:&reason],
       "a comment is written where attributes are refused")
  PASS_EQUAL([[GWItemInfo infoForPath:file] comment], @"kept aside", "the Info model reads it")
  PASS([[NSFileManager defaultManager] fileExistsAtPath:sidecar], "it is in the sidecar")
  END_SET("comment")

#if !defined(T041_RED)
  START_SET("tags")
  PASS([GWItemInfo setTags:@[ @"Work" ] ofPath:file error:NULL], "tags are written")
  PASS_EQUAL([[GWItemInfo infoForPath:file] tags], @[ @"Work" ], "and read back")
  PASS([GWItemInfo setLabel:GWLabelRed ofPath:file error:NULL], "a label is written")
  PASS([[[GWItemInfo infoForPath:file] tags] containsObject:red] &&
           [[[GWItemInfo infoForPath:file] tags] containsObject:@"Work"],
       "the label's colour tag joins the other tags")
  PASS([GWItemInfo setLabel:GWLabelNone ofPath:file error:NULL] &&
           ![[[GWItemInfo infoForPath:file] tags] containsObject:red],
       "None takes the colour tag away")
  PASS_EQUAL([[GWItemInfo infoForPath:file] comment], @"kept aside", "the comment is still there")
  END_SET("tags")
#endif

  START_SET("a sidecar from another system")
  NSString *other = [folder stringByAppendingPathComponent:@"other.txt"];
  NSString *otherSidecar = [folder stringByAppendingPathComponent:@"._other.txt"];
  NSData *value = [@"theirs" dataUsingEncoding:NSUTF8StringEncoding];
  GSAppleDouble *theirs = [[GSAppleDouble new] autorelease];
  WriteFile(folder, @"other.txt", 1);
  [theirs setFinderInfo:[NSMutableData dataWithLength:32]];
  [theirs setXattr:value forKey:@"org.example.note"];
  [[theirs appleDoubleData] writeToFile:otherSidecar atomically:NO];
  PASS(GWWriteFinderInfo(other, [NSMutableData dataWithLength:32]) == 0 &&
           [GWItemInfo setFinderFlag:0x0010 on:YES ofPath:other error:NULL],
       "Finder information is written over it")
  GSAppleDouble *back = [[[GSAppleDouble alloc]
      initWithData:[NSData dataWithContentsOfFile:otherSidecar]] autorelease];
  PASS_EQUAL([[back extendedAttributes] objectForKey:@"org.example.note"], value,
             "the attribute it held survives")
  PASS(([[back finderInfo] length] == 32 &&
        ((const unsigned char *)[[back finderInfo] bytes])[9] & 0x10) != 0,
       "and the new flag is in it")
  END_SET("a sidecar from another system")

  GWXattrSetRefusedForTesting(NO);
  RemoveFolder(folder);
  [pool release];
  return 0;
}
