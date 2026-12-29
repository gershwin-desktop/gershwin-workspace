/*
 *  gw-unmount.m: CLI wrapper around the system umount/eject command.
 *
 *  Posts a distributed notification to the Workspace app so the
 *  "Volume Removed Unexpectedly" dialog is suppressed, then
 *  executes the real umount(8) / eject(1) with the same arguments.
 *
 *  This program is free software; you can redistribute it and/or modify
 *  it under the terms of the GNU General Public License as published by
 *  the Free Software Foundation; either version 2 of the License, or
 *  (at your option) any later version.
 *
 *  This program is distributed in the hope that it will be useful,
 *  but WITHOUT ANY WARRANTY; without even the implied warranty of
 *  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *  GNU General Public License for more details.
 *
 *  You should have received a copy of the GNU General Public License
 *  along with this program; if not, write to the Free Software
 *  Foundation, Inc., 31 Milk Street #960789 Boston, MA 02196 USA.
 */

#import <Foundation/Foundation.h>
#include <string.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

#if defined(__FreeBSD__) || defined(__OpenBSD__) || defined(__NetBSD__)
#  include <sys/param.h>
#  include <sys/mount.h>
#if defined(__NetBSD__)
/* NetBSD replaced statfs with statvfs: getmntinfo() fills struct statvfs,
 * which has the same f_mntonname, f_mntfromname and f_fstypename. */
#include <sys/statvfs.h>
#define statfs statvfs
#endif
#endif

#include "GWUmountFlag.h"
#include "GWUmountMountPoint.h"

/* Resolve our own executable's absolute path from argv[0] and PATH. */
static NSString *resolveOwnPath(const char *argv0, NSArray *pathDirs)
{
  NSString *selfPath = nil;
  NSFileManager *fm = [NSFileManager defaultManager];

  if (argv0[0] == '/') {
    selfPath = [NSString stringWithCString: argv0 encoding: NSUTF8StringEncoding];
  } else if (strchr(argv0, '/') != NULL) {
    char *resolved = realpath(argv0, NULL);
    if (resolved) {
      selfPath = [NSString stringWithCString: resolved encoding: NSUTF8StringEncoding];
      free(resolved);
    }
  }

  if (!selfPath) {
    NSString *name = [NSString stringWithCString: argv0 encoding: NSUTF8StringEncoding];
    for (NSString *dir in pathDirs) {
      NSString *candidate = [dir stringByAppendingPathComponent: name];
      if ([fm isExecutableFileAtPath: candidate]) {
        selfPath = candidate;
        break;
      }
    }
  }

  return selfPath;
}

static NSSet *gershwinToolDirs(void)
{
  static NSSet *dirs = nil;
  static int once = 0;
  if (!once) {
    once = 1;
    dirs = [[NSSet alloc] initWithObjects:
      @"/System/Library/Tools", @"/Local/Library/Tools", nil];
  }
  return dirs;
}

/* Find the real system command on PATH.  Skips any candidate that is
 * the SAME FILE as ourselves or that lives in a Gershwin tool dir. */
static NSString *findRealCommand(NSString *cmdName, NSArray *pathDirs,
                                 struct stat *selfStat)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSSet *skipDirs = gershwinToolDirs();

  for (NSString *dir in pathDirs) {
    NSString *candidate = [dir stringByAppendingPathComponent: cmdName];
    if (![fm isExecutableFileAtPath: candidate]) continue;

    if ([skipDirs containsObject: dir]) continue;

    if (selfStat) {
      struct stat candStat;
      if (stat([candidate fileSystemRepresentation], &candStat) == 0) {
        if (candStat.st_dev == selfStat->st_dev
            && candStat.st_ino == selfStat->st_ino) {
          continue;
        }
      }
    }

    return candidate;
  }

  return nil;
}

/* Standard fallback paths for umount/eject. */
static NSString *findSystemTool(NSString *name)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSArray *paths = @[
    @"/bin", @"/usr/bin", @"/sbin", @"/usr/sbin", @"/usr/local/bin"
  ];
  for (NSString *dir in paths) {
    NSString *candidate = [dir stringByAppendingPathComponent: name];
    if ([fm isExecutableFileAtPath: candidate])
      return candidate;
  }
  return nil;
}

int main(int argc, char **argv, char **env)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  /* Determine which command we were invoked as */
  NSString *cmdName = nil;
  if (argv[0]) {
    const char *slash = strrchr(argv[0], '/');
    cmdName = [NSString stringWithCString: (slash ? slash + 1 : argv[0])
                                 encoding: NSUTF8StringEncoding];
  }
  if (!cmdName || [cmdName length] == 0)
    cmdName = @"umount";

  BOOL isEject = [cmdName isEqualToString: @"eject"];

  /* Parse PATH */
  const char *pathCStr = getenv("PATH");
  NSString *pathStr = (pathCStr != NULL)
    ? [NSString stringWithCString: pathCStr encoding: NSUTF8StringEncoding]
    : @"/bin:/usr/bin:/sbin:/usr/sbin:/usr/local/bin";
  NSArray *pathDirs = [pathStr componentsSeparatedByString: @":"];
  /* Strip trailing slashes from PATH entries */
  NSMutableArray *trimmed = [NSMutableArray arrayWithCapacity: [pathDirs count]];
  for (NSString *d in pathDirs) {
    while ([d hasSuffix: @"/"] && [d length] > 1) {
      d = [d substringToIndex: [d length] - 1];
    }
    [trimmed addObject: d];
  }
  pathDirs = trimmed;

  /* Resolve our own path and stat ourselves */
  NSString *selfPath = (argv[0] != NULL) ? resolveOwnPath(argv[0], pathDirs) : nil;
  struct stat selfStat;
  BOOL haveSelfStat = (selfPath
                       && stat([selfPath fileSystemRepresentation], &selfStat) == 0);

  /* Find the real system command */
  NSString *realCmd = findRealCommand(cmdName, pathDirs,
                                       haveSelfStat ? &selfStat : NULL);
  if (!realCmd)
    realCmd = findSystemTool(cmdName);

  if (!realCmd) {
    fprintf(stderr, "%s: command not found\n", [cmdName UTF8String]);
    [pool release];
    return 127;
  }

  /* Extract the target from argv */
  NSString *target = nil;
  BOOL skipNext = NO;
  for (int i = 1; i < argc; i++) {
    if (skipNext) {
      skipNext = NO;
      continue;
    }
    if (argv[i][0] != '-') {
      target = [NSString stringWithCString: argv[i]
                                   encoding: NSUTF8StringEncoding];
      break;
    }
    /* Options that consume the next argument (umount) */
    if (strcmp(argv[i], "-t") == 0 || strcmp(argv[i], "-O") == 0) {
      skipNext = YES;
    }
  }

  /* Normalize target: strip trailing slashes */
  while (target && [target hasSuffix: @"/"] && [target length] > 1) {
    target = [target substringToIndex: [target length] - 1];
  }

  /* Skip notifications for umount -a (unmount all) */
  BOOL unmountAll = NO;
  if (!isEject) {
    for (int i = 1; i < argc; i++) {
      if (strcmp(argv[i], "-a") == 0) {
        unmountAll = YES;
        break;
      }
    }
  }

  /* Resolve device paths to mount points */
  if (target && [target hasPrefix: @"/dev/"] && !unmountAll)
    {
#if defined(__FreeBSD__) || defined(__OpenBSD__) || defined(__NetBSD__)
      struct statfs *mntbuf;
      int count = getmntinfo(&mntbuf, MNT_NOWAIT);
      for (int i = 0; i < count; i++)
        {
          NSString *device = [NSString stringWithUTF8String: mntbuf[i].f_mntfromname];
          if ([device isEqualToString: target])
            {
              target = [NSString stringWithUTF8String: mntbuf[i].f_mntonname];
              break;
            }
        }
#else
      NSString *procContent = [NSString stringWithContentsOfFile: @"/proc/mounts"
                                                        encoding: NSUTF8StringEncoding
                                                           error: NULL];
      if (procContent)
        {
          NSArray *lines = [procContent componentsSeparatedByString: @"\n"];
          for (NSString *line in lines)
            {
              if ([line length] == 0) continue;
              NSArray *parts = [line componentsSeparatedByString: @" "];
              if ([parts count] >= 2)
                {
                  NSString *device = [parts objectAtIndex: 0];
                  if ([device isEqualToString: target])
                    {
                      target = [parts objectAtIndex: 1];
                      break;
                    }
                }
            }
        }
#endif
    }

  /* Tell Workspace this unmount/eject is coming */
  if (target && !unmountAll)
    {
      NS_DURING
        {
          NSDistributedNotificationCenter *dnc;
          dnc = [NSDistributedNotificationCenter defaultCenter];
          NSDictionary *info = [NSDictionary dictionaryWithObject: target
                                                           forKey: @"GWUnmountPath"];
          [dnc postNotificationName: @"GWWorkspaceWillUnmountNotification"
                             object: nil
                           userInfo: info
                 deliverImmediately: YES];
        }
      NS_HANDLER
        {
          fprintf(stderr, "%s: distributed notification failed: %s\n",
                  [cmdName UTF8String],
                  [[localException reason] UTF8String]);
        }
      NS_ENDHANDLER
    }

  /* Write flag file as backup (survives user/root boundary).  It is
   * written as the invoking user and never through a link; when that is
   * refused, the unmount still goes ahead, only the alert may show. */
  BOOL wasMountPoint = NO;
  if (target && !unmountAll) {
    if (GWUmountFlagRecord(GWUmountFlagPath, [target fileSystemRepresentation])
        == GWUmountFlagRefused) {
      fprintf(stderr, "%s: not writing %s: it is not a file of the invoking user\n",
              [cmdName UTF8String], GWUmountFlagPath);
    }
    wasMountPoint = GWUmountIsListedMountPoint([target fileSystemRepresentation]);
  }

  /* Build the argument list for the real command */
  const char **realArgv = malloc((argc + 1) * sizeof(char *));
  realArgv[0] = [realCmd fileSystemRepresentation];
  for (int i = 1; i < argc; i++) {
    realArgv[i] = argv[i];
  }
  realArgv[argc] = NULL;

  /* Fork so we can do post-unmount cleanup (remove empty mountpoint) */
  pid_t pid = fork();
  if (pid == 0) {
    execve([realCmd fileSystemRepresentation],
           (char *const *)realArgv, env);
    _exit(127);
  } else if (pid > 0) {
    int status;
    waitpid(pid, &status, 0);
    int exitCode = WIFEXITED(status) ? WEXITSTATUS(status) : 1;

    /* Only the directory this run unmounted, and only once nothing is
     * mounted there any more; see GWUmountMountPoint.h. */
    if (exitCode == 0 && target && !unmountAll && wasMountPoint
        && !GWUmountIsListedMountPoint([target fileSystemRepresentation])) {
      GWUmountRemoveMountPointDirectory([target fileSystemRepresentation]);
    }

    free(realArgv);
    [pool release];
    return exitCode;
  } else {
    fprintf(stderr, "%s: fork failed: %s\n", [cmdName UTF8String], strerror(errno));
    free(realArgv);
    [pool release];
    return 1;
  }
}
