/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Stop takes effect at once (S-ISO-304, Q-C-0192): the helper here says
 * nothing at all, so a reader that waited for the next output line would
 * wait for as long as the helper lives.  The elevation tool is a script of
 * the test; nothing is written to a disk. */

#import "GWImageWriteOperation.h"
#import "Testing.h"
#import <GWPlatform/ISOWriteState.h>
#include <unistd.h>

@interface GWImageWriteOperation (Driven)
- (void)takeEvent:(ISOWriteEvent)event;
- (void)runHelper;
@end

/* Runs the operation's reader on a thread of its own, as begin does. */
@interface Reader : NSObject {
@public
  GWImageWriteOperation *operation;
  volatile BOOL done;
}
- (void)run:(id)unused;
@end

@implementation Reader
- (void)run:(id)unused
{
  [operation runHelper];
  done = YES;
}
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

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString
                                         stringWithFormat:@"t_ImageWriteStop-%d", (int)getpid()]];
  NSFileManager *files = [NSFileManager defaultManager];
  [files createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:NULL];
  NSString *image = [root stringByAppendingPathComponent:@"disk.img"];
  [[NSMutableData dataWithLength:1000] writeToFile:image atomically:NO];
  /* The helper is the process itself, so that ending it ends the reader's pipe. */
  NSString *script = [root stringByAppendingPathComponent:@"silent"];
  [@"#!/bin/sh\nexec sleep 30\n" writeToFile:script
                                  atomically:NO
                                    encoding:NSUTF8StringEncoding
                                       error:NULL];
  chmod([script fileSystemRepresentation], 0755);

  START_SET("S-ISO-304 Q-C-0192 Stop does not wait for the next output line")
  GWImageWriteOperation *operation =
      [[[GWImageWriteOperation alloc] initWithImage:image
                                               disk:Stick()
                                             verify:NO
                                             helper:@"/nonexistent/helper"
                                           elevator:script] autorelease];
  [operation takeEvent:ISOWriteEventValidate];
  [operation takeEvent:ISOWriteEventConfirm];
  [operation takeEvent:ISOWriteEventUnmount];
  [operation takeEvent:ISOWriteEventWrite];
  Reader *reader = [[[Reader alloc] init] autorelease];
  reader->operation = operation;
  [NSThread detachNewThreadSelector:@selector(run:) toTarget:reader withObject:nil];
  [NSThread sleepForTimeInterval:0.7];
  PASS(!reader->done, "the helper is running and has said nothing");
  NSDate *stopped = [NSDate date];
  [operation stop];
  while (!reader->done && -[stopped timeIntervalSinceNow] < 10) {
    [NSThread sleepForTimeInterval:0.02];
  }
  PASS(reader->done && -[stopped timeIntervalSinceNow] < 2,
       "Stop ends the helper and the reader within moments, not after the helper's 30 seconds");
  END_SET("S-ISO-304 Q-C-0192 Stop does not wait for the next output line")

  [files removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
