/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* wtpdrive - drives a running Workspace over the test protocol (WTP) for
 * the perf harness (Tools/ab/deep.py).
 *
 * The commands are given as arguments and separated by "--"; they run in
 * order and each prints one line of key=value pairs: the command, ok, the
 * milliseconds the call took, and what the command answers (window=N for
 * open).  A timestamp of the monotonic clock (as Python's time.monotonic
 * reads it) is printed with every line so the harness can place the calls
 * on its own time line.
 *
 *   open PATH                 open a folder window
 *   view WIN TYPE             icon, list or column
 *   option WIN NAME VALUE     a view option; VALUE is a property list when
 *                             it starts with ( or {
 *   frame WIN X Y W H         window frame, screen coordinates
 *   close WIN
 *   closeviewers              close every viewer window
 *   select WIN NAME[,NAME...]
 *   keys WIN TEXT             type TEXT into the window
 *   menu PATH                 "Edit > Select All"
 *   idle SECONDS              wait until the application is idle
 *   windows                   one line per window: number, kind, viewType, path
 *   count WIN                 number of items the window shows
 */

#import <Foundation/Foundation.h>
#include <time.h>

#import "WTPClient.h"

static double Now(void)
{
  struct timespec ts;

  clock_gettime(CLOCK_MONOTONIC, &ts);
  return (double)ts.tv_sec + (double)ts.tv_nsec / 1e9;
}

static NSNumber *WindowArg(NSArray *args, NSUInteger index)
{
  return [NSNumber numberWithInteger:[[args objectAtIndex:index] integerValue]];
}

static id ValueArg(NSString *text)
{
  if ([text hasPrefix:@"("] || [text hasPrefix:@"{"]) {
    return [text propertyList];
  }
  return text;
}

static void PrintWindows(id<WTP> app, BOOL closeViewers)
{
  NSArray *all = [app windows];
  NSUInteger i;

  for (i = 0; i < [all count]; i++) {
    NSDictionary *w = WTPPlain([all objectAtIndex:i]);
    NSString *kind = [w objectForKey:WTPWindowKind];

    if (closeViewers) {
      if ([kind isEqual:WTPKindViewer]) {
        [app closeWindow:[w objectForKey:WTPWindowNumber]];
      }
      continue;
    }
    printf("window number=%ld kind=%s viewType=%s path=%s\n",
           (long)[[w objectForKey:WTPWindowNumber] integerValue], [kind UTF8String],
           [[[w objectForKey:WTPWindowViewType] description] UTF8String],
           [[[w objectForKey:WTPWindowPath] description] UTF8String]);
  }
}

/* Runs one command; returns NO when its arguments do not fit. */
static BOOL RunCommand(WTPClient *client, NSArray *args)
{
  id<WTP> app = [client app];
  NSString *name = [args objectAtIndex:0];
  NSUInteger count = [args count];
  NSDictionary *answer = nil;
  NSString *extra = @"";
  double start = Now();
  BOOL ok = YES;

  if ([name isEqual:@"open"] && count == 2) {
    answer = [app openFolder:[args objectAtIndex:1] newBrowser:NO];
    extra = [NSString
        stringWithFormat:@" window=%ld", (long)[[answer objectForKey:WTPKeyWindow] integerValue]];
  }
  else if ([name isEqual:@"view"] && count == 3) {
    answer = [app setViewType:[args objectAtIndex:2] ofWindow:WindowArg(args, 1)];
  }
  else if ([name isEqual:@"option"] && count == 4) {
    answer = [app setViewOption:[args objectAtIndex:2]
                        toValue:ValueArg([args objectAtIndex:3])
                       ofWindow:WindowArg(args, 1)];
  }
  else if ([name isEqual:@"frame"] && count == 6) {
    NSRect frame =
        NSMakeRect([[args objectAtIndex:2] doubleValue], [[args objectAtIndex:3] doubleValue],
                   [[args objectAtIndex:4] doubleValue], [[args objectAtIndex:5] doubleValue]);

    answer = [app setFrame:NSStringFromRect(frame) ofWindow:WindowArg(args, 1)];
  }
  else if ([name isEqual:@"close"] && count == 2) {
    answer = [app closeWindow:WindowArg(args, 1)];
  }
  else if ([name isEqual:@"closeviewers"] && count == 1) {
    PrintWindows(app, YES);
  }
  else if ([name isEqual:@"select"] && count == 3) {
    answer = [app selectItems:[[args objectAtIndex:2] componentsSeparatedByString:@","]
                     inWindow:WindowArg(args, 1)];
  }
  else if ([name isEqual:@"keys"] && count == 3) {
    answer = [app typeKeys:[args objectAtIndex:2] inWindow:WindowArg(args, 1)];
  }
  else if ([name isEqual:@"menu"] && count == 2) {
    answer = [app performMenuItem:[args objectAtIndex:1]];
  }
  else if ([name isEqual:@"idle"] && count == 2) {
    ok = [client waitUntilIdle:[[args objectAtIndex:1] doubleValue]];
  }
  else if ([name isEqual:@"windows"] && count == 1) {
    PrintWindows(app, NO);
  }
  else if ([name isEqual:@"count"] && count == 2) {
    extra =
        [NSString stringWithFormat:@" items=%lu",
                                   (unsigned long)[[app itemsInWindow:WindowArg(args, 1)] count]];
  }
  else {
    fprintf(stderr, "wtpdrive: bad command %s\n", [[args description] UTF8String]);
    return NO;
  }
  if (answer != nil) {
    ok = [WTPClient succeeded:answer];
    if (!ok) {
      extra = [extra
          stringByAppendingFormat:@" error=%@", [[[answer objectForKey:WTPKeyError] description]
                                                    stringByReplacingOccurrencesOfString:@" "
                                                                              withString:@"_"]];
    }
  }
  printf("cmd=%s ok=%d ms=%.1f at=%.4f%s\n", [name UTF8String], ok ? 1 : 0,
         (Now() - start) * 1000.0, Now(), [extra UTF8String]);
  fflush(stdout);
  return YES;
}

int main(int argc, char **argv)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSMutableArray *command = [NSMutableArray array];
  WTPClient *client = nil;
  int status = 0;
  int i;

  NS_DURING
  {
    client = [WTPClient connectWithTimeout:30.0];
  }
  NS_HANDLER
  {
    client = nil;
  }
  NS_ENDHANDLER
  if (client == nil) {
    fprintf(stderr, "wtpdrive: no application answers the test protocol\n");
    return 2;
  }
  for (i = 1; i <= argc && status == 0; i++) {
    if (i < argc && strcmp(argv[i], "--") != 0) {
      [command addObject:[NSString stringWithUTF8String:argv[i]]];
      continue;
    }
    if ([command count] > 0) {
      NS_DURING
      {
        status = RunCommand(client, command) ? 0 : 2;
      }
      NS_HANDLER
      {
        fprintf(stderr, "wtpdrive: %s: %s\n", [[command objectAtIndex:0] UTF8String],
                [[localException reason] UTF8String]);
        status = 1;
      }
      NS_ENDHANDLER
      [command removeAllObjects];
    }
  }
  [pool release];
  return status;
}
