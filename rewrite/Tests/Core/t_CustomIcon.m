/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Custom icons as Finder keeps them (S-INSP-207, S-INSP-209): the icon
 * family format, the resource and flag on a file, the "Icon\r" file of a
 * folder, removal, and the refusal for an alias file. */

#import "CoreTestSupport.h"
#import "GWAlias.h"
#import "GWCustomIcon.h"
#import "GWItemInfo.h"
#import "Testing.h"

#include <string.h>
#include <sys/stat.h>

/* A stand-in PNG: the signature and some bytes; the format code only
 * looks at the signature. */
static NSData *FakePNG(NSUInteger length)
{
  NSMutableData *data = [NSMutableData dataWithLength:length];
  memcpy([data mutableBytes], "\x89PNG\r\n\x1a\n", 8);
  ((unsigned char *)[data mutableBytes])[length - 1] = (unsigned char)length;
  return data;
}

static unsigned FlagsAt(NSString *path)
{
  NSData *info = GWReadFinderInfo(path);
  const unsigned char *b = [info bytes];
  return [info length] >= 32 ? (((unsigned)b[8] << 8) | b[9]) : 0;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *folder = MakeTempFolder();

  START_SET("icon family")
  NSData *small = FakePNG(40);
  NSData *big = FakePNG(90);
  NSData *family = GWIconFamilyWithPNGs(@{@128 : small, @256 : big, @48 : small});
  const unsigned char *b = [family bytes];
  PASS(family != nil && memcmp(b, "icns", 4) == 0, "an icon family starts with its type")
  PASS(((uint32_t)b[4] << 24 | (uint32_t)b[5] << 16 | (uint32_t)b[6] << 8 | b[7]) ==
           [family length],
       "and gives its whole length")
  PASS(memcmp(b + 8, "ic07", 4) == 0 && memcmp(b + 8 + 8 + 40, "ic08", 4) == 0,
       "128 and 256 go into their PNG elements, smallest first; 48 has none")
  PASS_EQUAL(GWLargestPNGInIconFamily(family), big, "the largest PNG is read back")
  PASS(GWLargestPNGInIconFamily([@"junk" dataUsingEncoding:NSUTF8StringEncoding]) == nil,
       "anything else holds none")
  END_SET("icon family")

  NSData *family = GWIconFamilyWithPNGs(@{@128 : FakePNG(64)});

  START_SET("a file")
  NSString *file = [folder stringByAppendingPathComponent:@"doc.txt"];
  WriteFile(folder, @"doc.txt", 5);
  NSString *reason = nil;
  PASS([GWCustomIcon setIconFamily:family atPath:file error:&reason], "a file takes an icon")
  PASS((FlagsAt(file) & GWFinderFlagHasCustomIcon) != 0, "its flag is set")
  PASS([[GWItem itemAtPath:file] hasCustomIcon], "the item knows it")
  PASS_EQUAL([GWCustomIcon iconFamilyAtPath:file], family, "the family is read back")
  NSData *fork = [GWAlias resourceForkAtPath:file];
  PASS_EQUAL([GWAlias resourceOfType:"icns" resourceID:-16455 inResourceFork:fork], family,
             "as the icns resource with id -16455")
  PASS([GWCustomIcon setIconFamily:nil atPath:file error:&reason], "Delete restores its own icon")
  PASS((FlagsAt(file) & GWFinderFlagHasCustomIcon) == 0 &&
           [GWCustomIcon iconFamilyAtPath:file] == nil,
       "flag and resource are gone")
  END_SET("a file")

  START_SET("a folder")
  NSString *sub = [folder stringByAppendingPathComponent:@"Box"];
  [[NSFileManager defaultManager] createDirectoryAtPath:sub
                            withIntermediateDirectories:NO
                                             attributes:nil
                                                  error:NULL];
  NSString *iconFile = [sub stringByAppendingPathComponent:@"Icon\r"];
  PASS([GWCustomIcon setIconFamily:family atPath:sub error:NULL], "a folder takes an icon")
  struct stat st;
  PASS(lstat([iconFile fileSystemRepresentation], &st) == 0 && S_ISREG(st.st_mode),
       "kept in the file Icon\\r inside it")
  PASS((FlagsAt(iconFile) & 0x4000) != 0, "which is invisible")
  PASS((FlagsAt(sub) & GWFinderFlagHasCustomIcon) != 0, "the folder has the flag")
  PASS_EQUAL([GWCustomIcon iconFamilyAtPath:sub], family, "the family is read back")
  PASS([GWCustomIcon setIconFamily:nil atPath:sub error:NULL] &&
           lstat([iconFile fileSystemRepresentation], &st) != 0 &&
           (FlagsAt(sub) & GWFinderFlagHasCustomIcon) == 0,
       "removing takes file and flag away")
  END_SET("a folder")

  START_SET("an alias")
  NSString *target = [folder stringByAppendingPathComponent:@"doc2.txt"];
  WriteFile(folder, @"doc2.txt", 5);
  NSString *alias = [folder stringByAppendingPathComponent:@"doc2 alias.txt"];
  [GWAlias makeAliasOfPath:target atPath:alias error:NULL];
  NSString *reason = nil;
  PASS(![GWCustomIcon setIconFamily:family atPath:alias error:&reason] && reason != nil,
       "an alias file keeps its record and refuses")
  PASS([GWAlias aliasOfFileAtPath:alias] != nil, "and still resolves")
  END_SET("an alias")

  RemoveFolder(folder);
  [pool release];
  return 0;
}
