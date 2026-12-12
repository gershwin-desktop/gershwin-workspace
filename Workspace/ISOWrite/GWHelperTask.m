/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWHelperTask.h"

#include <errno.h>
#include <unistd.h>
#ifndef _WIN32
#include <sys/select.h>
#endif

/* How long a wait for output lasts before shouldStop is asked again. */
static const int GWHelperTaskPollMicroseconds = 100000;

/* Hands each complete line in pending to each and keeps the rest; at the
 * end of the output, the rest is a line too. */
static void GWHelperTaskTakeLines(NSMutableData *pending, BOOL atEnd, void (^each)(NSString *))
{
  const char *bytes = [pending bytes];
  NSUInteger length = [pending length];
  NSUInteger start = 0;
  NSUInteger i;

  for (i = 0; i <= length; i++) {
    BOOL lineEnds = (i < length) ? (bytes[i] == '\n') : (atEnd && i > start);

    if (lineEnds) {
      NSString *line = [[NSString alloc] initWithBytes:bytes + start
                                                length:i - start
                                              encoding:NSUTF8StringEncoding];

      if (line != nil && [line length] > 0) {
        each(line);
      }
      [line release];
      start = i + 1;
    }
  }
  [pending replaceBytesInRange:NSMakeRange(0, MIN(start, length)) withBytes:NULL length:0];
}

@implementation GWHelperTask

+ (BOOL)runTask:(NSTask *)task
    lineHandler:(void (^)(NSString *line))handler
     shouldStop:(BOOL (^)(void))shouldStop
          error:(NSString **)error
{
  NSPipe *pipe = [NSPipe pipe];
  NSFileHandle *reader = [pipe fileHandleForReading];
  NSMutableData *pending = [NSMutableData data];
  __block NSString *firstError = nil;
  __block NSString *lastLine = nil;
  void (^each)(NSString *) = ^(NSString *line) {
    if (firstError == nil && [line hasPrefix:@"ERROR: "]) {
      firstError = [[line substringFromIndex:7] retain];
    }
    if (![line hasPrefix:@"PROGRESS:"] && ![line hasPrefix:@"INFO:"]) {
      [lastLine release];
      lastLine = [line retain];
    }
    if (handler != nil) {
      handler(line);
    }
  };
  BOOL stopped = NO;
  BOOL succeeded;

  if (error != NULL) {
    *error = nil;
  }
  [task setStandardOutput:[NSFileHandle fileHandleWithNullDevice]];
  [task setStandardError:pipe];
  @try {
    [task launch];
  }
  @catch (NSException *e) {
    if (error != NULL) {
      *error = [e reason];
    }
    return NO;
  }

  /* Read until the helper closes its end, which it does when it exits. */
  for (;;) {
    NSAutoreleasePool *pool = [NSAutoreleasePool new];
    BOOL atEnd = NO;

    if (!stopped && shouldStop != nil && shouldStop()) {
      stopped = YES;
      [task terminate];
    }
#ifdef _WIN32
    /* Pipes cannot be waited on with a timeout here, so a stop is noticed
     * with the next output. */
    {
      NSData *data = [reader availableData];

      atEnd = ([data length] == 0);
      [pending appendData:data];
    }
#else
    {
      int fd = [reader fileDescriptor];
      fd_set readable;
      struct timeval timeout = { 0, GWHelperTaskPollMicroseconds };
      char chunk[4096];
      ssize_t count = 0;

      FD_ZERO(&readable);
      FD_SET(fd, &readable);
      int ready = select(fd + 1, &readable, NULL, NULL, &timeout);

      if (ready > 0) {
        count = read(fd, chunk, sizeof(chunk));
        atEnd = (count == 0 || (count < 0 && errno != EINTR && errno != EAGAIN));
      }
      else if (ready < 0) {
        atEnd = (errno != EINTR);
      }
      if (count > 0) {
        [pending appendBytes:chunk length:(NSUInteger)count];
      }
    }
#endif
    GWHelperTaskTakeLines(pending, atEnd, each);
    [pool release];
    if (atEnd) {
      break;
    }
  }
  [task waitUntilExit];

  succeeded = (!stopped && [task terminationReason] == NSTaskTerminationReasonExit &&
               [task terminationStatus] == 0);
  if (!succeeded && !stopped && error != NULL) {
    if (firstError != nil) {
      *error = [[firstError retain] autorelease];
    }
    else if (lastLine != nil) {
      *error = [[lastLine retain] autorelease];
    }
    else if ([task terminationReason] == NSTaskTerminationReasonExit) {
      *error =
          [NSString stringWithFormat:@"The helper ended with status %d.", [task terminationStatus]];
    }
    else {
      *error = [NSString
          stringWithFormat:@"The helper was ended by signal %d.", [task terminationStatus]];
    }
  }
  [firstError release];
  [lastLine release];
  return succeeded;
}

@end
