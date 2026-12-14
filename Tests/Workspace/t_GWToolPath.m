/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* t_GWToolPath.m - the tools Workspace runs (fusermount, umount, lsblk,
 * xdg-open, sshfs, ...) were launched from fixed paths under /usr/bin or
 * looked up by running /usr/bin/which, so they were not found where a
 * system keeps them elsewhere: umount is /sbin/umount on FreeBSD and
 * OpenBSD, and lsblk is not /bin/lsblk everywhere. GWPathOfTool finds a
 * tool the way a command line does, in $PATH, and also in the system
 * directories that hold mount tools but are often missing from a desktop
 * session's $PATH. */

#import <Foundation/Foundation.h>
#import "Testing.h"

#include <stdlib.h>

#include "../../Workspace/GWToolPath.m"

static NSString *makeTool(NSString *dir, NSString *name, NSUInteger mode)
{
  NSString *path = [dir stringByAppendingPathComponent: name];

  [@"#!/bin/sh\n" writeToFile: path atomically: NO];
  [[NSFileManager defaultManager]
    setAttributes: [NSDictionary dictionaryWithObject: [NSNumber numberWithUnsignedInteger: mode]
                                               forKey: NSFilePosixPermissions]
     ofItemAtPath: path
            error: NULL];
  return path;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory()
    stringByAppendingPathComponent: [NSString stringWithFormat: @"t_GWToolPath-%d", getpid()]];
  NSString *first = [root stringByAppendingPathComponent: @"first"];
  NSString *second = [root stringByAppendingPathComponent: @"second"];
  NSString *pathValue;
  NSString *found;
  NSString *expected;

  [fm createDirectoryAtPath: first withIntermediateDirectories: YES attributes: nil error: NULL];
  [fm createDirectoryAtPath: second withIntermediateDirectories: YES attributes: nil error: NULL];
  makeTool(first, @"gwtool-plain", 0644);
  expected = makeTool(second, @"gwtool-plain", 0755);
  makeTool(second, @"gwtool-second", 0755);
  pathValue = [NSString stringWithFormat: @"%@::%@", first, second];
  setenv("PATH", [pathValue fileSystemRepresentation], 1);

  START_SET("GWPathOfTool")

  found = GWPathOfTool(@"gwtool-plain");
  PASS_EQUAL(found, expected,
             "a file in $PATH that is not executable is passed over for the next one");

  found = GWPathOfTool(@"gwtool-second");
  PASS_EQUAL(found, [second stringByAppendingPathComponent: @"gwtool-second"],
             "a tool in a later $PATH directory is found");

  PASS(GWPathOfTool(@"gwtool-missing") == nil, "a tool that is not installed is nil");

  PASS(GWPathOfTool(@"../first/gwtool-plain") == nil
         && GWPathOfTool(@"") == nil && GWPathOfTool(nil) == nil,
       "only a plain tool name is looked up");

  found = GWPathOfTool(@"sh");
  PASS(found != nil && [found isAbsolutePath] && [fm isExecutableFileAtPath: found],
       "sh is found in the system directories although $PATH does not list them");

  END_SET("GWPathOfTool")

  [fm removeItemAtPath: root error: NULL];
  [pool release];
  return 0;
}
