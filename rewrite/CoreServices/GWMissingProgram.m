/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWMissingProgram.h"

/* Enough for every alert that can be waiting at once. */
static const NSUInteger Remembered = 32;

static NSLock *Lock;
static NSMutableArray *Messages;
static NSMutableArray *Programs;

static void Prepare(void)
{
  static BOOL ready;
  @synchronized([NSObject class]) {
    if (!ready) {
      Lock = [[NSLock alloc] init];
      Messages = [[NSMutableArray alloc] init];
      Programs = [[NSMutableArray alloc] init];
      ready = YES;
    }
  }
}

NSString *GWMissingProgramMessage(NSString *program, NSString *format)
{
  NSString *message = [NSString stringWithFormat:format, program];
  Prepare();
  [Lock lock];
  [Messages addObject:message];
  [Programs addObject:program];
  if ([Messages count] > Remembered) {
    [Messages removeObjectAtIndex:0];
    [Programs removeObjectAtIndex:0];
  }
  [Lock unlock];
  return message;
}

NSString *GWMissingProgramInText(NSString *text)
{
  if ([text length] == 0) {
    return nil;
  }
  NSString *program = nil;
  Prepare();
  [Lock lock];
  for (NSUInteger i = [Messages count]; i > 0 && program == nil; i--) {
    if ([text rangeOfString:[Messages objectAtIndex:i - 1]].location != NSNotFound) {
      program = [Programs objectAtIndex:i - 1];
    }
  }
  [Lock unlock];
  return program;
}
