/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWTerminationSignal.h"
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <unistd.h>

/* The write end for the handler, which can reach no object. */
static volatile int GWTerminationWriteFD = -1;

/* Only async-signal-safe calls: write and the errno it may change. */
static void GWTerminationHandler(int number)
{
  int saved = errno;
  if (GWTerminationWriteFD >= 0) {
    unsigned char byte = (unsigned char)number;
    ssize_t written = write(GWTerminationWriteFD, &byte, 1);
    (void)written;
  }
  errno = saved;
}

static BOOL MakeNonBlockingCloseOnExec(int fd)
{
  int flags = fcntl(fd, F_GETFL);
  return flags != -1 && fcntl(fd, F_SETFL, flags | O_NONBLOCK) != -1 &&
         fcntl(fd, F_SETFD, FD_CLOEXEC) != -1;
}

@implementation GWTerminationSignal {
  NSFileHandle *_reader;
  int _writeFD;
  void (^_action)(int);
  BOOL _started;
}

- (BOOL)startWithAction:(void (^)(int))action
{
  if (_started) {
    return NO;
  }
  int fds[2];
  if (pipe(fds) != 0) {
    return NO;
  }
  /* A full pipe must drop a signal, not block the handler. */
  if (!MakeNonBlockingCloseOnExec(fds[0]) || !MakeNonBlockingCloseOnExec(fds[1])) {
    close(fds[0]);
    close(fds[1]);
    return NO;
  }
  _action = [action copy];
  _writeFD = fds[1];
  GWTerminationWriteFD = fds[1];
  _reader = [[NSFileHandle alloc] initWithFileDescriptor:fds[0] closeOnDealloc:YES];
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(pipeRead:)
                                               name:NSFileHandleReadCompletionNotification
                                             object:_reader];
  [_reader readInBackgroundAndNotify];
  struct sigaction handler;
  handler.sa_handler = GWTerminationHandler;
  sigemptyset(&handler.sa_mask);
  /* Restart interrupted calls: the handler needs no early return. */
  handler.sa_flags = SA_RESTART;
  sigaction(SIGTERM, &handler, NULL);
  sigaction(SIGINT, &handler, NULL);
  _started = YES;
  return YES;
}

- (void)pipeRead:(NSNotification *)note
{
  NSData *data = [[note userInfo] objectForKey:NSFileHandleNotificationDataItem];
  const unsigned char *bytes = [data bytes];
  /* An empty read is the end of the pipe, which only a stop causes. */
  if ([data length] == 0 || !_started) {
    return;
  }
  NSUInteger count = [data length];
  /* Armed again before the actions, so a quit that is refused, or an
   * action that runs a nested loop, leaves the next signal heard. */
  [_reader readInBackgroundAndNotify];
  for (NSUInteger i = 0; i < count; i++) {
    if (_action != nil) {
      _action((int)bytes[i]);
    }
  }
}

- (void)stop
{
  if (!_started) {
    return;
  }
  _started = NO;
  struct sigaction defaults;
  defaults.sa_handler = SIG_DFL;
  sigemptyset(&defaults.sa_mask);
  defaults.sa_flags = 0;
  sigaction(SIGTERM, &defaults, NULL);
  sigaction(SIGINT, &defaults, NULL);
  GWTerminationWriteFD = -1;
  [[NSNotificationCenter defaultCenter] removeObserver:self];
  _reader = nil;
  close(_writeFD);
  _action = nil;
}

- (void)dealloc
{
  [self stop];
}

@end
