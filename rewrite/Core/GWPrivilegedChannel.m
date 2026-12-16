/*
 * GWPrivilegedChannel.m
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWPrivilegedChannel.h"

#include <errno.h>
#include <unistd.h>

const char *const GWFileOperationHelperFlag = "--file-operation";

NSString *const GWPrivilegedOperation = @"operation";
NSString *const GWPrivilegedStart = @"start";
NSString *const GWPrivilegedStop = @"stop";
NSString *const GWPrivilegedAnswer = @"answer";

NSString *const GWPrivilegedReady = @"ready";
NSString *const GWPrivilegedRegistered = @"registered";
NSString *const GWPrivilegedProgressItems = @"progressItems";
NSString *const GWPrivilegedProgressDone = @"progressDone";
NSString *const GWPrivilegedStatusText = @"statusText";
NSString *const GWPrivilegedHideProgress = @"hideProgress";
NSString *const GWPrivilegedProcessedFiles = @"processedFiles";
NSString *const GWPrivilegedCompletedItems = @"completedItems";
NSString *const GWPrivilegedDidChange = @"didChange";
NSString *const GWPrivilegedEndOperation = @"endOperation";
NSString *const GWPrivilegedCleanUp = @"cleanUp";
NSString *const GWPrivilegedAskToSkip = @"askToSkip";
NSString *const GWPrivilegedAskConflict = @"askConflict";
NSString *const GWPrivilegedErrorAlert = @"errorAlert";

/* No message comes near this: the operation dictionary is the largest. */
static const uint32_t MaxMessageLength = 64 * 1024 * 1024;

NSData *GWPrivilegedEncodeMessage(NSArray *message)
{
  NSData *plist;
  NSMutableData *frame;
  uint32_t length;
  unsigned char header[4];

  /* Binary, because a file name may hold control characters XML has no
   * way to write. */
  plist = [NSPropertyListSerialization dataWithPropertyList:message
                                                     format:NSPropertyListBinaryFormat_v1_0
                                                    options:0
                                                      error:NULL];
  if (plist == nil || [plist length] > MaxMessageLength) {
    return nil;
  }
  length = (uint32_t)[plist length];
  header[0] = (length >> 24) & 0xff;
  header[1] = (length >> 16) & 0xff;
  header[2] = (length >> 8) & 0xff;
  header[3] = length & 0xff;
  frame = [NSMutableData dataWithCapacity:sizeof(header) + length];
  [frame appendBytes:header length:sizeof(header)];
  [frame appendData:plist];
  return frame;
}

NSArray *GWPrivilegedTakeMessages(NSMutableData *buffer, BOOL *malformed)
{
  NSMutableArray *messages = [NSMutableArray array];
  NSUInteger offset = 0;

  *malformed = NO;
  while ([buffer length] - offset >= 4) {
    const unsigned char *bytes = (const unsigned char *)[buffer bytes] + offset;
    uint32_t length = ((uint32_t)bytes[0] << 24) | ((uint32_t)bytes[1] << 16) |
                      ((uint32_t)bytes[2] << 8) | (uint32_t)bytes[3];
    NSData *plist;
    id message;

    if (length > MaxMessageLength) {
      *malformed = YES;
      break;
    }
    if ([buffer length] - offset - 4 < length) {
      break;
    }
    plist = [NSData dataWithBytes:bytes + 4 length:length];
    message = [NSPropertyListSerialization propertyListWithData:plist
                                                        options:NSPropertyListImmutable
                                                         format:NULL
                                                          error:NULL];
    if ([message isKindOfClass:[NSArray class]] == NO || [message count] == 0 ||
        [[message objectAtIndex:0] isKindOfClass:[NSString class]] == NO) {
      *malformed = YES;
      break;
    }
    [messages addObject:message];
    offset += 4 + length;
  }
  [buffer replaceBytesInRange:NSMakeRange(0, offset) withBytes:NULL length:0];
  return messages;
}

BOOL GWPrivilegedWriteAll(int descriptor, NSData *data)
{
  const char *bytes = [data bytes];
  NSUInteger left = [data length];

  while (left > 0) {
    ssize_t written = write(descriptor, bytes, left);

    if (written < 0 && errno == EINTR) {
      continue;
    }
    if (written <= 0) {
      return NO;
    }
    bytes += written;
    left -= (NSUInteger)written;
  }
  return YES;
}
