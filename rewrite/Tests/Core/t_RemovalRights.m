/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Who may remove an item and the bound of the permission scan (Q-A-0141),
 * and the clock copy speed is measured on (Q-A-0093). */

#import "GWAdministrator.h"
#import "GWFileCopier.h"
#import "GWTrash.h"
#import "OpsTestSupport.h"
#import "Testing.h"
#include <pwd.h>
#include <sys/wait.h>
#include <unistd.h>

static GWOperationRequest *DeleteOf(NSString *folder, NSString *name)
{
  return [GWOperationRequest requestWithKind:GWOperationKindDelete
                                      source:folder
                                 destination:nil
                                       names:@[ name ]];
}

/* Runs as the unprivileged user in a child of its own, because root may
 * change everything and so never needs an administrator.  The exit status
 * is the checks that failed, one bit each. */
static int ChildChecks(NSString *base)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  int failed = 0;
  GWTrash *trash = [[[GWTrash alloc] initWithPath:P(base, @"Trash")] autorelease];
  NSString *sticky = P(base, @"sticky");
  WriteText(P(sticky, @"mine"), @"mine");

  if (![GWPathNeedingAdministrator(DeleteOf(sticky, @"theirs"), trash)
          isEqual:P(sticky, @"theirs")]) {
    failed |= 1;
  }
  if (GWPathNeedingAdministrator(DeleteOf(sticky, @"mine"), trash) != nil) {
    failed |= 2;
  }
  /* A locked folder close to the top is found; one deeper than the scan
   * looks is assumed to be like what it saw, so nobody is asked. */
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *near = P(base, @"near");
  NSString *deep = P(base, @"deep");
  [fm createDirectoryAtPath:P(near, @"a/b")
      withIntermediateDirectories:YES
                       attributes:nil
                            error:NULL];
  chmod([P(near, @"a/b") fileSystemRepresentation], 0555);
  NSString *path = P(deep, @"top");
  for (int i = 0; i < 40; i++) {
    path = P(path, @"d");
  }
  [fm createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:NULL];
  chmod([path fileSystemRepresentation], 0555);
  if (![GWPathNeedingAdministrator(DeleteOf(near, @"a"), trash) isEqual:P(near, @"a/b")]) {
    failed |= 4;
  }
  if (GWPathNeedingAdministrator(DeleteOf(deep, @"top"), trash) != nil) {
    failed |= 8;
  }
  chmod([path fileSystemRepresentation], 0755);
  chmod([P(near, @"a/b") fileSystemRepresentation], 0755);
  [pool release];
  return failed;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Q-A-0093 copy speed is measured on a monotonic clock")
  double first = GWMonotonicNow();
  usleep(20000);
  double second = GWMonotonicNow();
  PASS(second > first, "the clock advances");
  PASS(second - first >= 0.015 && second - first < 5, "by about what passed");
  END_SET("Q-A-0093 copy speed is measured on a monotonic clock")

  START_SET("Q-A-0141 removal needs a writable folder and, in a sticky one, ownership")
  /* Not the temporary folder of the user, which may be closed to others. */
  char pattern[] = "/tmp/gwremoval-XXXXXX";
  NSString *base = [NSString stringWithUTF8String:mkdtemp(pattern)];
  chmod([base fileSystemRepresentation], 0777);
  NSString *sticky = P(base, @"sticky");
  MakeFolder(base, @"sticky");
  MakeFolder(base, @"near");
  MakeFolder(base, @"deep");
  WriteText(P(sticky, @"theirs"), @"theirs");
  if (getuid() == 0) {
    /* getpwnam reuses one buffer, so the ids are copied out. */
    struct passwd *entry = getpwnam("nobody");
    uid_t nobodyUser = entry != NULL ? entry->pw_uid : 65534;
    gid_t nobodyGroup = entry != NULL ? entry->pw_gid : 65534;
    entry = getpwnam("daemon");
    uid_t otherUser = entry != NULL ? entry->pw_uid : 1;
    gid_t otherGroup = entry != NULL ? entry->pw_gid : 1;
    chown([sticky fileSystemRepresentation], otherUser, otherGroup);
    chown([P(sticky, @"theirs") fileSystemRepresentation], otherUser, otherGroup);
    chmod([sticky fileSystemRepresentation], 01777);
    chown([P(base, @"near") fileSystemRepresentation], nobodyUser, nobodyGroup);
    chown([P(base, @"deep") fileSystemRepresentation], nobodyUser, nobodyGroup);
    fflush(NULL);
    pid_t child = fork();
    if (child == 0) {
      if (setgid(nobodyGroup) != 0 || setuid(nobodyUser) != 0) {
        _exit(255);
      }
      _exit(ChildChecks(base));
    }
    int status = 0;
    waitpid(child, &status, 0);
    int code = WIFEXITED(status) ? WEXITSTATUS(status) : 255;
    PASS(!(code & 1), "another user's item in a sticky folder needs an administrator");
    PASS(!(code & 2), "the user's own item in it does not");
    PASS(!(code & 4), "a delete finds a locked folder inside a tree");
    PASS(!(code & 8), "but looks only so deep, and then asks nobody");
    PASS(code != 255, "the unprivileged check ran");
  }
  else {
    chmod([sticky fileSystemRepresentation], 01777);
    GWTrash *trash = [[[GWTrash alloc] initWithPath:P(base, @"Trash")] autorelease];
    PASS(GWPathNeedingAdministrator(DeleteOf(sticky, @"theirs"), trash) == nil,
         "the owner of a sticky folder may take anything out of it");
  }
  chmod([sticky fileSystemRepresentation], 0777);
  RemoveFolder(base);
  END_SET("Q-A-0141 removal needs a writable folder and, in a sticky one, ownership")

  [pool release];
  return 0;
}
