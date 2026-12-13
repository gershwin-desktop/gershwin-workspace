/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#ifndef _WIN32

#define _GNU_SOURCE
#import "GWProcessMonitor.h"
#import "GWProcessOwnership.h"
#import <unistd.h>
#import <fcntl.h>
#import <poll.h>
#import <signal.h>
#import <pthread.h>
#import <sys/syscall.h>
#import <sys/wait.h>
#import <stdio.h>
#import <string.h>

#if defined(__linux__)
#import <dirent.h>
#else
#import <sys/types.h>
#import <sys/sysctl.h>
#import <sys/proc.h>
#if defined(__FreeBSD__)
#import <sys/user.h>
#endif
#endif

/* ------------------------------------------------------------------ */
/* Platform detection                                                 */
/* ------------------------------------------------------------------ */

#if defined(__linux__)
#define HAVE_PIDFD 1
#include <linux/types.h>
#include <sys/syscall.h>
#ifndef __NR_pidfd_open
#define __NR_pidfd_open 434
#endif
#else
#define HAVE_PIDFD 0
#endif

#if defined(__FreeBSD__) || defined(__OpenBSD__) || defined(__NetBSD__) || defined(__APPLE__)
#define HAVE_KQUEUE 1
#include <sys/event.h>
#include <sys/time.h>
#else
#define HAVE_KQUEUE 0
#endif

#define GW_PMON_MAX_PIDS 256

/* ------------------------------------------------------------------ */
/* Process-table helpers for the poll-based liveness query.            */
/* ------------------------------------------------------------------ */

/* Returns YES if the given PID is alive (kill(pid,0) semantics). */
static BOOL GWPIDAlive(pid_t pid)
{
  if (pid <= 0)
    return NO;
  int result = kill(pid, 0);
  return (result == 0) || (errno == EPERM);
}

#if defined(__linux__)
/* Returns YES if the given PID has at least one live (non-zombie) direct
 * child.  We scan /proc once per bounce iteration, which is a handful of
 * milliseconds; the alternative (event-driven child tracking) is far more
 * complex and not worth it for a dock animation guard. */
static BOOL GWPIDHasLiveChildInProc(pid_t pid)
{
  DIR *proc = opendir("/proc");
  if (proc == NULL)
    return NO;

  struct dirent *entry;
  BOOL found = NO;

  while ((entry = readdir(proc)) != NULL)
    {
      if (entry->d_name[0] < '0' || entry->d_name[0] > '9')
        continue;

      char statPath[64];
      snprintf(statPath, sizeof(statPath), "/proc/%s/stat", entry->d_name);

      FILE *f = fopen(statPath, "r");
      if (f == NULL)
        continue;

      char buf[512];
      size_t n = fread(buf, 1, sizeof(buf) - 1, f);
      fclose(f);
      if (n == 0)
        continue;
      buf[n] = '\0';

      /* stat format: "pid (comm) state ppid ..." — comm may itself contain
       * ')' and spaces, so locate the last ')' and parse state + ppid after
       * it.  We skip zombies ('Z') so an unreaped child does not keep the
       * animation alive. */
      char *closeParen = strrchr(buf, ')');
      if (closeParen == NULL)
        continue;

      char state = '\0';
      long long ppid = -1;
      if (sscanf(closeParen + 1, " %c %lld", &state, &ppid) == 2)
        {
          if (ppid == (long long)pid && state != 'Z')
            {
              found = YES;
              break;
            }
        }
    }

  closedir(proc);
  return found;
}
#else /* !__linux__ */

/* Returns YES if the given PID has a live (non-zombie) direct child.
 * Enumerates the whole process table with sysctl and filters by parent PID,
 * because the KERN_PROC selectors on the BSDs (FreeBSD, OpenBSD, NetBSD)
 * only filter by PID/PGRP/SESSION/TTY/UID and not by parent. */
static BOOL GWPIDHasLiveChildInBSD(pid_t pid)
{
#if defined(__NetBSD__)
  int mib[6] = {CTL_KERN, KERN_PROC2, KERN_PROC_ALL, 0,
                sizeof(struct kinfo_proc2), 0};
#else
  int mib[4] = {CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0};
#endif
  size_t len = 0;

  if (sysctl(mib, (sizeof(mib) / sizeof(mib[0])), NULL, &len, NULL, 0) != 0
      || len == 0)
    return NO;

  void *buf = malloc(len);
  if (buf == NULL)
    return NO;

  if (sysctl(mib, (sizeof(mib) / sizeof(mib[0])), buf, &len, NULL, 0) != 0)
    {
      free(buf);
      return NO;
    }

  BOOL found = NO;
  size_t count;

#if defined(__FreeBSD__)
  count = len / sizeof(struct kinfo_proc);
  const struct kinfo_proc *kp = buf;
  for (size_t i = 0; i < count; i++)
    {
      if (kp[i].ki_ppid == pid && kp[i].ki_stat != SZOMB)
        {
          found = YES;
          break;
        }
    }
#elif defined(__OpenBSD__)
  count = len / sizeof(struct kinfo_proc);
  const struct kinfo_proc *kp = buf;
  for (size_t i = 0; i < count; i++)
    {
      if (kp[i].p_ppid == pid && kp[i].p_stat != SZOMB)
        {
          found = YES;
          break;
        }
    }
#elif defined(__NetBSD__)
  count = len / sizeof(struct kinfo_proc2);
  const struct kinfo_proc2 *kp = buf;
  for (size_t i = 0; i < count; i++)
    {
      if (kp[i].p_ppid == pid && kp[i].p_stat != SZOMB)
        {
          found = YES;
          break;
        }
    }
#else
  (void)len;
  (void)buf;
  (void)count;
#endif

  free(buf);
  return found;
}

#endif /* __linux__ */

/* ------------------------------------------------------------------ */
/* Internal helper — wraps a callback invocation for main-thread dispatch */
/* ------------------------------------------------------------------ */

@interface _GWPMonCallback : NSObject
{
  void (^_block)(pid_t, id);
  pid_t _pid;
  id _token;
}
- (instancetype)initWithBlock:(void (^)(pid_t, id))block pid:(pid_t)pid token:(id)token;
- (void)invoke;
@end

@implementation _GWPMonCallback
- (instancetype)initWithBlock:(void (^)(pid_t, id))block pid:(pid_t)pid token:(id)token
{
  self = [super init];
  if (self)
    {
      _block = [block copy];
      _pid = pid;
      _token = [token retain];
    }
  return self;
}
- (void)dealloc
{
  [_block release];
  [_token release];
  [super dealloc];
}
- (void)invoke
{
  _block(_pid, _token);
}
@end

/* ------------------------------------------------------------------ */
/* Internal state                                                      */
/* ------------------------------------------------------------------ */

@interface GWProcessMonitor ()
{
  int _wakeupPipe[2];
  NSThread *_monitorThread;
  BOOL _running;
  pthread_mutex_t _mutex;

  struct {
    pid_t pid;
    int    fd;
    id     token;
    void  (^callback)(pid_t, id);
  } _entries[GW_PMON_MAX_PIDS];
  NSUInteger _count;
}
@end

@implementation GWProcessMonitor

/* ------------------------------------------------------------------ */
/* Singleton                                                           */
/* ------------------------------------------------------------------ */

+ (instancetype)sharedMonitor
{
  static GWProcessMonitor *shared = nil;
  if (shared == nil)
    {
      shared = [[self alloc] _init];
    }
  return shared;
}

- (instancetype)_init
{
  self = [super init];
  if (self)
    {
      _wakeupPipe[0] = -1;
      _wakeupPipe[1] = -1;
      _count = 0;
      pthread_mutex_init(&_mutex, NULL);

      if (pipe(_wakeupPipe) != 0)
        {
          [self release];
          return nil;
        }

      /* The wakeup pipe is drained with a blocking read loop below; make the
       * read end non-blocking so that read() returns EAGAIN (0 is never
       * returned) instead of blocking forever once the queued bytes are
       * consumed - the write end stays open for the lifetime of the monitor,
       * so a blocking read would never see EOF.  This can hang the monitor
       * thread (and the app's responsiveness) whenever a wakeup races with
       * a directory scan such as opening /dev. */
      {
        int flags = fcntl(_wakeupPipe[0], F_GETFL, 0);
        if (flags >= 0)
          fcntl(_wakeupPipe[0], F_SETFL, flags | O_NONBLOCK);
      }

      _running = YES;
      _monitorThread = [[NSThread alloc] initWithTarget:self
                                               selector:@selector(_monitorThreadMain)
                                                 object:nil];
      [_monitorThread setName:@"GWProcessMonitor"];
      [_monitorThread start];
    }
  return self;
}

- (void)dealloc
{
  _running = NO;

  if (_wakeupPipe[1] >= 0)
    {
      char c = 0;
      write(_wakeupPipe[1], &c, 1);
    }

  while (_monitorThread && ![_monitorThread isFinished])
    [NSThread sleepForTimeInterval:0.01];

  for (NSUInteger i = 0; i < _count; i++)
    {
      if (_entries[i].fd >= 0)
        close(_entries[i].fd);
      [_entries[i].token release];
      [_entries[i].callback release];
    }

  if (_wakeupPipe[0] >= 0) close(_wakeupPipe[0]);
  if (_wakeupPipe[1] >= 0) close(_wakeupPipe[1]);

  pthread_mutex_destroy(&_mutex);
  [super dealloc];
}

/* ------------------------------------------------------------------ */
/* Public API                                                          */
/* ------------------------------------------------------------------ */

- (void)addPID:(pid_t)pid
         token:(id)token
      callback:(void (^)(pid_t pid, id token))block
{
  if (pid <= 0 || block == nil)
    return;

  pthread_mutex_lock(&_mutex);

  for (NSUInteger i = 0; i < _count; i++)
    {
      if (_entries[i].pid == pid)
        {
          if (_entries[i].token != token)
            {
              [_entries[i].token release];
              _entries[i].token = [token retain];
            }
          if (_entries[i].callback != block)
            {
              [_entries[i].callback release];
              _entries[i].callback = [block copy];
            }
          pthread_mutex_unlock(&_mutex);
          [self _wakeup];
          return;
        }
    }

  if (_count >= GW_PMON_MAX_PIDS)
    {
      pthread_mutex_unlock(&_mutex);
      return;
    }

  int fd = -1;

#if HAVE_PIDFD
  fd = (int)syscall(__NR_pidfd_open, pid, 0);
#elif HAVE_KQUEUE
  {
    int kq = kqueue();
    if (kq >= 0)
      {
        struct kevent ev;
        EV_SET(&ev, pid, EVFILT_PROC, EV_ADD, NOTE_EXIT, 0, NULL);
        if (kevent(kq, &ev, 1, NULL, 0, NULL) == 0)
          fd = kq;
        else
          close(kq);
      }
  }
#endif

  _entries[_count].pid = pid;
  _entries[_count].fd = fd;
  _entries[_count].token = [token retain];
  _entries[_count].callback = [block copy];
  _count++;

  pthread_mutex_unlock(&_mutex);
  [self _wakeup];
}

- (void)removePID:(pid_t)pid
{
  if (pid <= 0)
    return;

  pthread_mutex_lock(&_mutex);

  for (NSUInteger i = 0; i < _count; i++)
    {
      if (_entries[i].pid == pid)
        {
          if (_entries[i].fd >= 0)
            close(_entries[i].fd);
          [_entries[i].token release];
          [_entries[i].callback release];

          _count--;
          if (i < _count)
            _entries[i] = _entries[_count];

          pthread_mutex_unlock(&_mutex);
          [self _wakeup];
          return;
        }
    }

  pthread_mutex_unlock(&_mutex);
}

/* ------------------------------------------------------------------ */
/* Internal helpers                                                    */
/* ------------------------------------------------------------------ */

- (void)_wakeup
{
  if (_wakeupPipe[1] >= 0)
    {
      char c = 0;
      write(_wakeupPipe[1], &c, 1);
    }
}

/* ------------------------------------------------------------------ */
/* Monitor thread                                                      */
/* ------------------------------------------------------------------ */

- (void)_monitorThreadMain
{
  @autoreleasepool
    {
      while (_running)
        {
          @autoreleasepool
            {
              [self _monitorTick];
            }

          if (!_running) break;

          /* Brief sleep when no kernel fds are available, so the
           * kill() fallback doesn't busy-wait. */
          usleep(500000);
        }
    }
}

- (void)_monitorTick
{
  pid_t pids[GW_PMON_MAX_PIDS];
  int    fds[GW_PMON_MAX_PIDS];
  NSUInteger count;

  pthread_mutex_lock(&_mutex);
  count = _count;
  for (NSUInteger i = 0; i < count; i++)
    {
      pids[i] = _entries[i].pid;
      fds[i]  = _entries[i].fd;
    }
  pthread_mutex_unlock(&_mutex);

  if (count == 0)
    return;

#if HAVE_PIDFD || HAVE_KQUEUE
  /* An entry whose kernel handle could not be opened (an old kernel, a
   * process gone before we looked) is only ever noticed by the kill()
   * probe below, so the wait must not block forever while one exists. */
  BOOL needProbe = NO;
  {
    struct pollfd pfds[GW_PMON_MAX_PIDS + 1];
    nfds_t npfd = 0;

    for (NSUInteger i = 0; i < count; i++)
      {
        if (fds[i] >= 0)
          {
            pfds[npfd].fd = fds[i];
            pfds[npfd].events = POLLIN;
            pfds[npfd].revents = 0;
            npfd++;
          }
        else
          {
            needProbe = YES;
          }
      }

    /* Wakeup pipe so we can interrupt poll() when the PID list changes */
    if (_wakeupPipe[0] >= 0)
      {
        pfds[npfd].fd = _wakeupPipe[0];
        pfds[npfd].events = POLLIN;
        pfds[npfd].revents = 0;
        npfd++;
      }

    if (npfd > 0)
      {
        int ret = poll(pfds, npfd, needProbe ? 500 : -1);

        if (_running == NO) return;

        /* Drain wakeup pipe */
        if (ret > 0 && _wakeupPipe[0] >= 0)
          {
            for (nfds_t j = 0; j < npfd; j++)
              {
                if (pfds[j].fd == _wakeupPipe[0] && (pfds[j].revents & POLLIN))
                  {
                    char buf[64];
                    while (read(_wakeupPipe[0], buf, sizeof(buf)) > 0) {}
                    break;
                  }
              }
          }

        /* Check which kernel fds fired */
        for (NSUInteger i = 0; i < count; i++)
          {
            if (fds[i] < 0) continue;

            int revents = 0;
            for (nfds_t j = 0; j < npfd; j++)
              {
                if (pfds[j].fd == fds[i])
                  {
                    revents = pfds[j].revents;
                    break;
                  }
              }

            if (revents & (POLLIN | POLLERR | POLLHUP))
              {
                /* Snapshot and remove entry under the lock */
                id token = nil;
                void (^cb)(pid_t, id) = nil;

                pthread_mutex_lock(&_mutex);
                for (NSUInteger ei = 0; ei < _count; ei++)
                  {
                    if (_entries[ei].pid == pids[i])
                      {
                        token = [_entries[ei].token retain];
                        cb = [_entries[ei].callback retain];
                        if (_entries[ei].fd >= 0) close(_entries[ei].fd);
                        [_entries[ei].token release];
                        [_entries[ei].callback release];
                        _count--;
                        if (ei < _count)
                          _entries[ei] = _entries[_count];
                        break;
                      }
                  }
                pthread_mutex_unlock(&_mutex);

                if (cb)
                  {
                    _GWPMonCallback *wrapper;
                    wrapper = [[_GWPMonCallback alloc] initWithBlock:cb pid:pids[i] token:token];
                    [wrapper performSelectorOnMainThread:@selector(invoke)
                                              withObject:nil
                                           waitUntilDone:NO];
                    [wrapper release];
                    [cb release];
                    [token release];
                  }
              }
          }

        if (!needProbe)
          return;
      }
  }
#endif /* HAVE_PIDFD || HAVE_KQUEUE */

  /* ---- Fallback: periodic kill() polling ---- */
  for (NSUInteger i = 0; i < count; i++)
    {
#if HAVE_PIDFD || HAVE_KQUEUE
      if (fds[i] >= 0)
        continue;
#endif
      int result = kill(pids[i], 0);
      if ((result != 0) && (errno != EPERM))
        {
          id token = nil;
          void (^cb)(pid_t, id) = nil;

          pthread_mutex_lock(&_mutex);
          for (NSUInteger ei = 0; ei < _count; ei++)
            {
              if (_entries[ei].pid == pids[i])
                {
                  token = [_entries[ei].token retain];
                  cb = [_entries[ei].callback retain];
                  if (_entries[ei].fd >= 0) close(_entries[ei].fd);
                  [_entries[ei].token release];
                  [_entries[ei].callback release];
                  _count--;
                  if (ei < _count)
                    _entries[ei] = _entries[_count];
                  break;
                }
            }
          pthread_mutex_unlock(&_mutex);

          if (cb)
            {
              _GWPMonCallback *wrapper;
              wrapper = [[_GWPMonCallback alloc] initWithBlock:cb pid:pids[i] token:token];
              [wrapper performSelectorOnMainThread:@selector(invoke)
                                        withObject:nil
                                     waitUntilDone:NO];
              [wrapper release];
              [cb release];
              [token release];
            }
        }
    }
}

- (BOOL)processOrChildrenAlive:(pid_t)pid
{
  if (pid <= 0)
    return NO;

  /* The process itself is the common case. */
  if (GWPIDAlive(pid))
    return YES;

  /* A dock icon is usually bound to a single PID, but some applications
   * (e.g. launchers or sudo re-exec chains) run as a child of that PID, so
   * also accept a live direct child of it. */
#if defined(__linux__)
  return GWPIDHasLiveChildInProc(pid);
#else
  return GWPIDHasLiveChildInBSD(pid);
#endif
}

/* Returns YES if any live (non-zombie) process of this session (current user,
 * current X display) matches the given app name.
 * Used for the Dock launch bounce when no PID was ever bound (a launch that
 * failed before a process was created, e.g. a missing binary): there is no
 * PID to watch, so fall back to a name scan. */
- (BOOL)processNamedAlive:(NSString *)name
{
  if ([name length] == 0)
    return NO;

#if defined(__linux__)
  DIR *proc = opendir("/proc");
  if (proc == NULL)
    return NO;

  struct dirent *entry;
  BOOL found = NO;
  while ((entry = readdir(proc)) != NULL)
    {
      if (entry->d_name[0] < '0' || entry->d_name[0] > '9')
        continue;

      char commPath[64];
      snprintf(commPath, sizeof(commPath), "/proc/%s/comm", entry->d_name);

      FILE *f = fopen(commPath, "r");
      if (f == NULL)
        continue;

      char comm[64];
      size_t n = fread(comm, 1, sizeof(comm) - 1, f);
      fclose(f);
      if (n == 0)
        continue;
      comm[n] = '\0';

      /* Strip the trailing newline that /proc/<pid>/comm carries. */
      if (n > 0 && comm[n - 1] == '\n')
        comm[n - 1] = '\0';

      /* Skip zombies: an unreaped child must not keep the bounce alive. */
      char statPath[64];
      snprintf(statPath, sizeof(statPath), "/proc/%s/stat", entry->d_name);
      FILE *sf = fopen(statPath, "r");
      if (sf != NULL)
        {
          char sbuf[256];
          size_t sn = fread(sbuf, 1, sizeof(sbuf) - 1, sf);
          fclose(sf);
          if (sn > 0)
            {
              sbuf[sn] = '\0';
              char *closeParen = strrchr(sbuf, ')');
              if (closeParen)
                {
                  char state = '\0';
                  if (sscanf(closeParen + 1, " %c", &state) == 1 && state == 'Z')
                    continue;
                }
            }
        }

      /* The kernel keeps 15 characters of a name in comm.  A same-named
       * process of another user or X display must not keep this session's
       * icon bouncing. */
      if (GWProcessNameMatches([NSString stringWithUTF8String: comm], name, 15)
          && [GWProcessOwnership isProcessInCurrentSession: (pid_t)atoi(entry->d_name)])
        {
          found = YES;
          break;
        }
    }
  closedir(proc);
  return found;
#else
  /* Only this user's processes can belong to this session, so let the kernel
   * filter by uid.  nameLimit is how much of a name the kernel keeps. */
#if defined(__FreeBSD__)
  int mib[4] = {CTL_KERN, KERN_PROC, KERN_PROC_UID, (int)getuid()};
  typedef struct kinfo_proc GWKProc;
  const NSUInteger nameLimit = MAXCOMLEN;
#elif defined(__OpenBSD__)
  int mib[6] = {CTL_KERN, KERN_PROC, KERN_PROC_UID, (int)getuid(),
                sizeof(struct kinfo_proc), 0};
  typedef struct kinfo_proc GWKProc;
  const NSUInteger nameLimit = _MAXCOMLEN - 1;
#elif defined(__NetBSD__)
  int mib[6] = {CTL_KERN, KERN_PROC2, KERN_PROC_UID, (int)getuid(),
                sizeof(struct kinfo_proc2), 0};
  typedef struct kinfo_proc2 GWKProc;
  const NSUInteger nameLimit = MAXCOMLEN;
#endif
  u_int miblen = sizeof(mib) / sizeof(mib[0]);
  size_t len = 0;

  if (sysctl(mib, miblen, NULL, &len, NULL, 0) != 0 || len == 0)
    return NO;
  /* Room for processes started between the two calls. */
  len += len / 8;
  GWKProc *kp = malloc(len);
  if (kp == NULL)
    return NO;
#if !defined(__FreeBSD__)
  mib[5] = (int)(len / sizeof(GWKProc));
#endif
  if (sysctl(mib, miblen, kp, &len, NULL, 0) != 0)
    {
      free(kp);
      return NO;
    }

  BOOL found = NO;
  size_t count = len / sizeof(GWKProc);
  for (size_t i = 0; i < count && found == NO; i++)
    {
#if defined(__FreeBSD__)
      const char *comm = kp[i].ki_comm;
      pid_t pid = kp[i].ki_pid;
      BOOL zombie = (kp[i].ki_stat == SZOMB);
#else
      const char *comm = kp[i].p_comm;
      pid_t pid = kp[i].p_pid;
      BOOL zombie = (kp[i].p_stat == SZOMB);
#endif
      if (zombie == NO
          && GWProcessNameMatches([NSString stringWithUTF8String: comm], name, nameLimit)
          && [GWProcessOwnership isProcessInCurrentSession: pid])
        found = YES;
    }
  free(kp);
  return found;
#endif
}

@end

#else /* _WIN32 */

/* Windows: no pidfd, kqueue or kill(2).  Process exit is detected by polling
 * the process handles from a timer on the main thread; child-process and
 * process-name queries reduce to what OpenProcess can answer. */

#import "GWProcessMonitor.h"
#import "GWWin32Process.h"

#define GW_PMON_POLL_INTERVAL 0.5

@interface _GWPMonEntry : NSObject
{
@public
  pid_t _pid;
  id _token;
  void (^_block)(pid_t, id);
}
@end

@implementation _GWPMonEntry
- (void)dealloc
{
  [_token release];
  [_block release];
  [super dealloc];
}
@end

@interface GWProcessMonitor ()
{
  NSMutableArray *_entries;
  NSTimer *_pollTimer;
}
@end

@implementation GWProcessMonitor

+ (instancetype)sharedMonitor
{
  static GWProcessMonitor *shared = nil;
  if (shared == nil)
    {
      shared = [[self alloc] init];
    }
  return shared;
}

- (instancetype)init
{
  self = [super init];
  if (self)
    {
      _entries = [[NSMutableArray alloc] init];
      _pollTimer = nil;
    }
  return self;
}

- (void)dealloc
{
  [_pollTimer invalidate];
  [_entries release];
  [super dealloc];
}

- (void)addPID:(pid_t)pid
         token:(id)token
      callback:(void (^)(pid_t pid, id token))block
{
  _GWPMonEntry *entry = nil;

  if (pid <= 0 || block == nil)
    return;

  for (_GWPMonEntry *e in _entries)
    {
      if (e->_pid == pid)
        {
          entry = e;
          break;
        }
    }
  if (entry == nil)
    {
      entry = [[_GWPMonEntry alloc] init];
      entry->_pid = pid;
      [_entries addObject: entry];
      [entry release];
    }
  if (entry->_token != token)
    {
      [entry->_token release];
      entry->_token = [token retain];
    }
  if (entry->_block != block)
    {
      [entry->_block release];
      entry->_block = [block copy];
    }

  if (_pollTimer == nil)
    {
      _pollTimer = [NSTimer scheduledTimerWithTimeInterval: GW_PMON_POLL_INTERVAL
                                                    target: self
                                                  selector: @selector(_pollTimerFired:)
                                                  userInfo: nil
                                                   repeats: YES];
    }
}

- (void)removePID:(pid_t)pid
{
  NSUInteger i;

  if (pid <= 0)
    return;

  for (i = 0; i < [_entries count]; i++)
    {
      _GWPMonEntry *e = [_entries objectAtIndex: i];
      if (e->_pid == pid)
        {
          [_entries removeObjectAtIndex: i];
          break;
        }
    }
  if ([_entries count] == 0 && _pollTimer != nil)
    {
      [_pollTimer invalidate];
      _pollTimer = nil;
    }
}

- (void)_pollTimerFired:(NSTimer *)timer
{
  NSArray *snapshot = [[_entries copy] autorelease];

  for (_GWPMonEntry *e in snapshot)
    {
      if (GWWin32ProcessIsAlive(e->_pid) == NO)
        {
          pid_t pid = e->_pid;
          id token = [[e->_token retain] autorelease];
          void (^cb)(pid_t, id) = [[e->_block retain] autorelease];

          [self removePID: pid];
          if (cb)
            {
              cb(pid, token);
            }
        }
    }
}

- (BOOL)processOrChildrenAlive:(pid_t)pid
{
  /* Child processes are not tracked on Windows. */
  return GWWin32ProcessIsAlive(pid);
}

- (BOOL)processNamedAlive:(NSString *)name
{
  /* No process-name scan on Windows. */
  (void)name;
  return NO;
}

@end

#endif /* _WIN32 */

BOOL
GWProcessNameMatches(NSString *processName, NSString *appName, NSUInteger nameLimit)
{
  NSUInteger length = [processName length];

  if (length == 0 || [appName length] < length)
    {
      return NO;
    }
  if (length < nameLimit && [appName length] != length)
    {
      return NO;
    }
  return [appName compare: processName
                  options: NSCaseInsensitiveSearch
                    range: NSMakeRange(0, length)] == NSOrderedSame;
}
