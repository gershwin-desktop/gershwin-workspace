/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_HideOthersPrograms.m - S-PLAT-305: Workspace > Hide Others also
 * minimizes the windows of plain X11 programs, which hear nothing of the
 * toolkit's request, and Show All brings them back. */

#import "ShellHelpers.h"
#import "Testing.h"
#import "WTPExpect.h"
#import <Foundation/Foundation.h>

/* The state the window manager gives the window: "Normal", "Iconic" or "". */
static NSString *WMState(NSString *window)
{
  NSString *out = ShSh([NSString stringWithFormat: @"DISPLAY=%@ xprop -id %@ WM_STATE",
                                                   ShDisplay(), window], NULL);

  if ([out rangeOfString: @"Iconic"].location != NSNotFound)
    {
      return @"Iconic";
    }
  if ([out rangeOfString: @"Normal"].location != NSNotFound)
    {
      return @"Normal";
    }
  return @"";
}

static BOOL WaitWMState(NSString *window, NSString *state)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 8.0];

  do
    {
      if ([WMState(window) isEqualToString: state])
        {
          return YES;
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return NO;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;
  NSString *window = @"";
  NSString *title = [NSString stringWithFormat: @"wtphideothers%d", (int)getpid()];
  int pid, i;

  START_SET("S-PLAT-305 Hide Others and Show All reach plain X11 programs")
  client = [WTPClient connectWithTimeout: 30.0];
  if (client == nil)
    {
      SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
    }
  if ([ShSh(@"command -v xlogo", NULL) length] == 0)
    {
      SKIP("xlogo is not installed")
    }
  [client waitUntilIdle: 20.0];
  pid = ShSpawn([NSArray arrayWithObjects: @"env",
                         [@"DISPLAY=" stringByAppendingString: ShDisplay()],
                         @"xlogo", @"-title", title, nil]);
  for (i = 0; i < 50 && [window length] == 0; i++)
    {
      [NSThread sleepForTimeInterval: 0.2];
      window = [[[ShX([@"search --name " stringByAppendingString: title])
        stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]]
        componentsSeparatedByString: @"\n"] firstObject];
    }
  PASS([window length] > 0 && WaitWMState(window, @"Normal"), "the program shows its window");
  /* Let the Dock see the new program before asking. */
  [NSThread sleepForTimeInterval: 2.0];
  [client waitUntilIdle: 10.0];

  [client.app performMenuItem: @"Workspace > Hide Others"];
  PASS(WaitWMState(window, @"Iconic"), "Hide Others minimizes the program's window");
  [client.app performMenuItem: @"Workspace > Show All"];
  PASS(WaitWMState(window, @"Normal"), "Show All brings it back");

  if (pid > 0)
    {
      kill(pid, SIGTERM);
    }
  /* The program had the focus: the window manager hands it on only once
   * the window is gone, and the next test types to Workspace. */
  for (i = 0; i < 50 && [ShX([@"search --name " stringByAppendingString: title]) length] > 0; i++)
    {
      [NSThread sleepForTimeInterval: 0.2];
    }
  [NSThread sleepForTimeInterval: 2.0];
  END_SET("S-PLAT-305 Hide Others and Show All reach plain X11 programs")

  [pool release];
  return 0;
}
