/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_HangingMount.m - a network folder that stops answering does not freeze
 * the application (Documentation/rewrite/PLAN.md 4.3, "FUSE that hangs").
 *
 * While the server behind a mounted folder is stopped, every access to that
 * folder waits until it runs again.  The application must still answer
 * within a short time: opening the hung folder or a folder inside it comes
 * back at once (the listing follows later), other windows and the menus
 * work, the Desktop and its volumes answer, and the status bar of the hung
 * window shows no stall.  Once the server runs again, the windows opened
 * during the hang list their files.
 *
 * It needs a mount it can freeze: Tests/run-hanging-mount.sh (as root) sets
 * one up in a private mount namespace and passes WTP_HANG_MOUNT (the mounted
 * folder) and WTP_HANG_PIDFILE (holding the pid of the server, which runs as
 * this test's account).  Without those it skips, so ordinary runs pass.
 *
 * While the server is stopped this test itself never touches the mount: it
 * would hang as the application would. */

#import "ViewersCommon.h"
#import <signal.h>

/* How long an answer may take while the mount hangs. */
#define HangLimit 2.0

static WTPClient *client;
static pid_t serverPid;

/* Evaluates call over the connection with the short reply timeout; yields
 * YES when it answered in time (the answer in var), NO when it timed out or
 * raised. */
#define HANSWERS(var, call) \
  ({ \
    BOOL _hok = NO; \
    NSDate *_ht0 = [NSDate date]; \
    var = nil; \
    NS_DURING \
      var = WTPPlain(call); \
      _hok = YES; \
    NS_HANDLER \
      var = nil; \
    NS_ENDHANDLER \
    _hok && -[_ht0 timeIntervalSinceNow] < HangLimit + 0.5; \
  })

static void SetReplyTimeout(NSTimeInterval t)
{
  NSConnection *c = [(NSDistantObject *)[client app] connectionForProxy];

  [c setReplyTimeout: t];
  [c setRequestTimeout: t];
}

static void Thaw(void)
{
  if (serverPid > 0)
    {
      kill(serverPid, SIGCONT);
    }
}

/* The number of the window whose path is exactly path (no file system
 * access, so safe during the hang), or nil. */
static NSNumber *WindowShowing(NSArray *windows, NSString *path)
{
  NSUInteger i;

  for (i = 0; i < [windows count]; i++)
    {
      NSDictionary *w = [windows objectAtIndex: i];

      if ([[w objectForKey: WTPWindowKind] isEqual: WTPKindViewer]
          && [[[w objectForKey: WTPWindowPath] description] isEqual: path])
        {
          return [w objectForKey: WTPWindowNumber];
        }
    }
  return nil;
}

static NSNumber *WindowOfKind(NSArray *windows, NSString *kind)
{
  NSUInteger i;

  for (i = 0; i < [windows count]; i++)
    {
      NSDictionary *w = [windows objectAtIndex: i];

      if ([[w objectForKey: WTPWindowKind] isEqual: kind])
        {
          return [w objectForKey: WTPWindowNumber];
        }
    }
  return nil;
}

static BOOL Lists(NSNumber *w, NSString *name)
{
  return w != nil && [[client itemNamesInWindow: w] containsObject: name];
}

static void HangCleanup(void)
{
  Thaw();
}

/* Everything that does not involve the hung folder: a local folder opens
 * in a new window and lists, its items select, the menus validate and a
 * command runs, the Desktop and its volumes answer.  round says when. */
static void Others(const char *round, NSString *folder, NSString *file)
{
  NSDictionary *answer;
  NSNumber *w, *desk;
  NSArray *windows;
  NSDate *deadline;
  id value;
  BOOL ok;
  NSUInteger k;

  ok = HANSWERS(answer, [[client app] openFolder: folder newBrowser: YES]);
  w = ok ? [answer objectForKey: WTPKeyWindow] : nil;
  WTP_PASS_FIXED(w != nil, "PLAN-4.3", "%s: a local folder opens in a new window (%s)", round,
                 WTPStr(answer));
  ok = NO;
  deadline = [NSDate dateWithTimeIntervalSinceNow: 5.0];
  while (w != nil && !ok && [deadline timeIntervalSinceNow] > 0)
    {
      ok = HANSWERS(value, [[client app] itemsInWindow: w])
           && [[value valueForKey: WTPItemName] containsObject: file];
      if (!ok)
        {
          [NSThread sleepForTimeInterval: 0.2];
        }
    }
  WTP_PASS_FIXED(ok, "PLAN-4.3", "%s: the local window lists its files", round);

  ok = w != nil
       && HANSWERS(answer, [[client app] selectItems: [NSArray arrayWithObject: file] inWindow: w])
       && [WTPClient succeeded: answer] && HANSWERS(value, [[client app] itemsInWindow: w]);
  if (ok)
    {
      ok = NO;
      for (k = 0; k < [value count]; k++)
        {
          NSDictionary *item = [value objectAtIndex: k];

          if ([[item objectForKey: WTPItemName] isEqual: file])
            {
              ok = [[item objectForKey: WTPItemSelected] boolValue];
            }
        }
    }
  WTP_PASS_FIXED(ok, "PLAN-4.3", "%s: an item is selected in the local window", round);

  ok = HANSWERS(value, [[client app] menuItemsUnder: @"View"]) && [value count] > 0;
  WTP_PASS_FIXED(ok, "PLAN-4.3", "%s: the menus are validated", round);
  ok = HANSWERS(answer, [[client app] performMenuItem: @"View > as List"])
       && [WTPClient succeeded: answer];
  WTP_PASS_FIXED(ok, "PLAN-4.3", "%s: a menu command is performed (%s)", round, WTPStr(answer));

  /* The Desktop lists the volumes, the hung one among them. */
  ok = HANSWERS(windows, [[client app] windows]);
  desk = ok ? WindowOfKind(windows, WTPKindDesktop) : nil;
  ok = desk != nil && HANSWERS(value, [[client app] itemsInWindow: desk]);
  WTP_PASS_FIXED(ok, "PLAN-4.3", "%s: the Desktop and its volumes answer", round);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSDictionary *env = [[NSProcessInfo processInfo] environment];
  NSString *mount = [env objectForKey: @"WTP_HANG_MOUNT"];
  NSString *pidFile = [env objectForKey: @"WTP_HANG_PIDFILE"];

  START_SET("Viewers: a hanging mount")
    NSString *remote, *sub, *later, *local, *local2;
    NSNumber *wRemote;
    NSArray *windows;
    NSDictionary *answer;
    id value;
    int i, answered;
    BOOL ok;

    if (mount == nil || pidFile == nil)
      {
        SKIP("needs a mount it can freeze: run Tests/run-hanging-mount.sh as root")
      }
    serverPid = [[NSString stringWithContentsOfFile: pidFile] intValue];
    if (serverPid <= 0 || kill(serverPid, 0) != 0)
      {
        SKIP("the server of the hanging mount is not running")
      }
    atexit(HangCleanup);
    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];

    /* The fixture, written through the mount while it answers. */
    remote = VMkdir(mount, @"Remote");
    VTouch(remote, @"alpha.txt");
    VTouch(remote, @"beta.txt");
    sub = VMkdir(remote, @"Sub");
    VTouch(sub, @"gamma.txt");
    later = VMkdir(mount, @"Later");
    VTouch(later, @"late.txt");
    local = VTempRoot(@"hang-local");
    VTouch(local, @"one.txt");
    VTouch(local, @"two.txt");
    local2 = VTempRoot(@"hang-local2");
    VTouch(local2, @"three.txt");
    PASS(VExists([sub stringByAppendingPathComponent: @"gamma.txt"]),
         "the fixture is written through the mount")

    wRemote = VOpen(client, remote, YES);
    PASS(wRemote != nil && VPOLL(10.0, Lists(wRemote, @"alpha.txt") && Lists(wRemote, @"Sub")),
         "a window on the mounted folder lists it (%s)",
         WTPStr([client itemNamesInWindow: wRemote]))
    VFocus(client, wRemote);

    /* The hang.  From here on no call may wait longer than HangLimit. */
    PASS(kill(serverPid, SIGSTOP) == 0, "the server of the mount is stopped")
    SetReplyTimeout(HangLimit);

    answered = 0;
    for (i = 0; i < 5; i++)
      {
        if (HANSWERS(value, [[client app] windows]))
          {
            answered++;
          }
        [NSThread sleepForTimeInterval: 0.3];
      }
    PASS(answered == 5, "the application answers while the mount hangs (%d of 5)", answered)

    /* While the hung window only sits there. */
    Others("while the hung window is open", local, @"one.txt");

    /* The hung folder's own window: switching its view lists the folder
     * again, which must not wait for the server. */
    ok = HANSWERS(answer, [[client app] setViewType: WTPViewTypeList ofWindow: wRemote]);
    WTP_PASS_FIXED(ok && HANSWERS(value, [[client app] windows]), "PLAN-4.3",
                   "switching the view of the hung window comes back at once");

    ok = HANSWERS(answer, [[client app] openFolder: sub newBrowser: YES]);
    WTP_PASS_FIXED(ok && [WTPClient succeeded: answer], "PLAN-4.3",
                   "opening a folder inside the hung mount comes back at once (%s)",
                   WTPStr(answer));
    WTP_PASS_FIXED(HANSWERS(value, [[client app] windows]), "PLAN-4.3",
                   "the application still answers after opening it");

    ok = HANSWERS(answer, [[client app] openFolder: later newBrowser: YES]);
    WTP_PASS_FIXED(ok && [WTPClient succeeded: answer], "PLAN-4.3",
                   "opening a folder of the hung mount not listed before comes back at once (%s)",
                   WTPStr(answer));

    ok = HANSWERS(answer, [[client app] openFolder: remote newBrowser: NO]);
    WTP_PASS_FIXED(ok, "PLAN-4.3", "opening the hung folder itself again comes back at once");

    /* The status bar shows free space, which the hung window cannot read. */
    ok = HANSWERS(answer, [[client app] selectItems: [NSArray array] inWindow: wRemote])
         && HANSWERS(answer, [[client app] performMenuItem: @"View > Show Status Bar"])
         && HANSWERS(value, [[client app] windows]);
    WTP_PASS_FIXED(ok, "PLAN-4.3",
                   "showing the status bar (free space) of the hung window comes back at once");

    /* And after the hung folder was asked for. */
    Others("after opening the hung folders", local2, @"three.txt");
    ok = HANSWERS(answer, [[client app] openFolder: NSHomeDirectory() newBrowser: YES])
         && [WTPClient succeeded: answer];
    WTP_PASS_FIXED(ok, "PLAN-4.3", "the home folder opens in a new window (%s)", WTPStr(answer));

    ok = HANSWERS(answer, [[client app] waitForIdle: 0.5]);
    WTP_PASS_FIXED(ok, "PLAN-4.3", "the idle query answers while the mount hangs");

    answered = 0;
    for (i = 0; i < 5; i++)
      {
        if (HANSWERS(value, [[client app] windows]))
          {
            answered++;
          }
        [NSThread sleepForTimeInterval: 0.3];
      }
    WTP_PASS_FIXED(answered == 5, "PLAN-4.3",
                   "the application still answers at the end of the hang (%d of 5)", answered);

    /* The server runs again: the windows catch up. */
    PASS(kill(serverPid, SIGCONT) == 0, "the server of the mount runs again")
    SetReplyTimeout(60.0);
    PASS(VPOLL(30.0, [client waitUntilIdle: 5.0]), "the application settles once the mount answers")
    PASS(VPOLL(20.0, Lists(WindowShowing([[client app] windows], sub), @"gamma.txt")),
         "the window opened on the hung subfolder lists it afterwards (%s)",
         WTPStr([client itemNamesInWindow: WindowShowing([[client app] windows], sub)]))
    PASS(VPOLL(20.0, Lists(WindowShowing([[client app] windows], later), @"late.txt")),
         "the window opened on the unlisted hung folder lists it afterwards (%s)",
         WTPStr([client itemNamesInWindow: WindowShowing([[client app] windows], later)]))
    PASS(VPOLL(20.0, Lists(WindowShowing([[client app] windows], remote), @"beta.txt")),
         "the hung folder's window lists it afterwards (%s)",
         WTPStr([client itemNamesInWindow: WindowShowing([[client app] windows], remote)]))

    VClose(client, WindowShowing([[client app] windows], sub));
    VClose(client, WindowShowing([[client app] windows], later));
    VClose(client, WindowShowing([[client app] windows], remote));
    VClose(client, WindowShowing([[client app] windows], local));
    VClose(client, WindowShowing([[client app] windows], local2));
    VRemove(remote);
    VRemove(later);
    VRemove(local);
    VRemove(local2);
  END_SET("Viewers: a hanging mount")

  Thaw();
  [pool release];
  return 0;
}
