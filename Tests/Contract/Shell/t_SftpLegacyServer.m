/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_SftpLegacyServer.m - Connect to Server reaches an SFTP server that
 * offers only legacy algorithms, as old embedded servers (Dropbear on
 * routers and NAS boxes) do: Diffie-Hellman group 14 or group 1 with SHA-1
 * key exchange, an ssh-rsa host key, CBC ciphers and hmac-sha1 (S-NET-404).
 * Current OpenSSH clients offer none of these by default and fail with "no
 * matching key exchange method found".
 *
 * The test runs its own sshd as the test user on a free high port of
 * 127.0.0.1, restricted to those algorithms, with a key of its own for the
 * login (put in ~/.ssh only when the user has no key there, and removed
 * again).  It types the address into Go > Connect to Server..., presses
 * Connect and waits for a viewer showing the server's folder.  It dashes
 * where sshd, ssh-keygen or sshfs is not installed or FUSE cannot be used by
 * this user (CI containers without /dev/fuse). */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"

#include <fcntl.h>
#include <pwd.h>
#include <signal.h>
#include <unistd.h>

/* The first executable of name in the system's directories, nil if none. */
static NSString *Tool(NSString *name)
{
  NSArray *dirs = [NSArray arrayWithObjects: @"/usr/sbin", @"/usr/bin", @"/usr/local/sbin",
                           @"/usr/local/bin", @"/sbin", @"/bin", nil];
  NSUInteger i;

  for (i = 0; i < [dirs count]; i++)
    {
      NSString *path = [[dirs objectAtIndex: i] stringByAppendingPathComponent: name];

      if ([[NSFileManager defaultManager] isExecutableFileAtPath: path])
        {
          return path;
        }
    }
  return nil;
}

/* Whether this user may open the FUSE device sshfs needs. */
static BOOL FUSEUsable(void)
{
  const char *devices[] = { "/dev/fuse", "/dev/fuse0" };
  unsigned i;

  for (i = 0; i < sizeof(devices) / sizeof(devices[0]); i++)
    {
      int fd = open(devices[i], O_RDWR);

      if (fd >= 0)
        {
          close(fd);
          return YES;
        }
    }
  return NO;
}

/* The pid in file, 0 when there is none. */
static int PidIn(NSString *file)
{
  NSString *text = [NSString stringWithContentsOfFile: file
                                             encoding: NSUTF8StringEncoding
                                                error: NULL];

  return text != nil ? [text intValue] : 0;
}

/* Starts sshd with the configuration in dir on a free port, offering only
 * kex as key exchange; answers the port, 0 when it did not start. */
static int StartServer(NSString *sshd, NSString *dir, NSString *kex)
{
  int attempt;

  for (attempt = 0; attempt < 8; attempt++)
    {
      int port = 40000 + (int)((getpid() * 7 + attempt * 1009) % 20000);
      NSString *config = [dir stringByAppendingPathComponent: @"sshd_config"];
      NSString *pidFile = [dir stringByAppendingPathComponent: @"sshd.pid"];
      int status = -1, waited;

      ShWrite(config, [NSString stringWithFormat:
        @"Port %d\nListenAddress 127.0.0.1\nHostKey %@/host_rsa\nPidFile %@\n"
        @"AuthorizedKeysFile %@/authorized_keys\nUsePAM no\nStrictModes no\n"
        @"PasswordAuthentication no\nKbdInteractiveAuthentication no\n"
        @"KexAlgorithms %@\nHostKeyAlgorithms ssh-rsa\nCiphers aes128-cbc,3des-cbc\n"
        @"MACs hmac-sha1\nSubsystem sftp internal-sftp\n",
        port, dir, pidFile, dir, kex]);
      [[NSFileManager defaultManager] removeItemAtPath: pidFile error: NULL];
      ShRun([NSArray arrayWithObjects: sshd, @"-f", config, @"-E",
                     [dir stringByAppendingPathComponent: @"sshd.log"], nil], &status);
      for (waited = 0; status == 0 && waited < 50 && PidIn(pidFile) == 0; waited++)
        {
          [NSThread sleepForTimeInterval: 0.1];
        }
      if (status == 0 && PidIn(pidFile) > 0)
        {
          return port;
        }
    }
  return 0;
}

/* The visible window titled title, nil when none. */
static NSDictionary *WindowTitled(WTPClient *client, NSString *title)
{
  NSArray *all = ShWindows(client);
  NSUInteger i;

  for (i = 0; i < [all count]; i++)
    {
      NSDictionary *w = [all objectAtIndex: i];

      if ([[w objectForKey: WTPWindowVisible] boolValue]
          && [[w objectForKey: WTPWindowTitle] isEqual: title])
        {
          return w;
        }
    }
  return nil;
}

/* The viewer showing an item named marker, nil when none. */
static NSDictionary *ViewerWith(WTPClient *client, NSString *marker)
{
  NSArray *viewers = ShWindowsOfKind(client, WTPKindViewer);
  NSUInteger i;

  for (i = 0; i < [viewers count]; i++)
    {
      NSDictionary *v = [viewers objectAtIndex: i];

      if (ShItemNamed(client, [v objectForKey: WTPWindowNumber], marker) != nil)
        {
          return v;
        }
    }
  return nil;
}

/* The text of the labels of a visible window other than Connect to Server
 * and the viewers: an alert saying why the connection failed. */
static NSString *AlertText(WTPClient *client)
{
  NSArray *all = ShWindows(client);
  NSUInteger i, j;

  for (i = 0; i < [all count]; i++)
    {
      NSDictionary *w = [all objectAtIndex: i];
      NSMutableArray *texts = [NSMutableArray array];
      NSArray *controls;

      if (![[w objectForKey: WTPWindowVisible] boolValue]
          || [[w objectForKey: WTPWindowKind] isEqual: WTPKindViewer]
          || [[w objectForKey: WTPWindowTitle] isEqual: @"Connect to Server"])
        {
          continue;
        }
      controls = WTPPlain([client.app controlsInWindow: [w objectForKey: WTPWindowNumber]]);
      for (j = 0; j < [controls count]; j++)
        {
          NSDictionary *c = [controls objectAtIndex: j];

          if ([[c objectForKey: WTPControlKind] isEqual: @"label"]
              && [[c objectForKey: WTPControlTitle] length] > 0)
            {
              [texts addObject: [c objectForKey: WTPControlTitle]];
            }
        }
      if ([texts count] > 0 && [[w objectForKey: WTPWindowModal] boolValue])
        {
          return [texts componentsJoinedByString: @" "];
        }
    }
  return nil;
}

/* Unmounts a FUSE mount as the user. */
static void Unmount(NSString *path)
{
  NSString *fusermount = Tool(@"fusermount3") ?: Tool(@"fusermount");
  int status = -1;

  if (fusermount != nil)
    {
      ShRun([NSArray arrayWithObjects: fusermount, @"-u", path, nil], &status);
    }
  if (status != 0)
    {
      ShRun([NSArray arrayWithObjects: @"umount", path, nil], &status);
    }
  rmdir([path fileSystemRepresentation]);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  WTPClient *client;
  NSString *sshd = Tool(@"sshd"), *keygen = Tool(@"ssh-keygen"), *sshfs = Tool(@"sshfs");
  /* Set inside the set, which a skip leaves by a long jump and whose pool
   * is gone when the files are removed after it: retained. */
  NSString *volatile dir = nil;
  NSString *volatile sshDir = nil;
  NSString *volatile userKey = nil;
  NSString *marker = nil;
  volatile BOOL madeSSHDir = NO, madeKey = NO;
  volatile int port = 0;

  START_SET("S-NET-404 Connect to Server reaches a server with only legacy algorithms")
    NSDictionary *volatile viewer = nil;
    NSString *volatile alert = nil;
    NSString *share;
    NSDate *deadline;
    struct passwd *pw = getpwuid(getuid());

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    if (sshd == nil || keygen == nil || sshfs == nil)
      {
        SKIP("sshd, ssh-keygen or sshfs is not installed (openssh-server, sshfs)")
      }
    if (!FUSEUsable())
      {
        SKIP("FUSE cannot be used by this user")
      }
    [client waitUntilIdle: 20.0];

    /* The server's files.  ssh finds the user's keys in the home directory
     * of the account, not in HOME. */
    dir = [ShFixture(@"sftplegacy") retain];
    share = [dir stringByAppendingPathComponent: @"share"];
    marker = [NSString stringWithFormat: @"legacy-%d.txt", (int)getpid()];
    ShWrite([share stringByAppendingPathComponent: marker], @"hello\n");
    sshDir = [[[NSString stringWithUTF8String: pw->pw_dir]
               stringByAppendingPathComponent: @".ssh"] retain];
    {
      NSArray *names = [NSArray arrayWithObjects: @"id_ed25519", @"id_ecdsa", @"id_rsa", nil];
      NSUInteger i;

      for (i = 0; i < [names count] && userKey == nil; i++)
        {
          NSString *key = [sshDir stringByAppendingPathComponent: [names objectAtIndex: i]];

          if ([fm fileExistsAtPath: key]
              && [fm fileExistsAtPath: [key stringByAppendingString: @".pub"]])
            {
              userKey = [key retain];
            }
        }
      if (userKey == nil)
        {
          madeSSHDir = ![fm fileExistsAtPath: sshDir];
          [fm createDirectoryAtPath: sshDir withIntermediateDirectories: YES
                         attributes: [NSDictionary dictionaryWithObject: [NSNumber numberWithInt: 0700]
                                                                 forKey: NSFilePosixPermissions]
                              error: NULL];
          userKey = [[sshDir stringByAppendingPathComponent: @"id_ed25519"] retain];
          ShRun([NSArray arrayWithObjects: keygen, @"-q", @"-t", @"ed25519", @"-N", @"",
                         @"-f", userKey, nil], NULL);
          madeKey = YES;
        }
    }
    ShRun([NSArray arrayWithObjects: keygen, @"-q", @"-t", @"rsa", @"-b", @"2048", @"-N", @"",
                   @"-f", [dir stringByAppendingPathComponent: @"host_rsa"], nil], NULL);
    [fm copyItemAtPath: [userKey stringByAppendingString: @".pub"]
                toPath: [dir stringByAppendingPathComponent: @"authorized_keys"]
                 error: NULL];

    /* Group 1 is gone from some builds; group 14 with SHA-1 alone is still
     * no default of a current client. */
    port = StartServer(sshd, dir, @"diffie-hellman-group14-sha1,diffie-hellman-group1-sha1");
    if (port == 0)
      {
        port = StartServer(sshd, dir, @"diffie-hellman-group14-sha1");
      }
    if (port == 0)
      {
        SKIP("sshd does not start with only the legacy algorithms")
      }

    ShSetReplyTimeout(client, 5.0);
    NS_DURING
      {
        NSDictionary *window = nil;
        int tries;

        [client.app performMenuItem: @"Go > Connect to Server..."];
        for (tries = 0; tries < 30 && window == nil; tries++)
          {
            [NSThread sleepForTimeInterval: 0.2];
            window = WindowTitled(client, @"Connect to Server");
          }
        if (window != nil)
          {
            NSNumber *number = [window objectForKey: WTPWindowNumber];

            [client.app typeKeys: [NSString stringWithFormat: @"{cmd+a}sftp://127.0.0.1:%d%@",
                                            port, share]
                        inWindow: number];
            [client waitUntilIdle: 10.0];
            [client.app pressButton: @"Connect" inWindow: number];
          }
        /* sshfs is given up to 60 s by the application. */
        deadline = [NSDate dateWithTimeIntervalSinceNow: 70.0];
        while (viewer == nil && alert == nil && [deadline timeIntervalSinceNow] > 0)
          {
            [NSThread sleepForTimeInterval: 0.5];
            viewer = ViewerWith(client, marker);
            if (viewer == nil)
              {
                alert = AlertText(client);
              }
          }
      }
    NS_HANDLER
      {
      }
    NS_ENDHANDLER
    ShSetReplyTimeout(client, 30.0);

    WTP_PASS_FIXED(viewer != nil, "S-NET-404",
                   "a server offering only legacy algorithms is mounted and its folder opens "
                   "(%s)", alert != nil ? [alert UTF8String] : "no alert");

    /* What the test made goes again: the alert, the window, the mount. */
    if (alert != nil)
      {
        ShX(@"key Return");
        [NSThread sleepForTimeInterval: 1.0];
      }
    if (WindowTitled(client, @"Connect to Server") != nil)
      {
        ShX(@"key Escape");
        [NSThread sleepForTimeInterval: 1.0];
      }
    if (viewer != nil)
      {
        NSString *mounted = [viewer objectForKey: WTPWindowPath];

        [client.app closeWindow: [viewer objectForKey: WTPWindowNumber]];
        [client waitUntilIdle: 10.0];
        Unmount(mounted);
      }
  END_SET("S-NET-404 Connect to Server reaches a server with only legacy algorithms")

  if (port != 0)
    {
      int pid = PidIn([dir stringByAppendingPathComponent: @"sshd.pid"]);

      if (pid > 0)
        {
          kill(pid, SIGTERM);
        }
    }
  if (madeKey)
    {
      [fm removeItemAtPath: userKey error: NULL];
      [fm removeItemAtPath: [userKey stringByAppendingString: @".pub"] error: NULL];
    }
  if (madeSSHDir)
    {
      rmdir([sshDir fileSystemRepresentation]);
    }
  if (dir != nil)
    {
      [fm removeItemAtPath: dir error: NULL];
    }
  [dir release];
  [sshDir release];
  [userKey release];
  [pool release];
  return 0;
}
