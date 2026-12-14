/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWProcessOwnership.h"
#ifdef _WIN32
#import "GWWin32Process.h"
#endif

#include <ctype.h>
#include <limits.h>
#include <errno.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#if !defined(__linux__) && !defined(_WIN32)
#include <sys/param.h>
#include <sys/sysctl.h>
#if defined(__FreeBSD__)
#include <sys/user.h>
#endif
#endif

NSString * const GWLaunchDisplayKey = @"GWLaunchDisplay";

/* Splits "[host]:display[.screen]".  The local socket may be written ":N" or
 * "unix:N"; any other host (including "localhost", which is TCP and commonly
 * an ssh forwarding) is a different server. */
static BOOL GWParseDisplay(NSString *name, NSString **host, long *display, long *screen)
{
  NSRange colon;
  const char *s;
  char *end;

  if ([name length] == 0)
    return NO;
  colon = [name rangeOfString: @":" options: NSBackwardsSearch];
  if (colon.location == NSNotFound)
    return NO;

  *host = [name substringToIndex: colon.location];
  if ([*host isEqualToString: @"unix"])
    *host = @"";

  s = [[name substringFromIndex: NSMaxRange(colon)] UTF8String];
  if (!isdigit((unsigned char)s[0]))
    return NO;
  *display = strtol(s, &end, 10);
  *screen = 0;
  if (*end == '\0')
    return YES;
  if (*end != '.' || !isdigit((unsigned char)end[1]))
    return NO;
  *screen = strtol(end + 1, &end, 10);
  return (*end == '\0');
}

/* Environments are NUL-separated "KEY=value" strings on Linux, FreeBSD and
 * NetBSD. */
#ifndef _WIN32
static NSString *GWDisplayInEnvironmentBlock(const char *buf, size_t len)
{
  size_t i = 0;

  while (i < len)
    {
      const char *entry = buf + i;
      size_t n = strnlen(entry, len - i);

      if (n > 8 && strncmp(entry, "DISPLAY=", 8) == 0)
        return [[[NSString alloc] initWithBytes: entry + 8
                                         length: n - 8
                                       encoding: NSUTF8StringEncoding] autorelease];
      i += n + 1;
    }
  return nil;
}
#endif /* !_WIN32 */

#if defined(__linux__)

/* Reads the number the format scans from the first line of the
 * process's status file that it matches. */
static BOOL GWProcessStatusNumber(pid_t pid, const char *format, long *value)
{
  char path[64];
  char line[256];
  FILE *f;
  BOOL found = NO;

  snprintf(path, sizeof(path), "/proc/%d/status", (int)pid);
  f = fopen(path, "r");
  if (f == NULL)
    {
      return NO;
    }
  while (found == NO && fgets(line, sizeof(line), f) != NULL)
    {
      found = (sscanf(line, format, value) == 1);
    }
  fclose(f);
  return found;
}

static BOOL GWProcessEffectiveUID(pid_t pid, uid_t *uid)
{
  long euid;

  /* "Uid:" lists real, effective, saved and filesystem uid. */
  if (GWProcessStatusNumber(pid, "Uid: %*lu %ld", &euid) == NO)
    {
      return NO;
    }
  *uid = (uid_t)euid;
  return YES;
}

static BOOL GWProcessParentPID(pid_t pid, pid_t *ppid)
{
  long parent;

  if (GWProcessStatusNumber(pid, "PPid: %ld", &parent) == NO)
    {
      return NO;
    }
  *ppid = (pid_t)parent;
  return YES;
}

static NSString *GWProcessDisplay(pid_t pid)
{
  char path[64];
  NSMutableData *env = [NSMutableData data];
  char chunk[4096];
  size_t n;
  FILE *f;

  snprintf(path, sizeof(path), "/proc/%d/environ", (int)pid);
  f = fopen(path, "r");
  if (f == NULL)
    return nil;
  /* procfs reports size 0, so read until EOF. */
  while ((n = fread(chunk, 1, sizeof(chunk), f)) > 0)
    [env appendBytes: chunk length: n];
  fclose(f);
  return GWDisplayInEnvironmentBlock([env bytes], [env length]);
}

#elif defined(__FreeBSD__) || defined(__NetBSD__) || defined(__OpenBSD__)

#if defined(__FreeBSD__) || defined(__OpenBSD__)
typedef struct kinfo_proc GWKinfoProc;
#else
typedef struct kinfo_proc2 GWKinfoProc;
#endif

static BOOL GWProcessInfo(pid_t pid, GWKinfoProc *kp)
{
#if defined(__FreeBSD__)
  int mib[4] = {CTL_KERN, KERN_PROC, KERN_PROC_PID, pid};
#elif defined(__OpenBSD__)
  int mib[6] = {CTL_KERN, KERN_PROC, KERN_PROC_PID, pid, sizeof(GWKinfoProc), 1};
#else
  int mib[6] = {CTL_KERN, KERN_PROC2, KERN_PROC_PID, pid, sizeof(GWKinfoProc), 1};
#endif
  size_t len = sizeof(*kp);

  /* A pid that does not exist yields success with no record. */
  return sysctl(mib, sizeof(mib) / sizeof(mib[0]), kp, &len, NULL, 0) == 0
         && len == sizeof(*kp);
}

static BOOL GWProcessEffectiveUID(pid_t pid, uid_t *uid)
{
  GWKinfoProc kp;

  if (GWProcessInfo(pid, &kp) == NO)
    {
      return NO;
    }
#if defined(__FreeBSD__)
  *uid = kp.ki_uid;
#else
  *uid = kp.p_uid;
#endif
  return YES;
}

static BOOL GWProcessParentPID(pid_t pid, pid_t *ppid)
{
  GWKinfoProc kp;

  if (GWProcessInfo(pid, &kp) == NO)
    {
      return NO;
    }
#if defined(__FreeBSD__)
  *ppid = kp.ki_ppid;
#else
  *ppid = kp.p_ppid;
#endif
  return YES;
}

static NSString *GWProcessDisplay(pid_t pid)
{
#if defined(__FreeBSD__)
  int mib[4] = {CTL_KERN, KERN_PROC, KERN_PROC_ENV, pid};
#else
  int mib[4] = {CTL_KERN, KERN_PROC_ARGS, pid, KERN_PROC_ENV};
#endif
  size_t size = 16384;
  NSString *display = nil;
  char *buf = NULL;

  /* The environment can be larger than any fixed guess, and not every BSD
   * reports the needed size up front, so grow until it fits. */
  for (;;)
    {
      size_t len = size;
      char *grown = realloc(buf, size);

      if (grown == NULL)
        break;
      buf = grown;
      if (sysctl(mib, 4, buf, &len, NULL, 0) == 0)
        {
#if defined(__OpenBSD__)
          /* OpenBSD returns a NULL-terminated vector of pointers relocated
           * into buf, followed by the strings. */
          char **vec = (char **)(void *)buf;
          size_t i;

          for (i = 0; vec[i] != NULL; i++)
            {
              if (strncmp(vec[i], "DISPLAY=", 8) == 0)
                {
                  display = [NSString stringWithUTF8String: vec[i] + 8];
                  break;
                }
            }
#else
          display = GWDisplayInEnvironmentBlock(buf, len);
#endif
          break;
        }
      /* A kernel that reports a needed size smaller than our buffer is
       * failing for another reason (a process in the middle of exec or exit
       * does this); doubling then only walks up to 4 MB of pointless
       * allocations for a lookup that cannot succeed. */
      if (errno != ENOMEM || len < size || size >= 4 * 1024 * 1024)
        break;
      size *= 2;
    }
  free(buf);
  return display;
}

#elif defined(_WIN32)

/* Windows: there is no per-process uid or DISPLAY to compare against.  A
 * single desktop session is assumed, so the checks below reduce to "does the
 * process exist" and the environment lookup answers "unknown". */
static NSString *GWProcessDisplay(pid_t pid)
{
  (void)pid;
  return nil;
}

#else
#error "GWProcessOwnership: no process owner/environment lookup for this OS"
#endif

#if defined(__OpenBSD__)
/* OpenBSD has no KERN_PROC_PATHNAME: the path the process was started
 * with is the first word of its arguments. */
static NSString *GWExecutableFromArguments(pid_t pid)
{
  int mib[4] = {CTL_KERN, KERN_PROC_ARGS, pid, KERN_PROC_ARGV};
  size_t size = 0;
  char *buf;
  NSString *path = nil;

  if (sysctl(mib, 4, NULL, &size, NULL, 0) != 0 || size == 0)
    {
      return nil;
    }
  buf = malloc(size);
  if (buf == NULL)
    {
      return nil;
    }
  if (sysctl(mib, 4, buf, &size, NULL, 0) == 0 && ((char **)buf)[0] != NULL)
    {
      path = [NSString stringWithUTF8String: ((char **)buf)[0]];
    }
  free(buf);
  return path;
}
#endif

@implementation GWProcessOwnership

+ (NSString *)currentDisplay
{
  const char *display = getenv("DISPLAY");

  return (display != NULL) ? [NSString stringWithUTF8String: display] : nil;
}

+ (BOOL)display:(NSString *)display isSameAsDisplay:(NSString *)other
{
  NSString *hostA, *hostB;
  long displayA, displayB, screenA, screenB;

  if (!GWParseDisplay(display, &hostA, &displayA, &screenA)
      || !GWParseDisplay(other, &hostB, &displayB, &screenB))
    return NO;
  return [hostA isEqualToString: hostB] && displayA == displayB && screenA == screenB;
}

+ (NSString *)executablePathOfProcess:(pid_t)pid
{
  if (pid <= 0)
    {
      return nil;
    }
#if defined(__linux__)
  {
    char link[64];
    char resolved[PATH_MAX];
    ssize_t len;

    snprintf(link, sizeof(link), "/proc/%d/exe", (int)pid);
    len = readlink(link, resolved, sizeof(resolved) - 1);
    if (len <= 0)
      {
        return nil;
      }
    resolved[len] = '\0';
    return [NSString stringWithUTF8String: resolved];
  }
#elif defined(__FreeBSD__) || defined(__NetBSD__)
  {
    /* Both kernels report the path, but they order the name differently. */
#if defined(__FreeBSD__)
    int mib[4] = {CTL_KERN, KERN_PROC, KERN_PROC_PATHNAME, pid};
#else
    int mib[4] = {CTL_KERN, KERN_PROC_ARGS, pid, KERN_PROC_PATHNAME};
#endif
    char resolved[PATH_MAX];
    size_t size = sizeof(resolved);

    if (sysctl(mib, 4, resolved, &size, NULL, 0) != 0)
      {
        return nil;
      }
    return [NSString stringWithUTF8String: resolved];
  }
#elif defined(__OpenBSD__)
  return GWExecutableFromArguments(pid);
#else
  return nil;
#endif
}

+ (BOOL)isProcessOwnedByCurrentUser:(pid_t)pid
{
#ifdef _WIN32
  return GWWin32ProcessIsAlive(pid);
#else
  uid_t uid;

  if (pid <= 0)
    return NO;
  return GWProcessEffectiveUID(pid, &uid) && uid == getuid();
#endif
}

+ (BOOL)isProcess:(pid_t)pid childOfProcess:(pid_t)parent
{
#ifdef _WIN32
  (void)pid;
  (void)parent;
  return NO;
#else
  pid_t ppid;

  if (pid <= 0 || parent <= 0)
    return NO;
  return GWProcessParentPID(pid, &ppid) && ppid == parent;
#endif
}

+ (BOOL)isProcess:(pid_t)pid descendantOfProcess:(pid_t)ancestor
{
#ifdef _WIN32
  (void)pid;
  (void)ancestor;
  return NO;
#else
  pid_t current = pid;
  int depth;

  if (pid <= 0 || ancestor <= 0)
    return NO;
  /* Bounded, because a process can exit and its pid be reused while we
   * walk, which could otherwise close a cycle. init (pid 1) ends every
   * chain. */
  for (depth = 0; depth < 64 && current > 1; depth++)
    {
      pid_t ppid;

      if (GWProcessParentPID(current, &ppid) == NO)
        return NO;
      if (ppid == ancestor)
        return YES;
      current = ppid;
    }
  return NO;
#endif
}

+ (NSString *)displayOfProcess:(pid_t)pid
{
  if (pid <= 0)
    return nil;
  return GWProcessDisplay(pid);
}

+ (BOOL)isProcessInCurrentSession:(pid_t)pid
{
  if ([self isProcessOwnedByCurrentUser: pid] == NO)
    return NO;
#ifdef _WIN32
  return YES;
#else
  return [self display: [self displayOfProcess: pid] isSameAsDisplay: [self currentDisplay]];
#endif
}

+ (BOOL)isNotificationInfoInCurrentSession:(NSDictionary *)info
{
  id ident = [info objectForKey: @"NSApplicationProcessIdentifier"];
  NSString *display;

  if (ident != nil)
    return [self isProcessInCurrentSession: (pid_t)[ident intValue]];

#ifdef _WIN32
  (void)display;
  return YES;
#else
  display = [info objectForKey: GWLaunchDisplayKey];
  if (display != nil)
    return [self display: display isSameAsDisplay: [self currentDisplay]];

  return NO;
#endif
}

@end
