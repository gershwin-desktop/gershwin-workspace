/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import "GWVolumeHolders.h"
#import "GWToolPath.h"
#import "GWUnmountHelper.h"

#include <stdio.h>
#include <string.h>
#include <sys/types.h>

/* Windows has neither /proc nor fstat, and nothing is forced off there,
 * so no holder is ever named and there is never one to end. */
#ifndef _WIN32
#include <dirent.h>
#include <errno.h>
#include <signal.h>
#include <unistd.h>

/* Reads the target of a /proc link, or nil when the link is gone (the
 * process ended) or cannot be read (another user's process). */
static NSString *linkTarget(NSString *link)
{
  char buf[4096];
  ssize_t n = readlink([link fileSystemRepresentation], buf, sizeof(buf) - 1);

  if (n < 0) {
    return nil;
  }
  buf[n] = '\0';
  return [NSString stringWithUTF8String:buf];
}

/* A file or directory is in the volume when it is the mount point or lies
 * below it; the "/" after the prefix keeps /media/disk2 out of /media/disk. */
static BOOL isInside(NSString *target, NSString *path)
{
  if (target == nil) {
    return NO;
  }
  if ([target isEqualToString:path]) {
    return YES;
  }
  return [target hasPrefix:[path stringByAppendingString:@"/"]];
}

static NSString *processName(pid_t pid)
{
  NSString *file = [NSString stringWithFormat:@"/proc/%d/comm", (int)pid];
  NSString *name = [NSString stringWithContentsOfFile:file encoding:NSUTF8StringEncoding error:NULL];

  return [name stringByTrimmingCharactersInSet:[NSCharacterSet newlineCharacterSet]];
}

/* Whether any open file of the process, or its working directory, is in
 * path. */
static BOOL processUsesPath(pid_t pid, NSString *path)
{
  NSString *procDir = [NSString stringWithFormat:@"/proc/%d", (int)pid];

  if (isInside(linkTarget([procDir stringByAppendingPathComponent:@"cwd"]), path)) {
    return YES;
  }

  NSString *fdDir = [procDir stringByAppendingPathComponent:@"fd"];
  DIR *dir = opendir([fdDir fileSystemRepresentation]);

  if (dir == NULL) {
    return NO;
  }
  struct dirent *entry;
  BOOL found = NO;

  while (!found && (entry = readdir(dir)) != NULL) {
    if (entry->d_name[0] == '.') {
      continue;
    }
    NSString *fd = [fdDir stringByAppendingPathComponent:
      [NSString stringWithUTF8String:entry->d_name]];
    found = isInside(linkTarget(fd), path);
  }
  closedir(dir);
  return found;
}

#endif /* !_WIN32 */

@implementation GWVolumeHolders

/* A pid is a run of digits with nothing after it. */
static BOOL parsePID(NSString *text, int *pid)
{
  const char *utf8 = [text UTF8String];
  char *end = NULL;
  long value;

  if (utf8 == NULL || *utf8 == '\0') {
    return NO;
  }
  value = strtol(utf8, &end, 10);
  if (*end != '\0' || value <= 0) {
    return NO;
  }
  *pid = (int)value;
  return YES;
}

+ (NSArray *)processesInFstatOutput:(NSString *)output
{
  NSMutableArray *holders = [NSMutableArray array];
  NSMutableSet *seen = [NSMutableSet set];
  NSArray *lines = [output componentsSeparatedByString: @"\n"];
  NSUInteger i;

  for (i = 0; i < [lines count]; i++) {
    NSMutableArray *fields = [NSMutableArray array];
    NSArray *parts = [[lines objectAtIndex: i] componentsSeparatedByCharactersInSet:
      [NSCharacterSet whitespaceCharacterSet]];
    NSUInteger j;
    int pid = 0;

    for (j = 0; j < [parts count]; j++) {
      if ([[parts objectAtIndex: j] length] > 0) {
        [fields addObject: [parts objectAtIndex: j]];
      }
    }
    /* USER CMD PID FD ...: the pid is the third column. */
    if ([fields count] < 3 || !parsePID([fields objectAtIndex: 2], &pid)) {
      continue;
    }
    if ([seen containsObject: [NSNumber numberWithInt: pid]]) {
      continue;
    }
    [seen addObject: [NSNumber numberWithInt: pid]];
    [holders addObject: [NSDictionary dictionaryWithObjectsAndKeys:
      [NSNumber numberWithInt: pid], @"pid",
      [fields objectAtIndex: 1], @"name",
      nil]];
  }
  return holders;
}

#if defined(__FreeBSD__) || defined(__OpenBSD__) || defined(__NetBSD__) || defined(__DragonFly__)
/* The BSDs have no /proc that lists every process (FreeBSD's is optional,
 * and an empty one would name no holder), so fstat is asked instead. */
static NSArray *holdersFromFstat(NSString *path)
{
  NSString *fstat = GWPathOfTool(@"fstat");
  NSString *output = nil;

  if (fstat == nil
      || ![GWUnmountHelper runCommand: fstat arguments: @[ @"-f", path ] output: &output]) {
    NSLog(@"GWVolumeHolders: fstat could not list the users of %@", path);
    return [NSArray array];
  }
  return [GWVolumeHolders processesInFstatOutput: output ? output : @""];
}
#endif

#ifdef _WIN32
+ (NSArray *)processesUsingPath:(NSString *)path
{
  return [NSArray array];
}

+ (BOOL)quitProcesses:(NSArray *)holders
{
  return [holders count] == 0;
}
#else
+ (NSArray *)processesUsingPath:(NSString *)path
{
  NSMutableArray *holders = [NSMutableArray array];

  if (path == nil || [path length] == 0) {
    return holders;
  }
#if defined(__FreeBSD__) || defined(__OpenBSD__) || defined(__NetBSD__) || defined(__DragonFly__)
  return holdersFromFstat(path);
#endif
  /* Linux: the holders are read from /proc, which lists every process. */
  DIR *proc = opendir("/proc");
  if (proc == NULL) {
    NSLog(@"GWVolumeHolders: /proc is not available, so the users of %@ are unknown", path);
    return holders;
  }
  struct dirent *entry;

  /* Workspace's own holds are listed too, so the person sees why the
   * volume stays busy; quitProcesses: never ends Workspace itself. */
  while ((entry = readdir(proc)) != NULL) {
    char *end = NULL;
    long value = strtol(entry->d_name, &end, 10);

    if (end == entry->d_name || *end != '\0' || value <= 0) {
      continue;
    }
    pid_t pid = (pid_t)value;
    if (processUsesPath(pid, path)) {
      NSString *name = processName(pid);
      [holders addObject:[NSDictionary dictionaryWithObjectsAndKeys:
        [NSNumber numberWithInt:(int)pid], @"pid",
        name ? name : @"", @"name",
        nil]];
    }
  }
  closedir(proc);
  return holders;
}

+ (BOOL)quitProcesses:(NSArray *)holders
{
  BOOL allEnded = YES;
  pid_t own = getpid();

  for (NSDictionary *holder in holders) {
    pid_t pid = (pid_t)[[holder objectForKey:@"pid"] intValue];

    if (pid == own) {
      allEnded = NO;
      continue;
    }
    if (kill(pid, SIGKILL) != 0 && errno != ESRCH) {
      allEnded = NO;
    }
  }
  return allEnded;
}
#endif /* _WIN32 */

@end
