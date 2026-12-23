/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GWStderrCapture - with -d, Workspace sends its standard error through
 * a thread that copies it out and keeps the last lines for the test
 * protocol.  That thread ran Foundation code while exit() took Foundation
 * apart: the lines logged on the way out (a helper gone, a connection
 * closed) woke it just as the application ended, which is when Workspace
 * was seen to die of a segmentation fault in CI.  The thread is done
 * before the clean-up registered at startup runs. */

#import "GWStderrCapture.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

#include <stdio.h>
#include <stdlib.h>
#include <sys/wait.h>
#include <unistd.h>

#define LINES 20

static volatile int linesSeen;
static volatile int inLine;
static volatile int cleanedUp;
static volatile int lateLine;
static int resultPipe[2];

/* Slow on purpose, like the formatting the test protocol does per line, so
 * the thread is still busy when the application exits. */
static void slowLine(NSString *line)
{
  inLine = 1;
  if (cleanedUp) {
    lateLine = 1;
  }
  usleep(20000);
  linesSeen++;
  inLine = 0;
}

/* Stands for Foundation's own clean-up at exit, which is registered when
 * the application starts, long before the capture is. */
static void cleanUpStandIn(void)
{
  char result;

  cleanedUp = 1;
  if (inLine) {
    lateLine = 1;
  }
  /* A thread still at work would get to another line by now. */
  usleep(100000);
  result = lateLine ? 'L' : (linesSeen == LINES ? 'A' : 'S');
  write(resultPipe[1], &result, 1);
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  pid_t child;
  char result = '?';
  int status = 0;

  START_SET("GWStderrCapture")

  pipe(resultPipe);
  child = fork();
  if (child == 0) {
    int i;

    close(resultPipe[0]);
    atexit(cleanUpStandIn);
    if (GWStderrCaptureStart(slowLine) == NO) {
      _exit(2);
    }
    for (i = 0; i < LINES; i++) {
      fprintf(stderr, "line %d logged on the way out\n", i);
    }
    exit(0);
  }
  close(resultPipe[1]);
  if (read(resultPipe[0], &result, 1) != 1) {
    result = '?';
  }
  waitpid(child, &status, 0);
  PASS(WIFEXITED(status) && WEXITSTATUS(status) == 0, "the capturing process exits normally");
  PASS(result != 'L', "no line is handled once the clean-up at exit has begun");
  PASS(result == 'A', "the lines written before exit are all handled first");

  END_SET("GWStderrCapture")

  [arp release];
  return 0;
}
