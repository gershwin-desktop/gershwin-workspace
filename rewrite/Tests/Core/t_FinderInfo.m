/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The one Finder information reader and writer of Core (S-CORE-026,
 * S-ALIAS-002): labels written on every system, and the "._" sidecar read
 * where attributes are refused, for labels and the alias flag alike. */

#import "CoreTestSupport.h"
#import "GWAlias.h"
#import "GWItemInfo.h"
#import "Testing.h"

static NSData *FinderInfoWithFlags(unsigned flags)
{
  NSMutableData *info = [NSMutableData dataWithLength:32];
  unsigned char *bytes = [info mutableBytes];
  bytes[8] = (unsigned char)(flags >> 8);
  bytes[9] = (unsigned char)flags;
  return info;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *folder = MakeTempFolder();
  NSString *file = [folder stringByAppendingPathComponent:@"note.txt"];
  WriteFile(folder, @"note.txt", 10);

  START_SET("labels")
  NSString *reason = nil;
  BOOL written = [GWItemInfo setLabel:GWLabelBlue ofPath:file error:&reason];
  PASS(written, "a label is written (as an attribute, or in the sidecar where refused)")
  PASS([[GWItem itemAtPath:file] label] == GWLabelBlue, "the item reads it back")
  PASS([[GWItemInfo infoForPath:file] label] == GWLabelBlue, "so does the Info model")
  [GWItemInfo setFinderFlag:0x0010 on:YES ofPath:file error:NULL];
  PASS([GWItemInfo setLabel:GWLabelNone ofPath:file error:NULL] &&
           [[GWItem itemAtPath:file] label] == GWLabelNone,
       "None clears the label")
  NSData *info = GWReadFinderInfo(file);
  PASS([info length] == 32 && (((const unsigned char *)[info bytes])[9] & 0x10) != 0,
       "the other flags are kept")
  END_SET("labels")

  START_SET("sidecar")
  NSString *plain = [folder stringByAppendingPathComponent:@"plain"];
  WriteFile(folder, @"plain", 0);
  NSData *fork = [@"fork" dataUsingEncoding:NSUTF8StringEncoding];
  /* Label Red (6) and the alias flag, as another system leaves them. */
  NSData *side = [GWAlias appleDoubleWithFinderInfo:FinderInfoWithFlags(0x8000 | (6 << 1))
                                       resourceFork:fork];
  [side writeToFile:[folder stringByAppendingPathComponent:@"._plain"] atomically:NO];
  PASS([GWReadFinderInfo(plain) length] == 32, "the sidecar's Finder information is read")
  GWItem *item = [GWItem itemAtPath:plain];
  PASS(item.isAlias, "an alias flag in a sidecar makes an alias")
  PASS(item.label == GWLabelRed, "and its label shows")
  PASS(GWReadFinderInfo([folder stringByAppendingPathComponent:@"missing"]) == nil,
       "nothing for an item without any")
  END_SET("sidecar")

  START_SET("sidecar of something else")
  WriteFile(folder, @"other", 0);
  [@"something else entirely" writeToFile:[folder stringByAppendingPathComponent:@"._other"]
                               atomically:NO
                                 encoding:NSUTF8StringEncoding
                                    error:NULL];
  PASS(GWReadFinderInfo([folder stringByAppendingPathComponent:@"other"]) == nil,
       "a foreign dot-underscore file is no Finder information")
  END_SET("sidecar of something else")

  RemoveFolder(folder);
  [pool release];
  return 0;
}
