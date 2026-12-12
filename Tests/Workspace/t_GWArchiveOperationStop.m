/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GWArchiveOperationStop.m - Stop in the progress window must stop the
 * archiving at the next block, not once the whole archive is written. The
 * operation is driven in-process without its thread or window: the stop is
 * what the row's Stop button sends, and the archive call is the one the
 * worker thread makes. */

/* GWArchiveOperation.h imports AppKit itself, but the test needs it first
 * for the GSMetadata headers. */
#import <AppKit/AppKit.h>

#import "Testing.h"
#include "../../Workspace/GWArchiveOperation.m"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *tmpDir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_GWArchiveOperationStop_%d",
                                                                (int)getpid()]];
  NSString *srcDir = [tmpDir stringByAppendingPathComponent:@"src"];
  NSString *zipPath = [tmpDir stringByAppendingPathComponent:@"out.zip"];
  GWArchiveOperation *op;
  NSError *error = nil;
  BOOL ok;

  [fm removeItemAtPath:tmpDir error:NULL];
  [fm createDirectoryAtPath:srcDir withIntermediateDirectories:YES attributes:nil error:NULL];
  [[NSMutableData dataWithLength:1024 * 1024]
      writeToFile:[srcDir stringByAppendingPathComponent:@"a.bin"]
       atomically:NO];

  op = [[GWArchiveOperation alloc] initCompressing:YES
                                             paths:[NSArray arrayWithObject:srcDir]
                                            output:zipPath];

  PASS([op archiveDidProcessBytes:0 ofTotal:10], "the archiving goes on until Stop is clicked");

  [op progressRowDidRequestStop:nil];
  PASS(![op archiveDidProcessBytes:5 ofTotal:10], "after Stop the next block ends it");

  ok = [GWMetaArchive compressPaths:[NSArray arrayWithObject:srcDir]
                        toArchiveAt:zipPath
                           progress:op
                              error:&error];
  PASS(!ok, "a stopped compress fails");
  PASS([[error domain] isEqual:NSCocoaErrorDomain] && [error code] == NSUserCancelledError,
       "as cancelled by the user, so no alert is shown");

  PASS_EQUAL([GWArchiveOperation titleForCompressing:YES
                                               paths:[NSArray arrayWithObject:srcDir]],
             @"Compressing “src”", "the row names the item it compresses");

  /* The archive is named after the one item compressed, or Archive for
   * several, and takes the next number when the name is taken. */
  {
    NSString *one = [tmpDir stringByAppendingPathComponent:@"Report.txt"];
    NSString *two = [tmpDir stringByAppendingPathComponent:@"Notes.txt"];
    NSArray *both = [NSArray arrayWithObjects:one, two, nil];

    PASS_EQUAL([GWArchiveOperation archivePathForPaths:[NSArray arrayWithObject:one]],
               [tmpDir stringByAppendingPathComponent:@"Report.zip"],
               "one item gives the archive its name");
    PASS_EQUAL([GWArchiveOperation archivePathForPaths:both],
               [tmpDir stringByAppendingPathComponent:@"Archive.zip"],
               "several items make an Archive");
    [@"x" writeToFile:[tmpDir stringByAppendingPathComponent:@"Archive.zip"] atomically:NO];
    PASS_EQUAL([GWArchiveOperation archivePathForPaths:both],
               [tmpDir stringByAppendingPathComponent:@"Archive 2.zip"],
               "a taken name is followed by number 2");
  }

  RELEASE(op);
  [fm removeItemAtPath:tmpDir error:NULL];
  [arp release];
  return 0;
}
