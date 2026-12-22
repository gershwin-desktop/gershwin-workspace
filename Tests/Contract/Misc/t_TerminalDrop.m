/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_TerminalDrop.m - a file dragged from a folder window into a terminal
 * arrives as its quoted path, and nothing is moved (S-CORE-084).  The
 * terminal is the session's own Terminal application, started here. */

#import "../DragSupport.h"
#import "MiscSupport.h"
#import "Testing.h"
#include <signal.h>

static NSNumber *Open(WTPClient *c, NSString *dir, NSRect frame)
{
  NSDictionary *a = [c.app openFolder:dir newBrowser:YES];
  NSNumber *w;

  [c waitUntilIdle:20.0];
  w = [NSNumber numberWithInteger:[[a objectForKey:WTPKeyWindow] integerValue]];
  [c.app setViewType:WTPViewTypeIcon ofWindow:w];
  [c.app setFrame:NSStringFromRect(frame) ofWindow:w];
  [c waitUntilIdle:20.0];
  return w;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  WTPClient *client = [WTPClient connectWithTimeout:3.0];

  START_SET("S-CORE-084 a file dragged into a terminal gives its path")
  NSString *root, *folder, *file, *out, *got = @"", *expected;
  NSTask *terminal;
  NSString *binary = @"/System/Applications/Terminal.app/Terminal";
  NSNumber *w;
  NSString *ids;
  NSPoint target;
  NSArray *geometry;
  int i;

  if (client == nil) {
    SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
  }
  if (![fm isExecutableFileAtPath:binary]) {
    SKIP("no Terminal application is installed")
  }
  root = MSFreshRoot(@"term");
  folder = [root stringByAppendingPathComponent:@"from here"];
  [fm createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
  MSWriteFile(folder, @"a b.txt", @"x");
  file = [folder stringByAppendingPathComponent:@"a b.txt"];
  out = [root stringByAppendingPathComponent:@"out.txt"];
  expected = [NSString stringWithFormat:@"'%@'", file];

  terminal = [NSTask launchedTaskWithLaunchPath:binary arguments:[NSArray array]];
  ids = @"";
  for (i = 0; i < 100 && [ids length] == 0; i++) {
    usleep(200000);
    ids = DGShell([NSString
        stringWithFormat:@"xdotool search --onlyvisible --pid %d", [terminal processIdentifier]]);
  }
  PASS([ids length] > 0, "the terminal shows a window")
  ids = [[ids componentsSeparatedByString:@"\n"] objectAtIndex:0];
  DGShell([NSString stringWithFormat:@"xdotool windowmove %@ 410 80", ids]);
  usleep(1500000);
  geometry = [DGShell([NSString stringWithFormat:@"xdotool getwindowgeometry --shell %@ | "
                                                 @"sed -n 's/^[XY]=//p;s/^WIDTH=//p;"
                                                 @"s/^HEIGHT=//p' | tr '\\n' ' '",
                                                 ids]) componentsSeparatedByString:@" "];
  /* Root coordinates of a point inside the terminal, then as a screen point. */
  target = NSMakePoint([[geometry objectAtIndex:0] intValue] + 100,
                       [[geometry objectAtIndex:1] intValue] + 100);
  DGXdo([NSString stringWithFormat:@"mousemove %d %d click 1", (int)target.x, (int)target.y]);
  usleep(1000000);
  DGXdo([NSString stringWithFormat:@"type --delay 30 \"cat > '%@'\"", out]);
  DGXdo(@"key Return");
  usleep(800000);
  target.y = DGScreenHeight() - target.y;

  w = Open(client, folder, NSMakeRect(2, 100, 400, 420));
  usleep(800000);
  DGDrag(DGItemPoint(client, w, @"a b.txt"), target, @"");
  usleep(1000000);
  DGXdo([NSString stringWithFormat:@"mousemove %d %d click 1 sleep 0.5 key Return key ctrl+d",
                                   (int)target.x, (int)DGRootPoint(target).y]);
  for (i = 0; i < 25 && [got length] == 0; i++) {
    usleep(200000);
    got = [NSString stringWithContentsOfFile:out encoding:NSUTF8StringEncoding error:NULL] ?: @"";
  }
  PASS_EQUAL(
      [got stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]],
      expected, "S-CORE-084 the terminal receives the quoted path of the dragged file")
  PASS([fm fileExistsAtPath:file], "S-CORE-084 and the file stays where it is")

  [client.app closeWindow:w];
  kill([terminal processIdentifier], SIGTERM);
  usleep(500000);
  kill([terminal processIdentifier], SIGKILL);
  [fm removeItemAtPath:root error:NULL];
  END_SET("S-CORE-084 a file dragged into a terminal gives its path")

  [pool release];
  return 0;
}
