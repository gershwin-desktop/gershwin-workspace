/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_OpenInTerminal.m - S-PREF-402: File > Open in Terminal starts the
 * desktop's own Terminal application where it is installed, with the
 * terminal preferences as they are after a fresh start (defxterm xterm, no
 * terminal service), and its shell runs in the folder selected; a program
 * the user chose in the preferences instead of xterm runs in its place. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"
#import "WTPRestart.h"

/* The working folder of a child process of pid, waited for; nil when no
 * child comes. */
static NSString *ChildFolder(int pid, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      NSString *child = ShSh([NSString stringWithFormat: @"pgrep -P %d | head -n 1", pid], NULL);

      if ([child intValue] > 0)
        {
          NSString *cwd = [[NSFileManager defaultManager]
                            pathContentOfSymbolicLinkAtPath:
                              [NSString stringWithFormat: @"/proc/%d/cwd", [child intValue]]];
          if (cwd != nil)
            {
              return [cwd stringByResolvingSymlinksInPath];
            }
        }
      [NSThread sleepForTimeInterval: 0.3];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return nil;
}

/* The lowest pid of a program called name started within timeout. */
static int WaitForProgram(NSString *name, NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      int pid = ShPidOf(name);

      if (pid > 0)
        {
          return pid;
        }
      [NSThread sleepForTimeInterval: 0.3];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return 0;
}

/* Selects the item and asks for File > Open in Terminal. */
static void OpenInTerminal(WTPClient *client, NSString *folder, NSString *item)
{
  NSNumber *viewer;

  [client.app openFolder: folder newBrowser: YES];
  [client waitUntilIdle: 10.0];
  viewer = [ShViewerFor(client, folder, 5.0) objectForKey: WTPWindowNumber];
  [client.app selectItems: [NSArray arrayWithObject: item] inWindow: viewer];
  [client waitUntilIdle: 10.0];
  [client.app performMenuItem: @"File > Open in Terminal"];
  [client waitUntilIdle: 10.0];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-PREF-402 Open in Terminal")
    WTPClient *client;
    NSString *root, *sub, *seen;
    int terminal, other;

    if (![[NSFileManager defaultManager]
           fileExistsAtPath: @"/System/Applications/Terminal.app"])
      {
        SKIP("the Terminal application is not installed")
      }
    if ([ShSh(@"command -v xlogo", NULL) length] == 0)
      {
        SKIP("xlogo is not installed")
      }
    ShStopProgram(@"Terminal", 5.0);
    ShSh(@"defaults delete org.gnustep.Workspace defxterm; "
         @"defaults delete org.gnustep.Workspace terminal_services; "
         @"defaults delete org.gnustep.Workspace defaultxtermargs", NULL);
    client = WTPRestartApp();
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = ShFixture(@"terminal");
    sub = [root stringByAppendingPathComponent: @"sub"];
    [[NSFileManager defaultManager] createDirectoryAtPath: sub attributes: nil];

    OpenInTerminal(client, root, @"sub");
    terminal = WaitForProgram(@"Terminal", 15.0);
    PASS(terminal > 0, "S-PREF-402 with the preferences of a fresh start the Terminal "
         "application starts, not xterm")
    seen = terminal > 0 ? ChildFolder(terminal, 10.0) : nil;
    WTP_PASS_FIXED([seen isEqual: sub], "S-PREF-402",
                   "its shell starts in the selected folder, not in the folder "
                   "the application runs in");
    ShStopProgram(@"Terminal", 5.0);
    ShStopProgram(@"xterm", 5.0);

    /* A program the user chose runs instead of the application. */
    ShSh(@"defaults write org.gnustep.Workspace defxterm xlogo", NULL);
    client = WTPRestartApp();
    [client waitUntilIdle: 20.0];
    OpenInTerminal(client, root, @"sub");
    other = WaitForProgram(@"xlogo", 10.0);
    terminal = ShPidOf(@"Terminal");
    WTP_PASS_FIXED(other > 0 && terminal == 0, "S-PREF-402",
                   "a terminal program chosen in the preferences runs in its place");
    ShStopProgram(@"xlogo", 5.0);
    ShStopProgram(@"Terminal", 5.0);

    ShSh(@"defaults delete org.gnustep.Workspace defxterm", NULL);
    client = WTPRestartApp();
    [client waitUntilIdle: 20.0];
    ShCloseViewersUnder(client, root);
    [[NSFileManager defaultManager] removeItemAtPath: root error: NULL];
  END_SET("S-PREF-402 Open in Terminal")

  [pool release];
  return 0;
}
