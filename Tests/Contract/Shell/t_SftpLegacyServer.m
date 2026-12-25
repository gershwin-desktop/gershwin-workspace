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
 * again).  It types the address into Go > Connect to Server... and presses
 * Connect.  Nothing is weakened silently: the application first asks
 * whether to use the older algorithms the server named.  Cancel mounts and
 * remembers nothing (the next connection asks again); Connect, with
 * "Remember for this server" left checked, answers each question (key
 * exchange, then host key type, then cipher) until the server's folder
 * opens; a second connection then opens it without asking.  It dashes
 * where sshd, ssh-keygen or sshfs is not installed or FUSE cannot be used by
 * this user (CI containers without /dev/fuse).
 *
 * A second server, played by the test, offers only a key exchange no client
 * has (Dropbear's kexguess2): the alert must say in plain words that no key
 * exchange method matched, with ssh's line and the server's offer, not
 * sshfs's "read: Connection reset by peer" (S-NET-503). */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"

#include <arpa/inet.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <pwd.h>
#include <string.h>
#include <sys/socket.h>
#include <signal.h>
#include <sys/wait.h>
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

/* The question about older algorithms (a modal window with "Remember for
 * this server"), its window number in window and its text; nil when none. */
static NSString *Question(WTPClient *client, NSNumber **window)
{
  NSArray *all = ShWindows(client);
  NSUInteger i, j;

  for (i = 0; i < [all count]; i++)
    {
      NSDictionary *w = [all objectAtIndex: i];
      NSMutableArray *texts = [NSMutableArray array];
      NSArray *controls;
      BOOL remember = NO;

      if (![[w objectForKey: WTPWindowVisible] boolValue]
          || ![[w objectForKey: WTPWindowModal] boolValue])
        {
          continue;
        }
      controls = WTPPlain([client.app controlsInWindow: [w objectForKey: WTPWindowNumber]]);
      for (j = 0; j < [controls count]; j++)
        {
          NSDictionary *c = [controls objectAtIndex: j];
          NSString *title = [c objectForKey: WTPControlTitle];

          /* By its title: whether the protocol reports it as a checkbox
           * depends on the picture the theme gives it. */
          if ([title isEqual: @"Remember for this server"])
            {
              remember = YES;
            }
          if ([[c objectForKey: WTPControlKind] isEqual: @"label"] && [title length] > 0)
            {
              [texts addObject: title];
            }
        }
      if (remember)
        {
          *window = [w objectForKey: WTPWindowNumber];
          return [texts componentsJoinedByString: @" "];
        }
    }
  return nil;
}

/* What a connection led to, waited for up to 70 s (sshfs is given 60):
 * a viewer showing an item named marker, an alert (its text), or the
 * question (its text, its window in questionWindow). */
typedef struct
{
  NSDictionary *viewer;
  NSString *alert;
  NSString *question;
  NSNumber *questionWindow;
} Outcome;

static Outcome Await(WTPClient *client, NSString *marker)
{
  Outcome volatile seen = { nil, nil, nil, nil };
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 70.0];

  ShSetReplyTimeout(client, 5.0);
  NS_DURING
    {
      while (seen.viewer == nil && seen.alert == nil && seen.question == nil
             && [deadline timeIntervalSinceNow] > 0)
        {
          NSNumber *window = nil;

          [NSThread sleepForTimeInterval: 0.5];
          seen.viewer = marker != nil ? ViewerWith(client, marker) : nil;
          if (seen.viewer == nil)
            {
              seen.question = Question(client, &window);
              seen.questionWindow = window;
            }
          if (seen.viewer == nil && seen.question == nil)
            {
              seen.alert = AlertText(client);
            }
        }
    }
  NS_HANDLER
    {
    }
  NS_ENDHANDLER
  ShSetReplyTimeout(client, 30.0);
  return seen;
}

/* Types address into Go > Connect to Server..., presses Connect and waits
 * for what it leads to. */
static Outcome Connect(WTPClient *client, NSString *address, NSString *marker)
{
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

          [client.app typeKeys: [@"{cmd+a}" stringByAppendingString: address]
                      inWindow: number];
          [client waitUntilIdle: 10.0];
          [client.app pressButton: @"Connect" inWindow: number];
        }
    }
  NS_HANDLER
    {
    }
  NS_ENDHANDLER
  ShSetReplyTimeout(client, 30.0);
  return Await(client, marker);
}

/* Whether a mount of path is in the mount table. */
static BOOL Mounted(NSString *path)
{
  return [ShRun([NSArray arrayWithObject: @"mount"], NULL) rangeOfString: path].location
         != NSNotFound;
}

/* Closes what Connect left: the alert, the window, the mount. */
static void CloseUp(WTPClient *client, NSDictionary *viewer, NSString *alert)
{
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
}

/* Appends an SSH string (its length, then its bytes) to data. */
static void PutString(NSMutableData *data, const char *text)
{
  uint32_t length = htonl((uint32_t)strlen(text));

  [data appendBytes: &length length: 4];
  [data appendBytes: text length: strlen(text)];
}

/* Starts a server that answers as an old embedded server whose only key
 * exchange no client has (Dropbear's kexguess2): its version line, then its
 * key exchange offer, then it hangs up.  Answers its pid, the port in port;
 * 0 when it could not listen. */
static pid_t StartUnknownKexServer(int *port)
{
  struct sockaddr_in address;
  socklen_t size = sizeof(address);
  int listener = socket(AF_INET, SOCK_STREAM, 0);
  NSMutableData *payload = [NSMutableData data], *packet = [NSMutableData data];
  const char *lists[] = { "kexguess2@matt.ucc.asn.au", "ssh-rsa", "aes128-cbc", "aes128-cbc",
                          "hmac-sha1", "hmac-sha1", "none", "none", "", "" };
  unsigned char byte = 20, cookie[16] = { 0 }, padding[8] = { 0 };
  uint32_t length, zero = 0;
  unsigned i, pad;
  pid_t pid;

  memset(&address, 0, sizeof(address));
  address.sin_family = AF_INET;
  address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
  if (listener < 0 || bind(listener, (struct sockaddr *)&address, sizeof(address)) != 0
      || listen(listener, 4) != 0
      || getsockname(listener, (struct sockaddr *)&address, &size) != 0)
    {
      return 0;
    }
  *port = ntohs(address.sin_port);
  /* SSH_MSG_KEXINIT: the cookie, ten name lists, no guess, reserved. */
  [payload appendBytes: &byte length: 1];
  [payload appendBytes: cookie length: 16];
  for (i = 0; i < 10; i++)
    {
      PutString(payload, lists[i]);
    }
  byte = 0;
  [payload appendBytes: &byte length: 1];
  [payload appendBytes: &zero length: 4];
  pad = 8 - (unsigned)((5 + [payload length]) % 8);
  pad = pad < 4 ? pad + 8 : pad;
  length = htonl((uint32_t)(1 + [payload length] + pad));
  [packet appendBytes: &length length: 4];
  byte = (unsigned char)pad;
  [packet appendBytes: &byte length: 1];
  [packet appendData: payload];
  [packet appendBytes: padding length: pad];

  pid = fork();
  if (pid == 0)
    {
      const char *banner = "SSH-2.0-dropbear_2012.55\r\n";
      int n;

      /* Answers the attempts of the next minute, each the same way. */
      alarm(60);
      for (n = 0; n < 4; n++)
        {
          int fd = accept(listener, NULL, NULL);
          char buffer[4096];

          if (fd < 0)
            {
              continue;
            }
          (void)write(fd, banner, strlen(banner));
          (void)write(fd, [packet bytes], [packet length]);
          /* The client's offer is read so the hang-up comes after its
           * verdict. */
          sleep(1);
          (void)read(fd, buffer, sizeof(buffer));
          close(fd);
        }
      _exit(0);
    }
  close(listener);
  return pid > 0 ? pid : 0;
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

  START_SET("S-NET-404 a server limited to older algorithms, after asking")
    Outcome seen;
    NSString *share, *address;
    int questions = 0;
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

    address = [NSString stringWithFormat: @"sftp://127.0.0.1:%d%@", port, share];
    seen = Connect(client, address, marker);
    WTP_PASS_FIXED(seen.question != nil
                   && [seen.question rangeOfString: @"diffie-hellman-group14-sha1"].location
                      != NSNotFound,
                   "S-NET-404", "the first connection asks whether to use the older key "
                   "exchange the server named (%s)",
                   seen.question != nil ? [seen.question UTF8String]
                   : seen.alert != nil ? [seen.alert UTF8String] : "nothing");
    if (seen.question != nil)
      {
        [client.app pressButton: @"Cancel" inWindow: seen.questionWindow];
        [NSThread sleepForTimeInterval: 3.0];
        [client waitUntilIdle: 10.0];
        PASS(ViewerWith(client, marker) == nil && !Mounted(share)
             && AlertText(client) == nil,
             "S-NET-404 Cancel mounts nothing and says nothing more");
        seen = Connect(client, address, marker);
        PASS(seen.question != nil,
             "S-NET-404 after Cancel nothing was remembered: the next connection asks again");
      }
    while (seen.question != nil && questions < 4)
      {
        questions++;
        [client.app pressButton: @"Connect" inWindow: seen.questionWindow];
        seen = Await(client, marker);
      }
    WTP_PASS_FIXED(seen.viewer != nil, "S-NET-404",
                   "Connect to each question (%d) mounts the server and opens its folder (%s)",
                   questions, seen.alert != nil ? [seen.alert UTF8String] : "no alert");
    CloseUp(client, seen.viewer, seen.alert);
    if (seen.viewer != nil)
      {
        seen = Connect(client, address, marker);
        PASS(seen.viewer != nil && seen.question == nil,
             "S-NET-404 a second connection uses what was allowed without asking (%s)",
             seen.question != nil ? [seen.question UTF8String] : "no question");
        CloseUp(client, seen.viewer, seen.alert);
      }
  END_SET("S-NET-404 a server limited to older algorithms, after asking")

  START_SET("S-NET-503 a failed negotiation says why")
    Outcome seen;
    int fakePort = 0;
    pid_t fake;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    if (sshfs == nil || !FUSEUsable())
      {
        SKIP("sshfs is not installed or FUSE cannot be used by this user")
      }
    fake = StartUnknownKexServer(&fakePort);
    if (fake == 0)
      {
        SKIP("no port to listen on")
      }
    seen = Connect(client, [NSString stringWithFormat: @"sftp://127.0.0.1:%d/srv", fakePort],
                   nil);
    kill(fake, SIGTERM);
    waitpid(fake, NULL, 0);
    WTP_PASS_FIXED(seen.question == nil && seen.alert != nil
                   && [seen.alert rangeOfString: @"no key exchange method in common"].location
                      != NSNotFound
                   && [seen.alert rangeOfString: @"kexguess2@matt.ucc.asn.au"].location
                      != NSNotFound,
                   "S-NET-503", "with nothing in common there is no question: the alert says "
                   "in plain words that no key exchange matched, with ssh's line and the "
                   "server's offer (%s)",
                   seen.alert != nil ? [seen.alert UTF8String] : "no alert");
    CloseUp(client, seen.viewer, seen.alert);
  END_SET("S-NET-503 a failed negotiation says why")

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
