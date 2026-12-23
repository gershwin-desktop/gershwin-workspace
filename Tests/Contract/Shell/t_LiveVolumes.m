/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_LiveVolumes.m - folder windows on other kinds of volume follow changes
 * too, judged by what is drawn (S-CORE-034, S-CORE-035, S-CORE-041,
 * S-PLAT-604):
 * - a folder on a memory file system (tmpfs);
 * - a folder on an sftp share mounted with sshfs (FUSE), where a file made
 *   through the share shows at once and in its own place, and one the
 *   server makes shows once the share itself shows it, which with the
 *   default caches of sshfs can take some 20 seconds.
 * The share is served by the local sftp server, so no network or account
 * is needed; without sshfs the second set is skipped.  See LiveSupport.h
 * for how the screen is judged. */

#import "LiveSupport.h"

static NSString *SftpServer(void)
{
  NSArray *places = [NSArray arrayWithObjects: @"/usr/lib/openssh/sftp-server",
                             @"/usr/libexec/sftp-server", @"/usr/lib/ssh/sftp-server",
                             @"/usr/libexec/openssh/sftp-server", nil];
  NSUInteger i;

  for (i = 0; i < [places count]; i++)
    {
      if ([[NSFileManager defaultManager] isExecutableFileAtPath: [places objectAtIndex: i]])
        {
          return [places objectAtIndex: i];
        }
    }
  return nil;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *home = ShHome();

  LVClient = [WTPClient connectWithTimeout: 5.0];
  if (LVClient != nil)
    {
      LVOpenDisplay();
      [LVClient waitUntilIdle: 20.0];
      ShX(@"mousemove 790 300");
    }

  START_SET("S-CORE-035 a folder on a memory file system follows other programs")
    NSString *shm = [NSString stringWithFormat: @"/dev/shm/live-%d", (int)getpid()];
    NSNumber *w;
    double listed, drawn;

    if (LVClient == nil || LVDisplay == NULL)
      {
        SKIP("no application or display")
      }
    if (![fm isWritableFileAtPath: @"/dev/shm"])
      {
        SKIP("no memory file system at /dev/shm")
      }
    LVDo(@"mkdir -p %@ && echo s > %@/seed.txt", shm, shm);
    w = LVOpen(shm, NO, WTPViewTypeIcon, @"{{0, 150}, {440, 420}}");
    PASS(w != nil, "a window shows the folder")
    LVDo(@"echo n > %@/tmpfs-new.txt", shm);
    PASS(LVAwait(w, @"tmpfs-new.txt", YES, LVPlaces(w), 8.0, &listed, &drawn),
         "S-CORE-035 a file another program creates is listed and drawn")
    LVTime(@"file created", @"tmpfs", listed, drawn);
    {
      NSDictionary *b = LVPlaces(w);

      LVDo(@"rm %@/tmpfs-new.txt", shm);
      PASS(LVAwait(w, @"tmpfs-new.txt", NO, b, 8.0, &listed, &drawn),
           "S-CORE-035 and one it removes goes")
      LVTime(@"file removed", @"tmpfs", listed, drawn);
    }
    LVClose(w);
    LVDo(@"rm -rf %@", shm);
  END_SET("S-CORE-035 a folder on a memory file system follows other programs")

  START_SET("S-PLAT-604 a folder on an sftp share follows its server")
    NSString *server = SftpServer();
    NSString *back = [home stringByAppendingPathComponent: @"live-share-server"];
    NSString *mnt = [home stringByAppendingPathComponent: @"live-share"];
    NSString *ssh = [home stringByAppendingPathComponent: @"live-share-ssh.sh"];
    NSDictionary *b;
    NSNumber *w;
    NSRect seed, made;
    int status = -1;
    double listed, drawn;

    if (LVClient == nil || LVDisplay == NULL)
      {
        SKIP("no application or display")
      }
    ShSh(@"command -v sshfs && command -v fusermount", &status);
    if (server == nil || ![fm fileExistsAtPath: @"/dev/fuse"] || status != 0)
      {
        SKIP("no sshfs, fusermount or sftp server here")
      }
    /* The local sftp server stands in for a remote one. */
    ShWrite(ssh, [NSString stringWithFormat: @"#!/bin/sh\nexec %@\n", server]);
    [fm setAttributes: [NSDictionary dictionaryWithObject: [NSNumber numberWithShort: 0755]
                                                   forKey: NSFilePosixPermissions]
         ofItemAtPath: ssh
                error: NULL];
    LVDo(@"mkdir -p %@ %@ && echo s > %@/seed.txt", back, mnt, back);
    ShSh([NSString stringWithFormat: @"sshfs -o ssh_command=%@ x:%@ %@", ssh, back, mnt], &status);
    if (status != 0)
      {
        LVDo(@"rm -rf %@ %@ %@", back, mnt, ssh);
        SKIP("sshfs cannot mount here")
      }
    w = LVOpen(mnt, NO, WTPViewTypeIcon, @"{{0, 150}, {440, 420}}");
    PASS(w != nil, "a window shows the share")
    seed = [[LVPlaces(w) objectForKey: @"seed.txt"] rectValue];
    /* A share names no inode in its listing; two items once took one
     * identity there and were drawn in one place. */
    LVDo(@"echo n > %@/through-share.txt", mnt);
    PASS(LVAwait(w, @"through-share.txt", YES, LVPlaces(w), 8.0, &listed, &drawn),
         "S-CORE-035 a file made through the share is listed and drawn")
    LVTime(@"file created (share)", @"sshfs", listed, drawn);
    made = [[LVPlaces(w) objectForKey: @"through-share.txt"] rectValue];
    PASS(!NSIntersectsRect(made, seed)
         && NSEqualRects([[LVPlaces(w) objectForKey: @"seed.txt"] rectValue], seed),
         "S-CORE-041 it has a place of its own and the other item keeps its place")
    /* The server's own change, which no event reports here. */
    b = LVPlaces(w);
    LVDo(@"echo r > %@/on-server.txt", back);
    WTP_PASS_FIXED(LVAwait(w, @"on-server.txt", YES, b, 45.0, &listed, &drawn), "S-PLAT-604",
                   "a file the server makes shows once the share shows it");
    LVTime(@"file created (server)", @"sshfs", listed, drawn);
    b = LVPlaces(w);
    LVDo(@"rm %@/on-server.txt", back);
    WTP_PASS_FIXED(LVAwait(w, @"on-server.txt", NO, b, 45.0, &listed, &drawn), "S-PLAT-604",
                   "and one the server removes goes");
    LVTime(@"file removed (server)", @"sshfs", listed, drawn);
    LVClose(w);
    LVCloseUnder(mnt);
    ShSh([NSString stringWithFormat: @"fusermount -u %@ || fusermount -uz %@", mnt, mnt], NULL);
    LVDo(@"rmdir %@; rm -rf %@ %@", mnt, back, ssh);
  END_SET("S-PLAT-604 a folder on an sftp share follows its server")

  if (LVDisplay != NULL)
    {
      XCloseDisplay(LVDisplay);
    }
  [pool release];
  return 0;
}
