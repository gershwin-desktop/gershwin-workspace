/* t_GWMetaArchiveProgress.m - an archive call reports how far it has got
 * and stops when its observer says so.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
#import "GWMetaArchive.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

@interface Observer : NSObject <GWMetaArchiveProgress> {
@public
  unsigned long long lastDone;
  unsigned long long lastTotal;
  NSUInteger reports;
  BOOL wentBack;
  unsigned long long stopAfter;
}
@end

@implementation Observer
- (BOOL)archiveDidProcessBytes:(unsigned long long)done ofTotal:(unsigned long long)total
{
  if (done < lastDone) {
    wentBack = YES;
  }
  lastDone = done;
  lastTotal = total;
  reports++;
  return stopAfter == 0 || done < stopAfter;
}
@end

static const NSUInteger FileSize = 200000;

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_progress_%d",
                                                                [[NSProcessInfo processInfo]
                                                                    processIdentifier]]];
  NSString *folder = [root stringByAppendingPathComponent:@"Folder"];
  NSString *zip = [root stringByAppendingPathComponent:@"Folder.zip"];
  NSString *dest = [root stringByAppendingPathComponent:@"Out"];
  NSMutableData *data = [NSMutableData dataWithLength:FileSize];
  NSError *error = nil;
  Observer *obs;
  NSUInteger i;

  [fm removeFileAtPath:root handler:nil];
  [fm createDirectoryAtPath:root attributes:nil];
  [fm createDirectoryAtPath:folder attributes:nil];
  /* Bytes that do not compress, so the archive is about as large as its
   * contents and extraction reports more than once. */
  for (i = 0; i < FileSize; i++) {
    ((unsigned char *)[data mutableBytes])[i] = (unsigned char)((i * 2654435761U) >> 24);
  }
  for (i = 0; i < 3; i++) {
    [data writeToFile:[folder stringByAppendingPathComponent:[NSString
                                                                 stringWithFormat:@"%lu",
                                                                                  (unsigned long)i]]
           atomically:NO];
  }

  obs = [[Observer new] autorelease];
  PASS([GWMetaArchive compressPaths:@[ folder ] toArchiveAt:zip progress:obs error:&error],
       "compressing with an observer succeeds");
  PASS(obs->lastTotal == 3 * FileSize, "the total of a compression is the size of its files");
  PASS(obs->lastDone == obs->lastTotal, "a finished compression reports all bytes done");
  PASS(obs->reports > 1 && !obs->wentBack, "compression reports climb as it goes");

  obs = [[Observer new] autorelease];
  PASS([GWMetaArchive extractArchive:zip toDir:dest progress:obs error:&error],
       "extracting with an observer succeeds");
  PASS(obs->lastTotal > 0 && obs->lastDone <= obs->lastTotal && !obs->wentBack,
       "extraction counts archive bytes read up to the archive size");

  obs = [[Observer new] autorelease];
  obs->stopAfter = FileSize;
  [fm removeFileAtPath:zip handler:nil];
  error = nil;
  PASS(![GWMetaArchive compressPaths:@[ folder ] toArchiveAt:zip progress:obs error:&error],
       "a compression its observer stops fails");
  PASS([[error domain] isEqual:NSCocoaErrorDomain] && [error code] == NSUserCancelledError,
       "a stopped compression says it was cancelled");
  PASS(obs->lastDone < obs->lastTotal, "a stopped compression goes no further");

  [fm removeFileAtPath:root handler:nil];
  [pool release];
  return 0;
}
