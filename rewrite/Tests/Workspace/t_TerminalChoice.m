/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Open in Terminal (S-PREF-402, Q-B-0085): which folder the terminal
 * starts in and which program runs, decided without a window. */

#include "GWTerminalChoice.m"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Q-B-0085 the folder Open in Terminal uses")
  PASS_EQUAL(GWTerminalFolder(@"/w", @[ @"/w/a" ], YES), @"/w/a",
             "one selected folder is the one opened");
  PASS_EQUAL(GWTerminalFolder(@"/w", @[ @"/w/f.txt" ], NO), @"/w",
             "a selected file leaves the window's folder");
  PASS_EQUAL(GWTerminalFolder(@"/w", @[ @"/w/a", @"/w/b" ], YES), @"/w",
             "two selected folders leave the window's folder");
  PASS_EQUAL(GWTerminalFolder(@"/w", @[], NO), @"/w", "no selection is the window's folder");
  END_SET("Q-B-0085 the folder Open in Terminal uses")

  START_SET("S-PREF-402 the terminal program")
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"tc-%d", (int)getpid()]];
  [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
  NSString *tool = [dir stringByAppendingPathComponent:@"myterm"];
  [@"#!/bin/sh\n" writeToFile:tool atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  [fm changeFileAttributes:[NSDictionary dictionaryWithObject:[NSNumber numberWithInt:0755]
                                                       forKey:NSFilePosixPermissions]
                    atPath:tool];
  NSString *plain = [dir stringByAppendingPathComponent:@"plain"];
  [@"x" writeToFile:plain atomically:NO encoding:NSUTF8StringEncoding error:NULL];

  PASS_EQUAL(GWTerminalProgram(@"sh"), GWFindTool(@"sh"), "a name is found on the search path");
  PASS([GWTerminalProgram(@"sh") isAbsolutePath], "and comes back as an absolute path");
  PASS_EQUAL(GWTerminalProgram(tool), tool, "an absolute path is used as it is");
  PASS(GWTerminalProgram(plain) == nil, "an absolute path that is not executable is refused");
  PASS(GWTerminalProgram(@"nosuchterm") == nil, "an unknown name is refused");
  NSString *found = GWFindTool(@"xterm");
  PASS(found == nil ? GWTerminalProgram(nil) == nil : [GWTerminalProgram(nil) isEqual:found],
       "no choice looks for xterm");
  PASS_EQUAL(GWTerminalProgramName(nil), @"xterm", "no choice names xterm");
  PASS_EQUAL(GWTerminalProgramName(@""), @"xterm", "an empty choice names xterm");
  PASS_EQUAL(GWTerminalProgramName(@"myterm"), @"myterm", "a chosen program keeps its name");
  [fm removeFileAtPath:dir handler:nil];
  END_SET("S-PREF-402 the terminal program")

  START_SET("S-PREF-402 the Terminal application")
  PASS(GWTerminalUsesApplication(NO, nil, YES), "with no choice the installed Terminal opens");
  PASS(GWTerminalUsesApplication(NO, @"xterm", YES), "and with the default choice of xterm");
  PASS(!GWTerminalUsesApplication(NO, @"myterm", YES),
       "a program the user chose runs in its place");
  PASS(GWTerminalUsesApplication(YES, @"myterm", YES), "unless the terminal service is asked for");
  PASS(!GWTerminalUsesApplication(YES, nil, NO), "a Terminal that is not installed is not asked");
  END_SET("S-PREF-402 the Terminal application")

  [pool release];
  return 0;
}
