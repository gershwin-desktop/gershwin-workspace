/*
 * GWProcessAlive.h
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef GW_PROCESS_ALIVE_H
#define GW_PROCESS_ALIVE_H

#import <Foundation/Foundation.h>

#ifdef _WIN32
#import "GWWin32Process.h"
#else
#include <errno.h>
#include <signal.h>
#endif

/* Whether a process with this pid exists, whoever owns it: kill() answers
 * EPERM for another user's. */
static inline BOOL GWProcessIsAlive(pid_t pid)
{
  if (pid <= 0) {
    return NO;
  }
#ifdef _WIN32
  return GWWin32ProcessIsAlive(pid);
#else
  return (kill(pid, 0) == 0 || errno == EPERM);
#endif
}

#endif /* GW_PROCESS_ALIVE_H */
