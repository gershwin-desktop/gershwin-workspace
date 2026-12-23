/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Which folders are on a volume that can stop answering (S-PLAT-604), as
 * the guard and the folder watches ask it: a share mounted a moment ago
 * counts at once.  A folder window opened right after the mount watches
 * its folder only once, so an answer from a table read before the mount
 * would leave it without the looks a share needs for the changes its
 * server makes. */

#import "GWVolumes.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

static int Shell(NSString *command)
{
  NSTask *task = [NSTask launchedTaskWithLaunchPath:@"/bin/sh" arguments:@[ @"-c", command ]];
  [task waitUntilExit];
  return [task terminationStatus];
}

static NSString *TempFolder(NSString *tag)
{
  NSString *path = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gwstall-%@-%@", tag,
                                                                [[NSProcessInfo processInfo]
                                                                    globallyUniqueString]]];
  [[NSFileManager defaultManager] createDirectoryAtPath:path
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  return [path stringByResolvingSymlinksInPath];
}

int main(void)
{
  @autoreleasepool {
    NSFileManager *fm = [NSFileManager defaultManager];

    START_SET("S-PLAT-604 a share mounted a moment ago can stall")
    NSString *server = nil;
    for (NSString *candidate in @[
           @"/usr/lib/openssh/sftp-server", @"/usr/libexec/sftp-server",
           @"/usr/lib/ssh/sftp-server", @"/usr/libexec/openssh/sftp-server"
         ]) {
      if ([fm isExecutableFileAtPath:candidate]) {
        server = candidate;
      }
    }
    if (server == nil || ![fm fileExistsAtPath:@"/dev/fuse"] ||
        Shell(@"command -v sshfs >/dev/null && command -v fusermount >/dev/null") != 0) {
      SKIP("no sshfs, fusermount or sftp server here")
    }
    NSString *exported = TempFolder(@"export");
    NSString *mount = TempFolder(@"mount");
    NSString *ssh = [mount stringByAppendingString:@".ssh"];
    [[NSString stringWithFormat:@"#!/bin/sh\nexec %@\n", server] writeToFile:ssh
                                                                  atomically:NO
                                                                    encoding:NSUTF8StringEncoding
                                                                       error:NULL];
    [fm setAttributes:@{NSFilePosixPermissions : @0755} ofItemAtPath:ssh error:NULL];
    /* The table is read now, before the mount. */
    PASS(GWStallingMountPointOfPath(mount) == nil, "a local folder cannot stall")
    if (Shell([NSString
            stringWithFormat:@"sshfs -o ssh_command=%@ x:%@ %@", ssh, exported, mount]) != 0) {
      [fm removeItemAtPath:ssh error:NULL];
      SKIP("sshfs could not mount")
    }
    PASS_EQUAL(GWStallingMountPointOfPath(mount), mount,
               "the same folder right after a share was mounted on it can")
    PASS_EQUAL(GWStallingMountPointOfPath([mount stringByAppendingPathComponent:@"inside"]), mount,
               "and so can a folder inside it")
    Shell([NSString stringWithFormat:@"fusermount -u %@", mount]);
    PASS(GWStallingMountPointOfPath(mount) == nil, "after the unmount it is local again")
    [fm removeItemAtPath:ssh error:NULL];
    [fm removeItemAtPath:mount error:NULL];
    [fm removeItemAtPath:exported error:NULL];
    END_SET("S-PLAT-604 a share mounted a moment ago can stall")
  }
  return 0;
}
