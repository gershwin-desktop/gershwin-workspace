/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-PLAT-507: the process table through one adapter per system: procfs
 * on Linux, sysctl on FreeBSD and OpenBSD (whose records differ), nothing
 * elsewhere (Windows assumes one session and tracks no children). */

#import "GWApplicationWindows.h"

#if defined(__FreeBSD__) || defined(__DragonFly__)
#include <sys/param.h>
#include <sys/sysctl.h>
#include <sys/user.h>
#elif defined(__OpenBSD__)
#include <sys/param.h>
#include <sys/proc.h>
#include <sys/sysctl.h>
#endif
#include <errno.h>
#include <signal.h>
#if defined(_WIN32)
#include <windows.h>
#endif
#include <stdlib.h>

@implementation GWProcessTree {
  NSDictionary *_parents; /* pid -> parent pid */
}

- (instancetype)initWithParents:(NSDictionary *)parents
{
  self = [super init];
  if (self != nil) {
    _parents = [parents copy];
  }
  return self;
}

#if defined(__linux__)
/* The fields of /proc/<pid>/stat after the command name, starting with the
 * state; nil when the process is gone. */
static NSArray *statFields(int pid)
{
  NSString *stat = [NSString stringWithContentsOfFile:[NSString stringWithFormat:@"/proc/%d/stat", pid]
                                             encoding:NSISOLatin1StringEncoding
                                                error:NULL];
  /* The command name in parentheses may hold spaces and parentheses, so
   * the fields start after the last closing one. */
  NSRange close = [stat rangeOfString:@")" options:NSBackwardsSearch];
  NSArray *fields;

  if (close.location == NSNotFound) {
    return nil;
  }
  fields = [[stat substringFromIndex:NSMaxRange(close)]
      componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
  return [fields filteredArrayUsingPredicate:[NSPredicate predicateWithFormat:@"length > 0"]];
}

static NSDictionary *readParents(void)
{
  NSMutableDictionary *parents = [NSMutableDictionary dictionary];
  NSArray *entries = [[NSFileManager defaultManager] contentsOfDirectoryAtPath:@"/proc" error:NULL];

  for (NSString *entry in entries) {
    int pid = [entry intValue];
    NSArray *fields = pid > 0 ? statFields(pid) : nil;

    /* No record: gone meanwhile, not an error. */
    if ([fields count] >= 2) {
      [parents setObject:@([[fields objectAtIndex:1] intValue]) forKey:@(pid)];
    }
  }
  return parents;
}

static BOOL isZombie(int pid)
{
  NSArray *fields = statFields(pid);
  return [fields count] >= 1 && [[fields objectAtIndex:0] isEqualToString:@"Z"];
}
#elif defined(__FreeBSD__) || defined(__DragonFly__) || defined(__OpenBSD__)
/* Beyond this a growing table is a kernel that misreports its size. */
static const size_t tableSizeLimit = 4 * 1024 * 1024;

static NSDictionary *readParents(void)
{
  NSMutableDictionary *parents = [NSMutableDictionary dictionary];
  size_t size = 0, used, i;
  void *buffer = NULL;
#if defined(__OpenBSD__)
  /* OpenBSD takes the record size and count in the name itself. */
  int mib[6] = { CTL_KERN, KERN_PROC, KERN_PROC_ALL, 0, sizeof(struct kinfo_proc), 0 };
  u_int mibLength = 6;
#else
  int mib[4] = { CTL_KERN, KERN_PROC, KERN_PROC_PROC, 0 };
  u_int mibLength = 4;
#endif

  if (sysctl(mib, mibLength, NULL, &size, NULL, 0) != 0) {
    return parents;
  }
  for (;;) {
    size += size / 8 + 4096; /* the table grows between the two calls */
    if (size > tableSizeLimit) {
      return parents;
    }
    buffer = realloc(buffer, size);
    if (buffer == NULL) {
      return parents;
    }
    used = size;
#if defined(__OpenBSD__)
    mib[5] = (int)(size / sizeof(struct kinfo_proc));
#endif
    if (sysctl(mib, mibLength, buffer, &used, NULL, 0) == 0) {
      break;
    }
    if (errno != ENOMEM) {
      free(buffer);
      return parents;
    }
  }
  for (i = 0; i + sizeof(struct kinfo_proc) <= used; i += sizeof(struct kinfo_proc)) {
    struct kinfo_proc *record = (struct kinfo_proc *)((char *)buffer + i);
#if defined(__OpenBSD__)
    [parents setObject:@(record->p_ppid) forKey:@(record->p_pid)];
#else
    [parents setObject:@(record->ki_ppid) forKey:@(record->ki_pid)];
#endif
  }
  free(buffer);
  return parents;
}

static BOOL isZombie(int pid)
{
#if defined(__OpenBSD__)
  struct kinfo_proc record;
  int mib[6] = { CTL_KERN, KERN_PROC, KERN_PROC_PID, pid, sizeof(record), 1 };
#else
  struct kinfo_proc record;
  int mib[4] = { CTL_KERN, KERN_PROC, KERN_PROC_PID, pid };
#endif
  size_t size = sizeof(record);

  if (sysctl(mib, sizeof(mib) / sizeof(mib[0]), &record, &size, NULL, 0) != 0 || size == 0) {
    return NO;
  }
#if defined(__OpenBSD__)
  return (record.p_psflags & PS_ZOMBIE) != 0;
#else
  return record.ki_stat == SZOMB;
#endif
}
#else
static NSDictionary *readParents(void)
{
  return @{};
}
#if !defined(_WIN32)
static BOOL isZombie(int pid)
{
  return NO;
}
#endif
#endif

+ (BOOL)processIsRunning:(int)pid
{
  if (pid <= 0) {
    return NO;
  }
#if defined(_WIN32)
  HANDLE process = OpenProcess(SYNCHRONIZE, FALSE, (DWORD)pid);
  BOOL running = process != NULL && WaitForSingleObject(process, 0) == WAIT_TIMEOUT;
  if (process != NULL) {
    CloseHandle(process);
  }
  return running;
#else
  /* EPERM: the process exists but belongs to another user.  A zombie has
   * ended and only waits to be reaped, so it runs nothing (Q-B-0048). */
  return (kill(pid, 0) == 0 || errno != ESRCH) && !isZombie(pid);
#endif
}

+ (GWProcessTree *)currentTree
{
  return [[GWProcessTree alloc] initWithParents:readParents()];
}

- (int)parentOfPid:(int)pid
{
  return [[_parents objectForKey:@(pid)] intValue];
}

- (NSSet *)processesStartedBy:(int)pid
{
  NSMutableDictionary *children = [NSMutableDictionary dictionary];
  NSMutableSet *found = [NSMutableSet setWithObject:@(pid)];
  NSMutableArray *queue = [NSMutableArray arrayWithObject:@(pid)];

  [_parents enumerateKeysAndObjectsUsingBlock:^(id child, id parent, BOOL *stop) {
    NSMutableArray *list = [children objectForKey:parent];
    if (list == nil) {
      list = [NSMutableArray array];
      [children setObject:list forKey:parent];
    }
    [list addObject:child];
  }];
  while ([queue count] > 0) {
    NSNumber *next = [queue lastObject];
    [queue removeLastObject];
    for (NSNumber *child in [children objectForKey:next]) {
      /* The set guards against a cycle in a table read mid-change. */
      if (![found containsObject:child]) {
        [found addObject:child];
        [queue addObject:child];
      }
    }
  }
  return found;
}

@end
