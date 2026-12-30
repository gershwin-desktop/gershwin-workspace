/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

/* Before a busy volume is forced, the people who use it are shown: the
 * processes with a file open on it or a working directory in it. Only
 * those the person agreed to end are sent SIGKILL, and Workspace never
 * ends itself. */

#import <Foundation/Foundation.h>

#import "Testing.h"

#include <fcntl.h>
#include <signal.h>
#include <stdlib.h>
#include <sys/types.h>
#include <sys/wait.h>
#include <unistd.h>

#import "GWVolumeHolders.h"

static NSString *makeScratchDirectory(void)
{
  char template[] = "/tmp/gwvolumeholders-XXXXXX";
  char *dir = mkdtemp(template);

  return dir ? [NSString stringWithUTF8String:dir] : nil;
}

static BOOL listsPID(NSArray *holders, pid_t pid)
{
  for (NSDictionary *holder in holders) {
    if ([[holder objectForKey:@"pid"] intValue] == (int)pid) {
      return YES;
    }
  }
  return NO;
}

/* The entry of pid alone.  The BSDs' fstat answers for the whole file
 * system a path is on, and the scratch directory is no volume of its own:
 * ending every holder listed there would end the session that runs the
 * tests. */
static NSArray *holderWithPID(NSArray *holders, pid_t pid)
{
  for (NSDictionary *holder in holders) {
    if ([[holder objectForKey:@"pid"] intValue] == (int)pid) {
      return [NSArray arrayWithObject:holder];
    }
  }
  return [NSArray array];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *dir = makeScratchDirectory();
  NSArray *holders;
  int fd;

  START_SET("a process with a file open on the volume is listed")
  PASS(dir != nil, "a scratch directory is made");
  fd = open([[dir stringByAppendingPathComponent:@"open.txt"] fileSystemRepresentation],
            O_RDWR | O_CREAT, 0600);
  PASS(fd >= 0, "a file is opened on the scratch volume");
  holders = [GWVolumeHolders processesUsingPath:dir];
  PASS(listsPID(holders, getpid()), "this process, which holds the file, is listed");
  close(fd);
#if defined(__linux__)
  /* Only /proc tells a directory from the file system it is on. */
  holders = [GWVolumeHolders processesUsingPath:dir];
  PASS(!listsPID(holders, getpid()), "once the file is closed, it is no longer listed");
#endif
  END_SET("a process with a file open on the volume is listed")

  START_SET("paths outside the volume are not listed")
  holders = [GWVolumeHolders processesUsingPath:@"/nonexistent-gwvolumeholders-path"];
  PASS([holders count] == 0, "a path nothing uses has no holders");
#if defined(__linux__)
  holders = [GWVolumeHolders processesUsingPath:dir];
  PASS(!listsPID(holders, 1), "init is never listed for a scratch directory");
#endif
  END_SET("paths outside the volume are not listed")

  START_SET("a child with its working directory on the volume is listed and can be ended")
  pid_t child = fork();
  if (child == 0) {
    if (chdir([dir fileSystemRepresentation]) != 0) {
      _exit(1);
    }
    pause();
    _exit(0);
  }
  PASS(child > 0, "a child is forked");
  sleep(1);
  holders = [GWVolumeHolders processesUsingPath:dir];
  PASS(listsPID(holders, child), "the child with its working directory there is listed");
  PASS([GWVolumeHolders quitProcesses:holderWithPID(holders, child)], "the holder is ended");
  int status = 0;
  pid_t reaped = waitpid(child, &status, 0);
  PASS(reaped == child && WIFSIGNALED(status) && WTERMSIG(status) == SIGKILL,
       "the child was ended with SIGKILL");
  END_SET("a child with its working directory on the volume is listed and can be ended")

  START_SET("fstat output from FreeBSD and OpenBSD names each holder once")
  NSString *sample = @"USER     CMD          PID   FD MOUNT      INUM MODE         SZ|DV R/W\n"
                     @"admin    sleep       4242 wd   /media/usb     2 drwxr-xr-x     512 r\n"
                     @"admin    tail        5151    3 /media/usb    17 -rw-r--r--    1024 r\n"
                     @"admin    tail        5151    4 /media/usb    18 -rw-r--r--    1024 r\n";
  holders = [GWVolumeHolders processesInFstatOutput:sample];
  PASS([holders count] == 2, "the header and the repeated tail line leave two holders");
  PASS(listsPID(holders, 4242) && listsPID(holders, 5151),
       "the holders are the pids in the second column");
  PASS([[[holders objectAtIndex:0] objectForKey:@"name"] isEqualToString:@"sleep"],
       "the command name is kept");
  PASS([[GWVolumeHolders processesInFstatOutput:@""] count] == 0,
       "empty output has no holders");
  PASS([[GWVolumeHolders processesInFstatOutput:@"no such file or directory\n"] count] == 0,
       "a line without a pid is ignored");
  END_SET("fstat output from FreeBSD and OpenBSD names each holder once")

  START_SET("this process is never ended")
  NSArray *selfOnly = [NSArray arrayWithObject:
    [NSDictionary dictionaryWithObjectsAndKeys:
      [NSNumber numberWithInt:(int)getpid()], @"pid", @"self", @"name", nil]];
  PASS([GWVolumeHolders quitProcesses:selfOnly] == NO, "asking to end Workspace itself is refused");
  END_SET("this process is never ended")

  [arp release];
  return 0;
}
