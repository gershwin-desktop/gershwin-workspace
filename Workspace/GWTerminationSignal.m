/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "GWTerminationSignal.h"

#ifndef _WIN32

#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <string.h>
#include <unistd.h>

static int signalPipe[2] = { -1, -1 };

/* Async-signal-safe: one write, errno kept for the interrupted code.  A
 * full pipe already holds a pending request, so a failed write loses
 * nothing. */
static void
requestTermination(int sig)
{
  int saved = errno;
  char byte = 1;

  (void)sig;
  (void)write(signalPipe[1], &byte, 1);
  errno = saved;
}

@interface GWTerminationSignalReader : NSObject
{
  NSFileHandle *_handle;
}
- (instancetype)initWithFileDescriptor:(int)fd;
@end

@implementation GWTerminationSignalReader

- (instancetype)initWithFileDescriptor:(int)fd
{
  self = [super init];
  if (self != nil)
    {
      _handle = [[NSFileHandle alloc] initWithFileDescriptor: fd closeOnDealloc: YES];
      [[NSNotificationCenter defaultCenter]
        addObserver: self
           selector: @selector(signalArrived:)
               name: NSFileHandleReadCompletionNotification
             object: _handle];
      [self readNext];
    }
  return self;
}

- (void)readNext
{
  [_handle readInBackgroundAndNotifyForModes:
    [NSArray arrayWithObjects: NSDefaultRunLoopMode, NSModalPanelRunLoopMode,
             NSEventTrackingRunLoopMode, nil]];
}

- (void)signalArrived:(NSNotification *)notification
{
  /* Read again first: an application that does not quit (its delegate
   * refused) still answers the next signal. */
  [self readNext];
  [NSApp terminate: nil];
}

@end

void
GWTerminateOnSignalsFromRunLoop(void)
{
  static GWTerminationSignalReader *reader = nil;
  struct sigaction action;
  int i;

  if (reader != nil)
    {
      return;
    }
  if (pipe(signalPipe) != 0)
    {
      return;
    }
  for (i = 0; i < 2; i++)
    {
      fcntl(signalPipe[i], F_SETFD, FD_CLOEXEC);
      fcntl(signalPipe[i], F_SETFL, fcntl(signalPipe[i], F_GETFL, 0) | O_NONBLOCK);
    }
  reader = [[GWTerminationSignalReader alloc] initWithFileDescriptor: signalPipe[0]];

  memset(&action, 0, sizeof(action));
  action.sa_handler = requestTermination;
  sigemptyset(&action.sa_mask);
  action.sa_flags = SA_RESTART;
  sigaction(SIGTERM, &action, NULL);
  sigaction(SIGINT, &action, NULL);
}

#else

void
GWTerminateOnSignalsFromRunLoop(void)
{
}

#endif
