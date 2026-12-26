/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The write of a disk image as an operation (S-ISO-301 to S-ISO-304,
 * S-ISO-402): what the progress row reads, and when Stop counts.  The
 * helper is never started; its output lines are fed in by hand. */

#import "GWImageWriteOperation.h"
#import <GWPlatform/ISOWriteState.h>
#import "Testing.h"
#include <unistd.h>

/* What the operation does between its own steps; declared here to drive
 * it without a helper. */
@interface GWImageWriteOperation (Driven)
- (void)takeEvent:(ISOWriteEvent)event;
- (void)noteLine:(NSString *)line output:(GWImageHelperOutput *)output;
- (BOOL)isStopped;
@end

static GWDisk *Stick(void)
{
  GWDiskScanner *scanner = [[[GWDiskScanner alloc] initWithSystem:GWSystemFreeBSD] autorelease];
  scanner.fstabPath = @"/nonexistent/fstab";
  scanner.swapsPath = @"/nonexistent/swaps";
  scanner.geomText = [[^NSString *(void) {
    return @"0 DISK da0 16008609792 512 hd 255 sc 63\n";
  } copy] autorelease];
  scanner.tableReader = [[^NSArray *(void) {
    return @[];
  } copy] autorelease];
  return [[scanner disks] firstObject];
}

static GWImageWriteOperation *Operation(NSString *image, GWDisk *disk)
{
  return [[[GWImageWriteOperation alloc] initWithImage:image
                                                  disk:disk
                                                verify:YES
                                                helper:@"/nonexistent/helper"
                                              elevator:@"/nonexistent/sudo"] autorelease];
}

static void Advance(GWImageWriteOperation *operation, ISOWriteEvent last)
{
  ISOWriteEvent steps[] = { ISOWriteEventValidate, ISOWriteEventConfirm, ISOWriteEventUnmount,
                            ISOWriteEventWrite, ISOWriteEventVerify };
  for (size_t i = 0; i < sizeof(steps) / sizeof(steps[0]); i++) {
    [operation takeEvent:steps[i]];
    if (steps[i] == last) {
      break;
    }
  }
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_ImageWriteOperation-%d",
                                                                (int)getpid()]];
  NSFileManager *files = [NSFileManager defaultManager];
  [files createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:NULL];
  NSString *image = [root stringByAppendingPathComponent:@"disk.img"];
  [[NSMutableData dataWithLength:1000] writeToFile:image atomically:NO];
  GWDisk *disk = Stick();

  START_SET("S-ISO-301 the row reads the status dictionary")
  PASS(disk != nil, "the fixture disk exists");
  GWImageWriteOperation *operation = Operation(image, disk);
  NSDictionary *status = [operation status];
  PASS([[status objectForKey:GWOperationTotalBytesKey] unsignedLongLongValue] == 1000 &&
           [[status objectForKey:GWOperationBytesCompleteKey] unsignedLongLongValue] == 0 &&
           [[status objectForKey:GWOperationProgressKey] doubleValue] == 0,
       "before the helper reports, the image size is the total and nothing is done");
  PASS([operation state] == GWOperationStatePending, "an operation not begun is pending");
  Advance(operation, ISOWriteEventWrite);
  PASS([operation state] == GWOperationStateRunning &&
           [operation stage] == GWOperationStageRunning,
       "a write under way is running");
  GWImageHelperOutput *output = [[[GWImageHelperOutput alloc] init] autorelease];
  [operation noteLine:@"PROGRESS write 500 1000" output:output];
  status = [operation status];
  PASS([[status objectForKey:GWOperationBytesCompleteKey] unsignedLongLongValue] == 500 &&
           [[status objectForKey:GWOperationBytesRemainingKey] unsignedLongLongValue] == 500,
       "the bytes written are the bytes complete");
  double half = [[status objectForKey:GWOperationProgressKey] doubleValue];
  PASS(half > 0.4 && half < 0.5, "half the image fills half of the bar, less the verify share");
  [operation noteLine:@"PROGRESS write 100 1000" output:output];
  PASS([[[operation status] objectForKey:GWOperationProgressKey] doubleValue] >= half,
       "the bar never goes back");
  [operation noteLine:@"PROGRESS verify 1 3" output:output];
  status = [operation status];
  PASS([[status objectForKey:GWOperationBytesCompleteKey] unsignedLongLongValue] == 1000 &&
           [[status objectForKey:GWOperationProgressKey] doubleValue] > 0.95,
       "verification moves the bar through the last part of the scale (S-ISO-402)");
  [operation noteLine:@"some banner" output:output];
  PASS([[[operation status] objectForKey:GWOperationBytesCompleteKey] unsignedLongLongValue] ==
           1000,
       "a line that is no progress line changes nothing");
  END_SET("S-ISO-301 the row reads the status dictionary")

  START_SET("S-ISO-303, S-ISO-402 when Stop counts")
  GWImageWriteOperation *idle = Operation(image, disk);
  [idle stop];
  PASS(![idle isStopped], "Stop before the write does nothing");
  GWImageWriteOperation *writing = Operation(image, disk);
  Advance(writing, ISOWriteEventWrite);
  [writing stop];
  PASS([writing isStopped], "Stop while writing is asked for, so the helper is ended");
  GWImageWriteOperation *verifying = Operation(image, disk);
  Advance(verifying, ISOWriteEventVerify);
  [verifying stop];
  PASS(![verifying isStopped], "Stop while verifying is ignored (S-ISO-402)");
  GWImageWriteOperation *done = Operation(image, disk);
  Advance(done, ISOWriteEventWrite);
  [done takeEvent:ISOWriteEventSucceed];
  [done stop];
  PASS(![done isStopped] && [done state] == GWOperationStateDone,
       "Stop after the image was written comes too late (S-ISO-302)");
  END_SET("S-ISO-303, S-ISO-402 when Stop counts")

  START_SET("S-ISO-505 erasing a disk is an operation of its own row")
  GWImageWriteOperation *erase =
      [[[GWImageWriteOperation alloc] initErasingDisk:disk
                                               volume:@"/media/me/my stick"
                                                 name:@"my stick"
                                               helper:@"/nonexistent/helper"
                                             elevator:@"/nonexistent/sudo"] autorelease];
  PASS([[erase progressTitle] isEqual:@"Erasing \"da0\""], "the row says which disk is erased");
  PASS(![erase canStop], "it has no Stop: a disk half erased holds no file system");
  PASS([Operation(image, disk) progressTitle] == nil && [Operation(image, disk) canStop],
       "an image write keeps the title of a copy and its Stop");
  PASS([[erase.request.names firstObject] isEqual:@"my stick"], "the row shows the volume's icon");
  Advance(erase, ISOWriteEventWrite);
  [erase stop];
  PASS(![erase isStopped], "Stop is ignored");
  GWImageHelperOutput *steps = [[[GWImageHelperOutput alloc] init] autorelease];
  [erase noteLine:@"PROGRESS write 2 3" output:steps];
  double two = [[[erase status] objectForKey:GWOperationProgressKey] doubleValue];
  PASS(two > 0.6 && two < 0.7, "the bar moves by the helper's steps");
  PASS([[[erase status] objectForKey:GWOperationTotalBytesKey] unsignedLongLongValue] == 0,
       "no bytes are counted");
  END_SET("S-ISO-505 erasing a disk is an operation of its own row")

  [files removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
