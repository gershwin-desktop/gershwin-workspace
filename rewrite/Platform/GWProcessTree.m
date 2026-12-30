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
#elif defined(__OpenBSD__) || defined(__NetBSD__)
#include <sys/param.h>
#include <sys/proc.h>
#include <sys/sysctl.h>
#endif
#if defined(__NetBSD__)
/* NetBSD's record of this shape is kinfo_proc2, read through KERN_PROC2;
 * its fields have OpenBSD's names. */
#define GW_KINFO_PROC struct kinfo_proc2
#define GW_KERN_PROC KERN_PROC2
#else
#define GW_KINFO_PROC struct kinfo_proc
#define GW_KERN_PROC KERN_PROC
#endif
#include <errno.h>
#include <signal.h>
#if defined(_WIN32)
#include <windows.h>
#endif
#include <stdlib.h>
#include <string.h>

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

static NSDictionary *readNames(int uid)
{
  NSMutableDictionary *names = [NSMutableDictionary dictionary];
  NSFileManager *files = [NSFileManager defaultManager];

  for (NSString *entry in [files contentsOfDirectoryAtPath:@"/proc" error:NULL]) {
    int pid = [entry intValue];
    NSString *folder = [@"/proc" stringByAppendingPathComponent:entry];
    NSString *name =
        pid > 0 ? [NSString stringWithContentsOfFile:[folder stringByAppendingPathComponent:@"comm"]
                                            encoding:NSISOLatin1StringEncoding
                                               error:NULL]
                : nil;

    if ([name length] > 0 && (uid < 0 || [[[files attributesOfItemAtPath:folder error:NULL]
                                             objectForKey:NSFileOwnerAccountID] intValue] == uid)) {
      [names setObject:[name stringByTrimmingCharactersInSet:[NSCharacterSet newlineCharacterSet]]
                forKey:@(pid)];
    }
  }
  return names;
}

static BOOL isZombie(int pid)
{
  NSArray *fields = statFields(pid);
  return [fields count] >= 1 && [[fields objectAtIndex:0] isEqualToString:@"Z"];
}
#elif defined(__FreeBSD__) || defined(__DragonFly__) || defined(__OpenBSD__) || defined(__NetBSD__)
/* Beyond this a growing table is a kernel that misreports its size. */
static const size_t tableSizeLimit = 4 * 1024 * 1024;

/* The process table as a malloc'd array of records, or NULL. */
static void *readTable(size_t *used)
{
  size_t size = 0;
  void *buffer = NULL;
#if defined(__OpenBSD__) || defined(__NetBSD__)
  /* OpenBSD and NetBSD take the record size and count in the name itself. */
  int mib[6] = { CTL_KERN, GW_KERN_PROC, KERN_PROC_ALL, 0, sizeof(GW_KINFO_PROC), 0 };
  u_int mibLength = 6;
#else
  int mib[4] = { CTL_KERN, KERN_PROC, KERN_PROC_PROC, 0 };
  u_int mibLength = 4;
#endif

  if (sysctl(mib, mibLength, NULL, &size, NULL, 0) != 0) {
    return NULL;
  }
  for (;;) {
    size += size / 8 + 4096; /* the table grows between the two calls */
    if (size > tableSizeLimit) {
      free(buffer);
      return NULL;
    }
    buffer = realloc(buffer, size);
    if (buffer == NULL) {
      return NULL;
    }
    *used = size;
#if defined(__OpenBSD__) || defined(__NetBSD__)
    mib[5] = (int)(size / sizeof(GW_KINFO_PROC));
#endif
    if (sysctl(mib, mibLength, buffer, used, NULL, 0) == 0) {
      return buffer;
    }
    if (errno != ENOMEM) {
      free(buffer);
      return NULL;
    }
  }
}

static NSDictionary *readParents(void)
{
  NSMutableDictionary *parents = [NSMutableDictionary dictionary];
  size_t used = 0, i;
  void *buffer = readTable(&used);

  for (i = 0; buffer != NULL && i + sizeof(GW_KINFO_PROC) <= used;
       i += sizeof(GW_KINFO_PROC)) {
    GW_KINFO_PROC *record = (GW_KINFO_PROC *)((char *)buffer + i);
#if defined(__OpenBSD__) || defined(__NetBSD__)
    [parents setObject:@(record->p_ppid) forKey:@(record->p_pid)];
#else
    [parents setObject:@(record->ki_ppid) forKey:@(record->ki_pid)];
#endif
  }
  free(buffer);
  return parents;
}

static NSDictionary *readNames(int uid)
{
  NSMutableDictionary *names = [NSMutableDictionary dictionary];
  size_t used = 0, i;
  void *buffer = readTable(&used);

  for (i = 0; buffer != NULL && i + sizeof(GW_KINFO_PROC) <= used;
       i += sizeof(GW_KINFO_PROC)) {
    GW_KINFO_PROC *record = (GW_KINFO_PROC *)((char *)buffer + i);
#if defined(__OpenBSD__) || defined(__NetBSD__)
    if (uid < 0 || record->p_uid == (uid_t)uid) {
      /* Latin-1 takes any bytes, so a name that is not UTF-8 is never nil. */
      NSString *name = [NSString stringWithCString:record->p_comm
                                          encoding:NSISOLatin1StringEncoding];
#if defined(__NetBSD__)
      /* NetBSD keeps more of a name than the 15 characters the callers
       * compare (Linux's and OpenBSD's limit). */
      if ([name length] > 15) {
        name = [name substringToIndex:15];
      }
#endif
      [names setObject:name forKey:@(record->p_pid)];
    }
#else
    if (uid < 0 || record->ki_uid == (uid_t)uid) {
      /* Latin-1 takes any bytes, so a name that is not UTF-8 is never nil. */
      [names setObject:[NSString stringWithCString:record->ki_comm
                                          encoding:NSISOLatin1StringEncoding]
                forKey:@(record->ki_pid)];
    }
#endif
  }
  free(buffer);
  return names;
}

static BOOL isZombie(int pid)
{
#if defined(__OpenBSD__) || defined(__NetBSD__)
  GW_KINFO_PROC record;
  int mib[6] = { CTL_KERN, GW_KERN_PROC, KERN_PROC_PID, pid, sizeof(record), 1 };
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
#elif defined(__NetBSD__)
  return record.p_realstat == SZOMB;
#else
  return record.ki_stat == SZOMB;
#endif
}
#else
static NSDictionary *readParents(void)
{
  return @{};
}
static NSDictionary *readNames(int uid)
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

+ (NSDictionary *)processNamesOfUser:(int)uid
{
  return readNames(uid);
}

+ (NSString *)executableOfProcess:(int)pid
{
  if (pid <= 0) {
    return nil;
  }
#if defined(__linux__)
  NSString *link = [[NSFileManager defaultManager]
      pathContentOfSymbolicLinkAtPath:[NSString stringWithFormat:@"/proc/%d/exe", pid]];
  /* A program replaced on disk while it runs is named with a suffix. */
  return [link hasSuffix:@" (deleted)"] ? nil : link;
#elif defined(__FreeBSD__) || defined(__DragonFly__) || defined(__NetBSD__)
#if defined(__NetBSD__)
  int mib[4] = { CTL_KERN, KERN_PROC_ARGS, pid, KERN_PROC_PATHNAME };
#else
  int mib[4] = { CTL_KERN, KERN_PROC, KERN_PROC_PATHNAME, pid };
#endif
  char path[PATH_MAX];
  size_t size = sizeof(path);
  if (sysctl(mib, 4, path, &size, NULL, 0) != 0 || size <= 1) {
    return nil;
  }
  return [[NSFileManager defaultManager] stringWithFileSystemRepresentation:path
                                                                     length:strlen(path)];
#else
  /* OpenBSD and Windows keep no program path for a process. */
  return nil;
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
