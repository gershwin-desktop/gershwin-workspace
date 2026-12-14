/* SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 *
 * t_ExecuteControllerCommand - the Open With and Run dialogs resolve what
 * the user typed: an application, an executable path, or the name of a
 * tool in $PATH. The tool search read a list of folders nothing ever set,
 * so a bare tool name such as "sh" never resolved in Open With.
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Testing.h"

#include "../../Workspace/Dialogs/ExecuteController.m"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  /* The nib is not needed to resolve a command. */
  ExecuteController *controller = [ExecuteController alloc];
  NSString *sh = [controller checkCommand: @"sh"];

  PASS([sh isAbsolutePath] && [[sh lastPathComponent] isEqual: @"sh"],
       "a tool name resolves to the tool in $PATH");
  PASS([[controller checkCommand: sh] isEqual: sh], "an executable path resolves to itself");
  PASS([[controller checkCommand: @"Some.app"] isEqual: @"Some.app"],
       "an application name is left to the launcher");
  PASS([controller checkCommand: @"no-such-tool-anywhere"] == nil, "an unknown name resolves to nothing");

  [pool release];
  return 0;
}
