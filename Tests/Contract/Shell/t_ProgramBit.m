/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_ProgramBit.m - S-SHELL-116 to S-SHELL-119: an ELF program without its
 * executable bit is known as a program, and opening it asks to mark it as
 * executable for its owner and open it; nothing changes unless the user
 * agrees.  A shared library or core dump is no program: it is never run,
 * whatever its bits.  In a window and on the Desktop. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"

#include <sys/stat.h>

/* The permission bits of path. */
static unsigned Mode(NSString *path)
{
  struct stat info;

  if (stat([path fileSystemRepresentation], &info) != 0)
    {
      return 0;
    }
  return (unsigned)(info.st_mode & 07777);
}

/* The window the application runs a modal session for, polling. */
static NSNumber *WaitModal(WTPClient *client, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      NSArray *all = ShWindows(client);
      NSUInteger i;

      for (i = 0; i < [all count]; i++)
        {
          if ([[[all objectAtIndex: i] objectForKey: WTPWindowModal] boolValue])
            {
              return [[all objectAtIndex: i] objectForKey: WTPWindowNumber];
            }
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return nil;
}

static BOOL Says(NSString *text, NSString *part)
{
  return [text rangeOfString: part].location != NSNotFound;
}

/* Whether a mapped window of the program called name is shown, polling. */
static BOOL WaitProgramWindow(NSString *name, BOOL present, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      NSString *out = ShX([NSString stringWithFormat: @"search --onlyvisible --classname '^%@$'", name]);

      if (([out length] > 0) == present)
        {
          return YES;
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return NO;
}

static void StopProgram(NSString *name)
{
  ShSh([NSString stringWithFormat: @"pkill -u $(id -u) -x %@", name], NULL);
  WaitProgramWindow(name, NO, 10.0);
}

/* File > Open on the selected item; the answer may be a modal alert, so
 * the reply is not waited for long. */
static void OpenSelected(WTPClient *client, NSNumber *window, NSString *name)
{
  [client.app selectItems: [NSArray arrayWithObject: name] inWindow: window];
  [client waitUntilIdle: 10.0];
  ShSetReplyTimeout(client, 8.0);
  NS_DURING
    [client.app performMenuItem: @"File > Open"];
  NS_HANDLER
  NS_ENDHANDLER
  ShSetReplyTimeout(client, 60.0);
}

static void DoubleClick(WTPClient *client, NSNumber *window, NSString *name)
{
  NSRect frame = NSRectFromString([ShItemNamed(client, window, name) objectForKey: WTPItemIconFrame]);

  ShSetReplyTimeout(client, 8.0);
  NS_DURING
    [client.app mouse: [NSDictionary dictionaryWithObjectsAndKeys:
                           @"click", WTPMouseKind,
                           NSStringFromPoint(NSMakePoint(NSMidX(frame), NSMidY(frame))), WTPMousePoint,
                           [NSNumber numberWithInt: 2], WTPMouseClicks, nil]
             inWindow: window];
  NS_HANDLER
  NS_ENDHANDLER
  ShSetReplyTimeout(client, 60.0);
}

/* Answers whatever modal alert is open with Cancel, so that nothing left
 * modal blocks the tests after this one. */
static void CancelAnyModal(WTPClient *client)
{
  NSNumber *modal = WaitModal(client, 1.0);

  if (modal != nil)
    {
      [client.app pressButton: @"Cancel" inWindow: modal];
      [NSThread sleepForTimeInterval: 1.0];
    }
  [client waitUntilIdle: 10.0];
}

/* The kind column of the item, nil where the list gives none. */
static NSString *KindCell(WTPClient *client, NSNumber *window, NSString *name)
{
  return [[ShItemNamed(client, window, name) objectForKey: WTPItemCells] objectForKey: @"kind"];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("programs without the executable bit")
    NSString *root, *program, *library, *core;
    NSDictionary *w;
    NSNumber *n, *modal, *told;
    NSString *said;
    NSString *mark = WTPTargetIsOldApp() ? @"Trust and Run" : @"Mark as Executable and Open";

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = ShFixture(@"programbit");
    /* A real program under a name of its own, so that its window is told
     * apart by the class name it takes from its file name; a library and
     * a core dump (a copy of a program whose header says core) next to it. */
    program = [root stringByAppendingPathComponent: @"wtpunmarked"];
    library = [root stringByAppendingPathComponent: @"wtplibrary"];
    core = [root stringByAppendingPathComponent: @"wtpcore"];
    ShSh([NSString stringWithFormat:
                     @"cd '%@' && cp \"$(command -v xclock)\" wtpunmarked"
                     @" && cp \"$(ldd \"$(command -v xclock)\" | awk '/libc[.]so/ {print $3}')\" wtplibrary"
                     @" && cp \"$(command -v xclock)\" wtpcore"
                     @" && printf '\\004' | dd of=wtpcore bs=1 seek=16 conv=notrunc 2>/dev/null"
                     @" && chmod 644 wtpunmarked wtplibrary wtpcore", root], NULL);
    PASS(Mode(program) == 0644 && Mode(library) == 0644 && Mode(core) == 0644,
         "the fixtures are a program, a library and a core dump without any executable bit")

    [client.app openFolder: root newBrowser: YES];
    [client waitUntilIdle: 10.0];
    w = ShViewerFor(client, root, 5.0);
    n = [w objectForKey: WTPWindowNumber];

    /* S-SHELL-116: the kind comes from the header. */
    [client.app setViewType: WTPViewTypeList ofWindow: n];
    [client.app setViewOption: @"listColumns"
                      toValue: [NSArray arrayWithObjects: @"size", @"kind", nil]
                     ofWindow: n];
    [client waitUntilIdle: 20.0];
    [NSThread sleepForTimeInterval: 1.0];
    WTP_PASS_FIXED([KindCell(client, n, @"wtpunmarked") isEqual: @"Executable"], "S-SHELL-116",
                   "a program without its bit is of kind Executable (%s)",
                   WTPStr(KindCell(client, n, @"wtpunmarked")));
    WTP_PASS_FIXED([KindCell(client, n, @"wtplibrary") isEqual: @"Shared Library"], "S-SHELL-116",
                   "a library is of kind Shared Library (%s)",
                   WTPStr(KindCell(client, n, @"wtplibrary")));
    WTP_PASS_FIXED([KindCell(client, n, @"wtpcore") isEqual: @"Core Dump"], "S-SHELL-116",
                   "a core dump is of kind Core Dump (%s)", WTPStr(KindCell(client, n, @"wtpcore")));
    [client.app setViewType: WTPViewTypeIcon ofWindow: n];
    [client waitUntilIdle: 20.0];

    /* S-SHELL-117: asked; declined, nothing changes. */
    OpenSelected(client, n, @"wtpunmarked");
    modal = WaitModal(client, 10.0);
    PASS(modal != nil, "S-SHELL-117 opening a program without its bit asks")
    said = ShLastAlertText();
    WTP_PASS_FIXED(Says(said, @"not marked as executable"), "S-SHELL-117",
                   "and says it cannot be opened because it is not marked as executable (%s)",
                   WTPStr(said));
    PASS(modal != nil && [WTPClient succeeded: [client.app pressButton: @"Cancel" inWindow: modal]],
         "S-SHELL-117 the question can be declined")
    [NSThread sleepForTimeInterval: 1.0];
    [client waitUntilIdle: 10.0];
    PASS(Mode(program) == 0644, "S-SHELL-117 declined, the file keeps its mode (%o)", Mode(program))
    PASS(!WaitProgramWindow(@"wtpunmarked", YES, 3.0), "S-SHELL-117 and nothing runs")

    /* S-SHELL-119: agreed, the owner's bit is added and the program runs. */
    OpenSelected(client, n, @"wtpunmarked");
    modal = WaitModal(client, 10.0);
    PASS(modal != nil && [WTPClient succeeded: [client.app pressButton: mark inWindow: modal]],
         "S-SHELL-119 the question can be agreed to")
    PASS(WaitProgramWindow(@"wtpunmarked", YES, 15.0), "S-SHELL-119 agreed, the program runs")
    WTP_PASS_FIXED(Mode(program) == 0744, "S-SHELL-119",
                   "only the owner's executable bit is added (%o)", Mode(program));
    StopProgram(@"wtpunmarked");
    [client waitUntilIdle: 10.0];

    /* S-SHELL-118: a library and a core dump are not run, bits or not. */
    {
      NSArray *names = [NSArray arrayWithObjects: @"wtplibrary", @"wtpcore", nil];
      NSUInteger i;

      ShSh([NSString stringWithFormat: @"chmod 755 '%@'", core], NULL);
      for (i = 0; i < [names count]; i++)
        {
          NSString *name = [names objectAtIndex: i];
          NSString *path = [root stringByAppendingPathComponent: name];
          unsigned before = Mode(path);
          NSString *title = [name stringByAppendingString: @" could not be opened"];

          OpenSelected(client, n, name);
          told = WaitModal(client, 10.0);
          said = ShLastAlertText();
          /* A message has one OK button; a question has none. */
          WTP_PASS_FIXED(told != nil && Says(said, title)
                         && [WTPClient succeeded: [client.app pressButton: @"OK" inWindow: told]],
                         "S-SHELL-118", "opening %s tells it cannot be opened and asks nothing (%s)",
                         [name UTF8String], WTPStr(said));
          CancelAnyModal(client);
          PASS(Mode(path) == before, "S-SHELL-118 %s keeps its mode (%o)", [name UTF8String], Mode(path))
          told = WaitModal(client, 4.0);
          WTP_PASS_FIXED(told == nil || !Says(ShLastAlertText(), @"Application Error"), "S-SHELL-118",
                         "%s is never run", [name UTF8String]);
          if (told != nil)
            {
              [client.app pressButton: @"OK" inWindow: told];
            }
          ShX(@"key Return");
          [client waitUntilIdle: 10.0];
        }
    }
    ShCloseViewersUnder(client, root);

    /* On the Desktop the same. */
    {
      NSString *desk = [ShHome() stringByAppendingPathComponent: @"Desktop"];
      NSString *onDesk = [desk stringByAppendingPathComponent: @"wtpdeskprog"];
      NSArray *desktops;
      NSNumber *dn = nil;
      NSDate *deadline;

      ShSh([NSString stringWithFormat: @"mkdir -p '%@' && cp \"$(command -v xclock)\" '%@'"
                                       @" && chmod 644 '%@'", desk, onDesk, onDesk], NULL);
      desktops = ShWindowsOfKind(client, WTPKindDesktop);
      if ([desktops count] > 0)
        {
          dn = [[desktops objectAtIndex: 0] objectForKey: WTPWindowNumber];
        }
      deadline = [NSDate dateWithTimeIntervalSinceNow: 10.0];
      while (dn != nil && ShItemNamed(client, dn, @"wtpdeskprog") == nil
             && [deadline timeIntervalSinceNow] > 0)
        {
          [NSThread sleepForTimeInterval: 0.2];
        }
      PASS(dn != nil && ShItemNamed(client, dn, @"wtpdeskprog") != nil,
           "S-SHELL-117 the program shows on the Desktop")
      if (dn != nil && ShItemNamed(client, dn, @"wtpdeskprog") != nil)
        {
          DoubleClick(client, dn, @"wtpdeskprog");
          modal = WaitModal(client, 10.0);
          PASS(modal != nil, "S-SHELL-117 a double click on it on the Desktop asks")
          said = ShLastAlertText();
          WTP_PASS_FIXED(Says(said, @"not marked as executable"), "S-SHELL-117",
                         "with the same question (%s)", WTPStr(said));
          if (modal != nil)
            {
              [client.app pressButton: @"Cancel" inWindow: modal];
            }
          [NSThread sleepForTimeInterval: 1.0];
          [client waitUntilIdle: 10.0];
          PASS(Mode(onDesk) == 0644 && !WaitProgramWindow(@"wtpdeskprog", YES, 3.0),
               "S-SHELL-117 declined on the Desktop, nothing changes and nothing runs")

          DoubleClick(client, dn, @"wtpdeskprog");
          modal = WaitModal(client, 10.0);
          PASS(modal != nil && [WTPClient succeeded: [client.app pressButton: mark inWindow: modal]],
               "S-SHELL-119 agreed on the Desktop")
          PASS(WaitProgramWindow(@"wtpdeskprog", YES, 15.0), "S-SHELL-119 the program runs")
          WTP_PASS_FIXED(Mode(onDesk) == 0744, "S-SHELL-119",
                         "only the owner's executable bit is added on the Desktop (%o)", Mode(onDesk));
          StopProgram(@"wtpdeskprog");
        }
      CancelAnyModal(client);
      ShSh([NSString stringWithFormat: @"rm -f '%@'", onDesk], NULL);
    }
    [[NSFileManager defaultManager] removeItemAtPath: root error: NULL];
  END_SET("programs without the executable bit")

  START_SET("S-SHELL-106 an application bundle without its program")
    WTPClient *client;
    NSString *root, *said;
    NSNumber *n, *told;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    /* In the home folder, where a user keeps a half-copied application. */
    root = [ShHome() stringByAppendingPathComponent: @"wtp-brokenapp"];
    ShWrite([root stringByAppendingPathComponent: @"WtpBroken.app/Resources/Info-gnustep.plist"],
            @"{ NSExecutable = WtpBroken; }");
    [client.app openFolder: root newBrowser: YES];
    [client waitUntilIdle: 10.0];
    n = [ShViewerFor(client, root, 5.0) objectForKey: WTPWindowNumber];
    OpenSelected(client, n, @"WtpBroken.app");
    told = WaitModal(client, 10.0);
    said = ShLastAlertText();
    PASS(told != nil && Says(said, @"Application Failed to Launch")
         && Says(said, @"The application \"WtpBroken\" could not be launched."),
         "S-SHELL-106 opening it says it could not be launched (%s)", WTPStr(said))
    PASS(told != nil && [WTPClient succeeded: [client.app pressButton: @"OK" inWindow: told]],
         "S-SHELL-106 in a message closed with OK")
    CancelAnyModal(client);
    ShCloseViewersUnder(client, root);
    [[NSFileManager defaultManager] removeItemAtPath: root error: NULL];
  END_SET("S-SHELL-106 an application bundle without its program")

  [pool release];
  return 0;
}
