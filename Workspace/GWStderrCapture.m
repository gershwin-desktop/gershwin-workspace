/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWStderrCapture.h"

#ifndef _WIN32

#include <errno.h>
#include <fcntl.h>
#include <poll.h>
#include <pthread.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

/* How much one read takes from the pipe. */
#define GW_STDERR_CHUNK 4096
#define GW_STDERR_READS_AFTER_STOP 64

static int originalStderr = -1;
static int stderrPipe[2] = { -1, -1 };
/* A byte here tells the thread to stop; the stderr pipe cannot, as the
 * helpers and applications Workspace starts keep its write end open. */
static int stopPipe[2] = { -1, -1 };
static pthread_t readerThread;
static pid_t readerProcess = -1;
static GWStderrLineFunction lineFunction = NULL;

static void closePipe(int fds[2])
{
  if (fds[0] != -1) {
    close(fds[0]);
  }
  if (fds[1] != -1) {
    close(fds[1]);
  }
  fds[0] = -1;
  fds[1] = -1;
}

static void handLines(NSMutableString *lineBuffer, BOOL all)
{
  NSArray *lines = [lineBuffer componentsSeparatedByString:@"\n"];
  NSUInteger count = [lines count];
  NSUInteger index;

  /* Without all, the last piece is a line not ended yet and waits. */
  for (index = 0; index < count; index++) {
    NSString *line = [lines objectAtIndex:index];

    if (index + 1 == count && all == NO) {
      break;
    }
    if ([line length] > 0) {
      lineFunction(line);
    }
  }
  [lineBuffer setString:all ? @"" : [lines lastObject]];
}

/* What one read got: copied out as it came, then split into lines. */
static void handChunk(NSMutableString *lineBuffer, char *buffer, ssize_t length)
{
  NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
  NSString *chunk;

  write(originalStderr, buffer, length);
  buffer[length] = '\0';
  chunk = [NSString stringWithUTF8String:buffer];
  if (chunk != nil) {
    [lineBuffer appendString:chunk];
  }
  handLines(lineBuffer, NO);
  [pool release];
}

/* YES when the stderr pipe has something to read.  Before a stop it waits
 * for that or the stop; once asked to stop, it only looks at what is
 * already in the pipe. */
static BOOL waitForInput(BOOL *stopping)
{
  for (;;) {
    struct pollfd fds[2];

    fds[0].fd = stderrPipe[0];
    fds[0].events = POLLIN;
    fds[0].revents = 0;
    fds[1].fd = stopPipe[0];
    fds[1].events = POLLIN;
    fds[1].revents = 0;
    if (poll(fds, *stopping ? 1 : 2, *stopping ? 0 : -1) < 0) {
      if (errno == EINTR) {
        continue;
      }
      return NO;
    }
    if (fds[1].revents != 0) {
      *stopping = YES;
    }
    if ((fds[0].revents & (POLLIN | POLLHUP)) != 0) {
      return YES;
    }
    if (*stopping) {
      return NO;
    }
  }
}

static void *readStderr(void *arg)
{
  NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
  NSMutableString *lineBuffer = [[NSMutableString alloc] init];
  BOOL stopping = NO;
  /* A program Workspace started may go on writing; the reads after a stop
   * are bounded so that the stop is not held up by it. */
  int readsLeft = GW_STDERR_READS_AFTER_STOP;
  char buffer[GW_STDERR_CHUNK + 1];

  (void)arg;
  while (waitForInput(&stopping)) {
    ssize_t bytesRead;

    if (stopping && readsLeft-- == 0) {
      break;
    }
    bytesRead = read(stderrPipe[0], buffer, GW_STDERR_CHUNK);
    if (bytesRead < 0 && (errno == EINTR || errno == EAGAIN)) {
      continue;
    }
    if (bytesRead <= 0) {
      break;
    }
    handChunk(lineBuffer, buffer, bytesRead);
  }
  handLines(lineBuffer, YES);
  [lineBuffer release];
  [pool release];
  return NULL;
}

/* exit() runs the handlers registered with atexit() last first, so this
 * one, registered once the application runs, comes before Foundation's own
 * clean-up, which frees what the thread works with (time zones for its
 * timestamps, string placeholders).  The lines logged on the way out wake
 * the thread just then; left running, it could use them freed. */
static void stopAtExit(void)
{
  GWStderrCaptureStop();
}

BOOL GWStderrCaptureStart(GWStderrLineFunction function)
{
  static BOOL atExitRegistered = NO;
  int end;

  if (originalStderr != -1 || function == NULL) {
    return NO;
  }
  if (pipe(stderrPipe) != 0) {
    return NO;
  }
  if (pipe(stopPipe) != 0) {
    closePipe(stderrPipe);
    return NO;
  }
  /* The programs Workspace starts get the write end of the stderr pipe as
   * their standard error, but nothing else. */
  for (end = 0; end < 2; end++) {
    fcntl(stopPipe[end], F_SETFD, FD_CLOEXEC);
  }
  fcntl(stderrPipe[0], F_SETFD, FD_CLOEXEC);
  fcntl(stderrPipe[1], F_SETFD, FD_CLOEXEC);
  originalStderr = dup(STDERR_FILENO);
  if (originalStderr == -1 || dup2(stderrPipe[1], STDERR_FILENO) == -1) {
    if (originalStderr != -1) {
      close(originalStderr);
    }
    closePipe(stderrPipe);
    closePipe(stopPipe);
    originalStderr = -1;
    return NO;
  }
  fcntl(originalStderr, F_SETFD, FD_CLOEXEC);
  /* Unbuffered, so each line reaches the pipe as it is written. */
  setvbuf(stderr, NULL, _IONBF, 0);
  lineFunction = function;
  if (pthread_create(&readerThread, NULL, readStderr, NULL) != 0) {
    dup2(originalStderr, STDERR_FILENO);
    close(originalStderr);
    closePipe(stderrPipe);
    closePipe(stopPipe);
    originalStderr = -1;
    return NO;
  }
  readerProcess = getpid();
  if (atExitRegistered == NO) {
    atExitRegistered = YES;
    atexit(stopAtExit);
  }
  return YES;
}

void GWStderrCaptureStop(void)
{
  char byte = 1;

  /* A forked child that exits has no reader thread to wait for. */
  if (originalStderr == -1 || readerProcess != getpid()) {
    return;
  }
  /* What is written from here on goes straight out, so the thread has a
   * known amount left to read. */
  fflush(stderr);
  dup2(originalStderr, STDERR_FILENO);
  while (write(stopPipe[1], &byte, 1) < 0 && errno == EINTR) {
  }
  pthread_join(readerThread, NULL);
  readerProcess = -1;
  close(originalStderr);
  originalStderr = -1;
  closePipe(stderrPipe);
  closePipe(stopPipe);
}

#else

BOOL GWStderrCaptureStart(GWStderrLineFunction function)
{
  (void)function;
  return NO;
}

void GWStderrCaptureStop(void) {}

#endif
