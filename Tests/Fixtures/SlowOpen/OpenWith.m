/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
/* OpenWith - asks the running Workspace to open files, one call after the
 * other as a selection is opened, and prints "<path> <result> <seconds>"
 * for each call.
 *
 *   OpenWith <application> <file>...    -openFile:withApplication:
 *   OpenWith -temp <file>...            -openTempFile:
 *   OpenWith -check yes                 only checks that Workspace answers
 *
 * It never starts a Workspace: without one that answers it exits 2. */
#import <AppKit/AppKit.h>

int main(int argc, const char **argv)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSArray *args = [[NSProcessInfo processInfo] arguments];
  NSString *wsName = @"Workspace";
  NSConnection *c;
  NSWorkspace *ws;
  BOOL temp;
  NSUInteger i;
  int status = 0;

  if ([args count] < 3) {
    fprintf(stderr, "usage: OpenWith <application>|-temp <file>... | -check yes\n");
    [pool release];
    return 64;
  }
  c = [NSConnection connectionWithRegisteredName:wsName host:@""];
  [c setRequestTimeout:5.0];
  [c setReplyTimeout:5.0];
  if (c == nil || [c rootProxy] == nil) {
    fprintf(stderr, "OpenWith: no running %s\n", [wsName UTF8String]);
    status = 2;
  }
  else if ([[args objectAtIndex:1] isEqual:@"-check"] == NO) {
    [[NSUserDefaults standardUserDefaults]
        registerDefaults:[NSDictionary dictionaryWithObject:wsName
                                                     forKey:@"GSWorkspaceApplication"]];
    ws = [NSWorkspace sharedWorkspace];
    temp = [[args objectAtIndex:1] isEqual:@"-temp"];
    for (i = 2; i < [args count]; i++) {
      NSString *path = [args objectAtIndex:i];
      NSDate *start = [NSDate date];
      BOOL ok =
          temp ? [ws openTempFile:path] : [ws openFile:path withApplication:[args objectAtIndex:1]];

      printf("%s %d %.3f\n", [path UTF8String], (int)ok, -[start timeIntervalSinceNow]);
      fflush(stdout);
    }
  }
  [pool release];
  return status;
}
