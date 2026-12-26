/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-SHELL-160: the Info plist offers Open in Workspace to the Services
 * menu of every application, under the request service's name, so the
 * services cache lists it whichever of the two applications is installed
 * first, and the earlier application's users keep the entry they know. */

#import "Testing.h"
#import <Foundation/Foundation.h>

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("the Open in Workspace service entry")
  NSDictionary *info =
      [NSDictionary dictionaryWithContentsOfFile:@"../../Workspace/WorkspaceNextInfo.plist"];
  NSArray *services = [info objectForKey:@"NSServices"];
  NSDictionary *entry = [services count] == 1 ? [services objectAtIndex:0] : nil;
  NSDictionary *titles = [entry objectForKey:@"NSMenuItem"];
  NSArray *sendTypes = [entry objectForKey:@"NSSendTypes"];

  PASS(info != nil, "the Info plist reads");
  PASS(entry != nil, "it declares one service");
  PASS([[titles objectForKey:@"default"] isEqual:@"Open in Workspace"] &&
           [[titles objectForKey:@"English"] isEqual:@"Open in Workspace"],
       "the menu item is Open in Workspace");
  PASS([[titles objectForKey:@"German"] isEqual:@"In Workspace \u00f6ffnen"],
       "and has its German title");
  PASS([[entry objectForKey:@"NSMessage"] isEqual:@"openInWorkspace"] &&
           [[entry objectForKey:@"NSPortName"] isEqual:@"Workspace"],
       "it sends openInWorkspace:userData:error: to the name Workspace");
  PASS([sendTypes containsObject:@"NSStringPboardType"] &&
           [sendTypes containsObject:@"NSFilenamesPboardType"],
       "it takes a selected text or selected files");
  PASS([entry objectForKey:@"NSReturnTypes"] == nil, "and returns nothing to the caller");
  END_SET("the Open in Workspace service entry")
  [pool release];
  return 0;
}
