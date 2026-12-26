/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_ConnectWebDAV.m - Connect to Server reaches WebDAV servers (S-NET-309)
 * under every spelling the old application took (webdav://, dav://), and a
 * failed connection names the server, not the last folder of the address
 * (S-NET-501).
 *
 * The test runs its own WebDAV servers on free ports of 127.0.0.1 with
 * rclone (rclone serve webdav): one open to anyone, one that wants a login
 * (the test account's name and a password of the test's).  It types the
 * address into Go > Connect to Server..., answers a login panel if one
 * comes, and waits for a window listing the file the server holds.  The
 * servers are mounted through AVFS, so the sets dash where rclone or avfsd
 * is not installed or FUSE cannot be used by this user.  The old application
 * asks for a login before it tries, and its AVFS daemon ends when it is
 * given one (AVFS 1.2 on a truncated control file), so it fails there.
 *
 * The failure sets need no server: the addresses name closed ports, with a
 * folder after them, and the alert must name 127.0.0.1 (with the port, which
 * the old application leaves out), never the folder. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"

#include <arpa/inet.h>
#include <fcntl.h>
#include <string.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <unistd.h>

/* The first executable of name in the system's directories, nil if none. */
static NSString *Tool(NSString *name)
{
  NSArray *dirs = [NSArray arrayWithObjects: @"/usr/bin", @"/usr/local/bin", @"/bin",
                           @"/usr/sbin", @"/usr/local/sbin", @"/sbin", nil];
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

/* Whether this user may open the FUSE device AVFS needs. */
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

/* A port of 127.0.0.1 nothing listens on, as far as one can tell. */
static int FreePort(void)
{
  struct sockaddr_in address;
  socklen_t size = sizeof(address);
  int s = socket(AF_INET, SOCK_STREAM, 0);
  int port = 0;

  memset(&address, 0, sizeof(address));
  address.sin_family = AF_INET;
  address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
  if (s >= 0 && bind(s, (struct sockaddr *)&address, sizeof(address)) == 0
      && getsockname(s, (struct sockaddr *)&address, &size) == 0)
    {
      port = ntohs(address.sin_port);
    }
  if (s >= 0)
    {
      close(s);
    }
  return port;
}

/* Whether something accepts connections on port of 127.0.0.1. */
static BOOL Listening(int port)
{
  struct sockaddr_in address;
  int s = socket(AF_INET, SOCK_STREAM, 0);
  BOOL up;

  memset(&address, 0, sizeof(address));
  address.sin_family = AF_INET;
  address.sin_port = htons(port);
  address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
  up = s >= 0 && connect(s, (struct sockaddr *)&address, sizeof(address)) == 0;
  if (s >= 0)
    {
      close(s);
    }
  return up;
}

/* Starts rclone serving dir over WebDAV on a free port, with a login when
 * user is given; answers the task (its port in port), nil when it did not
 * come up. */
static NSTask *StartServer(NSString *rclone, NSString *dir, NSString *user, NSString *password,
                           int *port)
{
  NSTask *task = [[NSTask alloc] init];
  NSMutableArray *arguments = [NSMutableArray array];
  int waited;

  *port = FreePort();
  [arguments addObjectsFromArray: [NSArray arrayWithObjects: @"serve", @"webdav", @"--addr",
                                           [NSString stringWithFormat: @"127.0.0.1:%d", *port],
                                           nil]];
  if (user != nil)
    {
      [arguments addObjectsFromArray: [NSArray arrayWithObjects: @"--user", user, @"--pass",
                                               password, nil]];
    }
  [arguments addObject: dir];
  [task setLaunchPath: rclone];
  [task setArguments: arguments];
  [task setStandardOutput: [NSFileHandle fileHandleWithNullDevice]];
  [task setStandardError: [NSFileHandle fileHandleWithNullDevice]];
  NS_DURING
    {
      [task launch];
    }
  NS_HANDLER
    {
      [task release];
      return nil;
    }
  NS_ENDHANDLER
  for (waited = 0; waited < 100 && !Listening(*port); waited++)
    {
      [NSThread sleepForTimeInterval: 0.1];
    }
  if (!Listening(*port))
    {
      [task terminate];
      [task release];
      return nil;
    }
  return [task autorelease];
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

/* The controls of window, nil where the application cannot list them (the
 * old one has no -controlsInWindow:). */
static NSArray *ControlsOf(WTPClient *client, NSNumber *window)
{
  id controls = nil;

  NS_DURING
    {
      controls = WTPPlain([client.app controlsInWindow: window]);
    }
  NS_HANDLER
    {
      controls = nil;
    }
  NS_ENDHANDLER
  return [controls isKindOfClass: [NSArray class]] ? controls : nil;
}

/* Whether the application can list the controls of a window. */
static BOOL ListsControls(WTPClient *client)
{
  NSArray *all = ShWindows(client);

  return [all count] > 0
         && ControlsOf(client, [[all objectAtIndex: 0] objectForKey: WTPWindowNumber]) != nil;
}

/* A visible panel with text, modal or not (the old application's theme
 * shows its alerts without a modal session), other than the window the
 * address is typed into: its number in window, its labels joined in text, and
 * whether it asks for a password (a login panel, not an alert).  NO when
 * there is none. */
static BOOL Panel(WTPClient *client, NSNumber **window, NSString **text, BOOL *login)
{
  NSArray *all = ShWindows(client);
  NSUInteger i, j;

  for (i = 0; i < [all count]; i++)
    {
      NSDictionary *w = [all objectAtIndex: i];
      NSMutableArray *texts = [NSMutableArray array];
      NSArray *controls;
      BOOL password = NO, field = NO;

      NSString *kind = [w objectForKey: WTPWindowKind];

      if (![[w objectForKey: WTPWindowVisible] boolValue]
          || [kind isEqual: WTPKindViewer] || [kind isEqual: WTPKindDesktop]
          || [kind isEqual: WTPKindDock])
        {
          continue;
        }
      controls = ControlsOf(client, [w objectForKey: WTPWindowNumber]);
      if (controls == nil)
        {
          /* Only the title can tell: the old application's login panel is
           * "Connect to WebDAV Server", its alerts have titles of their
           * own and its address dialog none. */
          NSString *title = [w objectForKey: WTPWindowTitle];

          if ([title length] == 0)
            {
              continue;
            }
          *window = [w objectForKey: WTPWindowNumber];
          *text = title;
          *login = [title hasPrefix: @"Connect to"];
          return YES;
        }
      for (j = 0; j < [controls count]; j++)
        {
          NSDictionary *c = [controls objectAtIndex: j];
          NSString *kind = [c objectForKey: WTPControlKind];
          NSString *title = [c objectForKey: WTPControlTitle];

          if ([kind isEqual: @"textField"])
            {
              field = YES;
            }
          if ([kind isEqual: @"label"] && [title length] > 0)
            {
              [texts addObject: title];
              if ([title hasPrefix: @"Password"])
                {
                  password = YES;
                }
            }
        }
      if ([texts count] == 0 || (field && !password))
        {
          /* Not text to read, or the old application's address dialog. */
          continue;
        }
      *window = [w objectForKey: WTPWindowNumber];
      *text = [texts componentsJoinedByString: @" "];
      *login = password && field;
      return YES;
    }
  return NO;
}

/* What a connection led to, waited for up to 70 s: a viewer showing an item
 * named marker, an alert (its text), or a login panel (its window). */
typedef struct
{
  NSDictionary *viewer;
  NSString *alert;
  NSNumber *login;
} Outcome;

static Outcome Await(WTPClient *client, NSString *marker)
{
  Outcome volatile seen = { nil, nil, nil };
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 70.0];

  ShSetReplyTimeout(client, 5.0);
  NS_DURING
    {
      while (seen.viewer == nil && seen.alert == nil && seen.login == nil
             && [deadline timeIntervalSinceNow] > 0)
        {
          NSNumber *window = nil;
          NSString *text = nil;
          BOOL login = NO;

          [NSThread sleepForTimeInterval: 0.5];
          seen.viewer = marker != nil ? ViewerWith(client, marker) : nil;
          if (seen.viewer == nil && Panel(client, &window, &text, &login))
            {
              if (login)
                {
                  seen.login = window;
                }
              else if ([text length] > 0)
                {
                  seen.alert = text;
                }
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

/* The Connect to Server window (the old application's modal dialog, else
 * the window of that title), nil when none came. */
static NSNumber *ConnectWindow(WTPClient *client)
{
  int tries;

  for (tries = 0; tries < 30; tries++)
    {
      NSArray *all = ShWindows(client);
      NSUInteger i;

      for (i = 0; i < [all count]; i++)
        {
          NSDictionary *w = [all objectAtIndex: i];

          if ([[w objectForKey: WTPWindowVisible] boolValue]
              && ([[w objectForKey: WTPWindowModal] boolValue]
                  || [[w objectForKey: WTPWindowTitle] isEqual: @"Connect to Server"]))
            {
              return [w objectForKey: WTPWindowNumber];
            }
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  return nil;
}

/* Types address into Go > Connect to Server..., connects, and waits for
 * what it leads to. */
static Outcome Connect(WTPClient *client, NSString *address, NSString *marker)
{
  ShSetReplyTimeout(client, 5.0);
  NS_DURING
    {
      NSNumber *window;

      [client.app performMenuItem: @"Go > Connect to Server..."];
      window = ConnectWindow(client);
      if (window != nil)
        {
          NSDictionary *pressed;

          /* Typed at the keyboard: the old application's modal dialog
           * takes no keys from the protocol.  What the field held goes
           * first. */
          [client waitUntilIdle: 10.0];
          [NSThread sleepForTimeInterval: 0.5];
          ShX(@"key --repeat 100 --delay 5 BackSpace");
          ShX([NSString stringWithFormat: @"type --delay 20 '%@'", address]);
          [client waitUntilIdle: 10.0];
          pressed = WTPPlain([client.app pressButton: @"Connect" inWindow: window]);
          if (![[pressed objectForKey: @"ok"] boolValue])
            {
              [client.app pressButton: @"OK" inWindow: window];
            }
        }
    }
  NS_HANDLER
    {
    }
  NS_ENDHANDLER
  ShSetReplyTimeout(client, 30.0);
  return Await(client, marker);
}

/* Answers a login panel with password (the name is the account's, which
 * both applications fill in) and waits for what follows. */
static Outcome LogIn(WTPClient *client, NSNumber *panel, NSString *password, NSString *marker)
{
  ShSetReplyTimeout(client, 5.0);
  NS_DURING
    {
      if ([password length] > 0)
        {
          ShX([NSString stringWithFormat: @"type --delay 20 '%@'", password]);
        }
      [client waitUntilIdle: 10.0];
      [client.app pressButton: @"Connect" inWindow: panel];
    }
  NS_HANDLER
    {
    }
  NS_ENDHANDLER
  ShSetReplyTimeout(client, 30.0);
  [NSThread sleepForTimeInterval: 1.0];
  return Await(client, marker);
}

/* Closes what a connection left: an alert, a login panel, the Connect to
 * Server window, the viewer. */
static void CloseUp(WTPClient *client, Outcome seen)
{
  if (seen.login != nil)
    {
      NS_DURING
        {
          [client.app pressButton: @"Cancel" inWindow: seen.login];
        }
      NS_HANDLER
        {
        }
      NS_ENDHANDLER
      [NSThread sleepForTimeInterval: 1.0];
    }
  if (seen.alert != nil)
    {
      ShX(@"key Return");
      [NSThread sleepForTimeInterval: 1.0];
    }
  if (seen.viewer != nil)
    {
      [client.app closeWindow: [seen.viewer objectForKey: WTPWindowNumber]];
      [client waitUntilIdle: 10.0];
    }
}

/* Unmounts every AVFS tree of this user that is left, the application's
 * and a dead one alike, so nothing walks into it after the test. */
static void UnmountAVFS(void)
{
  NSString *fusermount = Tool(@"fusermount3") ?: Tool(@"fusermount");
  NSArray *lines = [ShRun([NSArray arrayWithObject: @"mount"], NULL)
                     componentsSeparatedByString: @"\n"];
  NSUInteger i;

  for (i = 0; i < [lines count]; i++)
    {
      NSArray *words = [[lines objectAtIndex: i] componentsSeparatedByString: @" "];

      if ([words count] > 4 && [[words objectAtIndex: 0] isEqual: @"avfsd"])
        {
          NSString *point = [words objectAtIndex: 2];
          int status = -1;

          if (fusermount != nil)
            {
              ShRun([NSArray arrayWithObjects: fusermount, @"-u", point, nil], &status);
            }
          if (status != 0)
            {
              ShRun([NSArray arrayWithObjects: @"umount", point, nil], NULL);
            }
        }
    }
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *rclone = Tool(@"rclone"), *avfsd = Tool(@"avfsd");
  /* Set inside the sets, which a skip leaves by a long jump: retained. */
  NSString *volatile dir = nil;
  NSTask *volatile openServer = nil;
  NSTask *volatile guarded = nil;
  WTPClient *client;

  START_SET("S-NET-309 a WebDAV server through AVFS")
    NSString *marker = [NSString stringWithFormat: @"davmarker-%d.txt", (int)getpid()];
    NSString *password = [NSString stringWithFormat: @"dav-%d", (int)getpid()];
    NSArray *spellings = [NSArray arrayWithObjects: @"webdav", @"dav", nil];
    Outcome seen;
    int port = 0, loginPort = 0;
    NSUInteger i;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    if (rclone == nil || avfsd == nil)
      {
        SKIP("rclone or avfsd is not installed (rclone, avfs)")
      }
    if (!FUSEUsable())
      {
        SKIP("FUSE cannot be used by this user")
      }
    [client waitUntilIdle: 20.0];
    dir = [ShFixture(@"webdav") retain];
    ShWrite([[dir stringByAppendingPathComponent: @"dav"] stringByAppendingPathComponent: marker],
            @"hello\n");
    openServer = [StartServer(rclone, dir, nil, nil, &port) retain];
    guarded = [StartServer(rclone, dir, NSUserName(), password, &loginPort) retain];
    if (openServer == nil || guarded == nil)
      {
        SKIP("rclone does not serve WebDAV here")
      }

    for (i = 0; i < [spellings count]; i++)
      {
        NSString *address = [NSString stringWithFormat: @"%@://127.0.0.1:%d/dav",
                                      [spellings objectAtIndex: i], port];

        seen = Connect(client, address, marker);
        if (seen.login != nil)
          {
            /* The old application asks before it tries; the server wants
             * nothing. */
            seen = LogIn(client, seen.login, @"", marker);
          }
        WTP_PASS_FIXED(seen.viewer != nil, "S-NET-309",
                       "%s opens a window listing the file the server holds (%s)",
                       [address UTF8String],
                       seen.alert != nil ? [seen.alert UTF8String] : "no alert");
        CloseUp(client, seen);
      }

    seen = Connect(client, [NSString stringWithFormat: @"webdav://127.0.0.1:%d/dav", loginPort],
                   marker);
    WTP_PASS_FIXED(seen.login != nil, "S-NET-309",
                   "a server that wants a login asks for one (%s)",
                   seen.alert != nil ? [seen.alert UTF8String] : "no alert");
    if (seen.login != nil)
      {
        seen = LogIn(client, seen.login, password, marker);
      }
    WTP_PASS_FIXED(seen.viewer != nil, "S-NET-309",
                   "with the login the server's folder opens, listing its file (%s)",
                   seen.alert != nil ? [seen.alert UTF8String] : "no alert");
    CloseUp(client, seen);
  END_SET("S-NET-309 a WebDAV server through AVFS")

  START_SET("S-NET-501 a failed connection names the server, not the folder")
    NSArray *schemes = [NSArray arrayWithObjects: @"sftp", @"webdav", nil];
    NSUInteger i;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    if (!ListsControls(client))
      {
        SKIP("the application cannot list the texts of its alerts (no -controlsInWindow:)")
      }
    for (i = 0; i < [schemes count]; i++)
      {
        int closed = FreePort();
        NSString *address = [NSString stringWithFormat: @"%@://127.0.0.1:%d/some/folder",
                                      [schemes objectAtIndex: i], closed];
        NSString *withPort = [NSString stringWithFormat: @"127.0.0.1:%d", closed];
        Outcome seen = Connect(client, address, nil);

        if (seen.login != nil)
          {
            seen = LogIn(client, seen.login, @"", nil);
          }
        PASS(seen.alert != nil && [seen.alert rangeOfString: @"127.0.0.1"].location != NSNotFound
             && [seen.alert rangeOfString: @"\"folder\""].location == NSNotFound
             && [seen.alert rangeOfString: @"(folder)"].location == NSNotFound,
             "S-NET-501 the alert for %s names 127.0.0.1, not the folder (%s)",
             [address UTF8String], seen.alert != nil ? [seen.alert UTF8String] : "no alert");
        WTP_PASS_FIXED(seen.alert != nil && [seen.alert rangeOfString: withPort].location
                       != NSNotFound,
                       "S-NET-501", "with the port that is not the protocol's own (%s)",
                       seen.alert != nil ? [seen.alert UTF8String] : "no alert");
        CloseUp(client, seen);
      }
  END_SET("S-NET-501 a failed connection names the server, not the folder")

  [openServer terminate];
  [guarded terminate];
  UnmountAVFS();
  if (dir != nil)
    {
      [fm removeItemAtPath: dir error: NULL];
    }
  [openServer release];
  [guarded release];
  [dir release];
  [pool release];
  return 0;
}
