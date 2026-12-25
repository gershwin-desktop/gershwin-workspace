/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Which tile a running program belongs to (S-DOCK-070): the match itself,
 * what a file in the Dock is read as, and the readings of the processes,
 * with a wrapper that forks the real program and goes away. */

#include "GWAppIdentity.m"
#include "GWDockWindowMatch.m"
#import "Testing.h"
#include <signal.h>

static GWRunningProgram *Program(NSString *windowClass, NSSet *pids, NSSet *executables,
                                 NSSet *appImages, NSSet *launchIDs, NSSet *ancestors)
{
  return [[[GWRunningProgram alloc] initWithClass:windowClass
                                         instance:[windowClass lowercaseString]
                                             pids:pids
                                      executables:executables
                                        appImages:appImages
                                        launchIDs:launchIDs
                                        ancestors:ancestors] autorelease];
}

static NSSet *Set(id first, ...)
{
  NSMutableSet *set = [NSMutableSet set];
  va_list list;
  va_start(list, first);
  for (id object = first; object != nil; object = va_arg(list, id)) {
    [set addObject:object];
  }
  va_end(list);
  return set;
}

static void Write(NSString *path, NSString *text, BOOL executable)
{
  [[NSFileManager defaultManager] createDirectoryAtPath:[path stringByDeletingLastPathComponent]
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  [text writeToFile:path atomically:YES encoding:NSUTF8StringEncoding error:NULL];
  if (executable) {
    [[NSFileManager defaultManager] setAttributes:@{
      NSFilePosixPermissions : @0755
    }
                                     ofItemAtPath:path
                                            error:NULL];
  }
}

/* The first process whose launch ID is launchID, waited for a moment. */
static int WaitForLaunch(NSString *launchID)
{
  for (int i = 0; i < 50; i++) {
    int pid = GWProcessOfLaunch(launchID, (int)getuid());
    if (pid > 0) {
      return pid;
    }
    usleep(100000);
  }
  return 0;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *folder = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString
                                         stringWithFormat:@"t_AppIdentity-%d", (int)getpid()]];

  START_SET("S-DOCK-070 the match")
  GWAppIdentity *claude =
      [[[GWAppIdentity alloc] initWithPath:@"/apps/claude.desktop"
                                classNames:Set(@"claude", nil)
                               executables:Set(@"/opt/Claude/claude", nil)] autorelease];
  GWRunningProgram *forked = Program(@"Zebra", Set(@300, nil), Set(@"/opt/Other/zebra", nil),
                                     [NSSet set], Set(@"L-7", nil), Set(@300, @1, nil));
  PASS(GWAppIdentityMatch(claude, forked, 200, @"L-7") == GWAppMatchLaunch,
       "a program of the tile's launch is the tile's, whatever its class and program file");
  PASS(GWAppIdentityMatch(claude, forked, 200, @"L-8") == GWAppMatchNone,
       "a program of another launch is not");
  GWRunningProgram *child = Program(@"Zebra", Set(@301, nil), [NSSet set], [NSSet set], [NSSet set],
                                    Set(@301, @200, @1, nil));
  PASS(GWAppIdentityMatch(claude, child, 200, nil) == GWAppMatchLaunch,
       "a program below the launched process is the tile's");
  GWRunningProgram *byFile = Program(@"Zebra", Set(@400, nil), Set(@"/opt/Claude/claude", nil),
                                     [NSSet set], [NSSet set], Set(@400, @1, nil));
  PASS(GWAppIdentityMatch(claude, byFile, 0, nil) == GWAppMatchExecutable,
       "a program started elsewhere that runs the tile's program file is the tile's");
  GWRunningProgram *byClass = Program(@"Claude", Set(@500, nil), Set(@"/usr/lib/electron", nil),
                                      [NSSet set], [NSSet set], Set(@500, @1, nil));
  PASS(GWAppIdentityMatch(claude, byClass, 0, nil) == GWAppMatchClass,
       "and so is one whose window class the file declares");
  GWAppIdentity *image = [[[GWAppIdentity alloc]
      initWithPath:@"/home/u/Apps/Claude-1.2.3-x86_64.AppImage"
        classNames:[NSSet set]
       executables:Set(@"/home/u/Apps/Claude-1.2.3-x86_64.AppImage", nil)] autorelease];
  GWRunningProgram *mounted = Program(
      @"Zebra", Set(@600, nil), Set(@"/tmp/.mount_ClaudeX/claude", nil),
      Set(@"/home/u/Apps/Claude-1.2.3-x86_64.AppImage", nil), [NSSet set], Set(@600, @1, nil));
  PASS(GWAppIdentityMatch(image, mounted, 0, nil) == GWAppMatchExecutable,
       "a program that runs from the tile's AppImage is the tile's");
  PASS(GWAppIdentityMatch(claude, mounted, 0, nil) == GWAppMatchNone, "nothing shared, no match");
  GWRunningProgram *both = Program(@"Claude", Set(@700, nil), Set(@"/opt/Claude/claude", nil),
                                   [NSSet set], Set(@"L-9", nil), Set(@700, @1, nil));
  PASS(GWAppIdentityMatch(claude, both, 0, @"L-9") == GWAppMatchLaunch,
       "the strongest reason is given");
  PASS(GWAppIdentityMatch(nil, both, 0, nil) == GWAppMatchNone &&
           GWAppIdentityMatch(claude, nil, 0, nil) == GWAppMatchNone,
       "nothing matches nothing");
  END_SET("S-DOCK-070 the match")

  START_SET("S-DOCK-070 what a file in the Dock starts")
  NSString *bundle = [folder stringByAppendingPathComponent:@"Fire Fox.app"];
  Write([bundle stringByAppendingPathComponent:@"Resources/Info-gnustep.plist"],
        @"{ NSExecutable = firefox-bin; GWWindowClass = Navigator; }", NO);
  Write([bundle stringByAppendingPathComponent:@"firefox-bin"], @"#!/bin/sh\n", YES);
  GWAppIdentity *fox = [GWAppIdentity identityOfFile:bundle];
  PASS([fox.classNames containsObject:@"firefox"] && [fox.classNames containsObject:@"navigator"],
       "a bundle shows its name and the class it declares");
  PASS([fox.executables containsObject:[[bundle stringByAppendingPathComponent:@"firefox-bin"]
                                           stringByResolvingSymlinksInPath]],
       "and runs its executable");

  NSString *entry = [folder stringByAppendingPathComponent:@"org.example.Slate.desktop"];
  Write(entry,
        @"[Desktop Entry]\nType=Application\nName=Slate\nExec=sleep --version %U\n"
        @"StartupWMClass=SlateMain\n",
        YES);
  GWAppIdentity *slate = [GWAppIdentity identityOfFile:entry];
  PASS([slate.classNames containsObject:@"slatemain"], "an entry shows its StartupWMClass");
  PASS([slate.classNames containsObject:@"slate"] && [slate.classNames containsObject:@"sleep"],
       "its id names its class too, and so does its program");
  NSString *sleep = [GWDesktopLaunchCommand([GWDesktopEntry entryAtPath:entry desktopID:nil],
                                            [[NSProcessInfo processInfo] environment]) firstObject];
  PASS(sleep != nil && [slate.executables containsObject:[sleep stringByResolvingSymlinksInPath]],
       "and it runs the program its Exec line names, found on PATH (%s)", [sleep UTF8String]);

  NSString *runner = [folder stringByAppendingPathComponent:@"runner.desktop"];
  Write(runner, @"[Desktop Entry]\nType=Application\nName=Runner\nExec=sh /opt/x/run.sh %U\n", YES);
  GWAppIdentity *script = [GWAppIdentity identityOfFile:runner];
  PASS([script.executables count] == 0 && ![script.classNames containsObject:@"sh"],
       "an entry that hands a file to a runner is not known by the runner");

  NSString *appImage = [folder stringByAppendingPathComponent:@"Claude-1.2.3-x86_64.AppImage"];
  Write(appImage, @"#!/bin/sh\n", YES);
  GWAppIdentity *packed = [GWAppIdentity identityOfFile:appImage];
  PASS([packed.classNames containsObject:@"claude"],
       "an AppImage is named without its version and processor");
  NSString *program = [folder stringByAppendingPathComponent:@"tool-bin"];
  Write(program, @"#!/bin/sh\n", YES);
  GWAppIdentity *tool = [GWAppIdentity identityOfFile:program];
  PASS([tool.classNames containsObject:@"toolbin"] &&
           [tool.executables containsObject:[program stringByResolvingSymlinksInPath]],
       "a program file is named and run as itself");
  PASS([GWAppIdentity identityOfFile:nil] == nil, "no file, no identity");
  END_SET("S-DOCK-070 what a file in the Dock starts")

#if defined(__linux__) || defined(__FreeBSD__) || defined(__DragonFly__)
  START_SET("S-DOCK-070 a wrapper that forks the real program and goes away")
  NSString *launchID = [NSString stringWithFormat:@"t-%d-1", (int)getpid()];
  NSMutableDictionary *environment =
      [[[[NSProcessInfo processInfo] environment] mutableCopy] autorelease];
  [environment setObject:launchID forKey:GWLaunchIDVariable];
  NSTask *wrapper = [[[NSTask alloc] init] autorelease];
  [wrapper setLaunchPath:@"/bin/sh"];
  [wrapper setArguments:@[ @"-c", @"sleep 30 & exit 0" ]];
  [wrapper setEnvironment:environment];
  [wrapper launch];
  int wrapperPid = [wrapper processIdentifier];
  [wrapper waitUntilExit];
  int real = WaitForLaunch(launchID);
  PASS(real > 0 && real != wrapperPid, "the forked program is found by its launch ID");
  PASS([GWEnvironmentValueOfProcess(real, GWLaunchIDVariable) isEqualToString:launchID],
       "it inherited the launch ID");
  GWRunningProgram *running = [GWRunningProgram programWithClass:@"Zebra"
                                                        instance:@"zebra"
                                                            pids:Set(@(real), nil)
                                                            tree:[GWProcessTree currentTree]];
  PASS([running.launchIDs containsObject:launchID], "the program's launch is read");
#if defined(__linux__)
  NSString *sleepFile = [[GWProcessTree executableOfProcess:real] stringByResolvingSymlinksInPath];
  PASS(sleepFile != nil && [running.executables containsObject:sleepFile],
       "and the program file it runs");
#endif
  GWAppIdentity *kept =
      [[[GWAppIdentity alloc] initWithPath:@"/apps/wrapper.desktop"
                                classNames:Set(@"wrapper", nil)
                               executables:Set(@"/apps/wrapper.sh", nil)] autorelease];
  PASS(GWAppIdentityMatch(kept, running, wrapperPid, launchID) == GWAppMatchLaunch,
       "so its windows belong to the tile that launched the wrapper");
  PASS(GWProcessOfLaunch(@"no-such-launch", (int)getuid()) == 0, "an unknown launch has none");
  if (real > 0) {
    kill(real, SIGTERM);
  }
  END_SET("S-DOCK-070 a wrapper that forks the real program and goes away")
#endif

  [[NSFileManager defaultManager] removeItemAtPath:folder error:NULL];
  [pool release];
  return 0;
}
