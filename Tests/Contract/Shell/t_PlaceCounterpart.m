/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_PlaceCounterpart.m - Option on a Go item goes to the same place of the
 * other domain, SYSTEM against USER (S-VIEW-363, Q-B-0038, Q-B-0245): Home
 * and Computer swap, and so do the system and the user Applications
 * folders.  The menu sends no modifier flags, so the key is held down on
 * the X side with xdotool while the item is performed. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"

static NSString *DomainApplications(NSSearchPathDomainMask domain)
{
  return [NSSearchPathForDirectoriesInDomains(NSApplicationDirectory, domain, YES) firstObject];
}

/* The folder the only viewer shows after Go item item is performed with
 * Option held or not; nil when no single viewer appeared. */
static NSString *Go(WTPClient *client, NSString *item, BOOL option)
{
  NSArray *viewers = ShWindowsOfKind(client, WTPKindViewer);
  NSUInteger i;
  NSString *shown = nil;
  NSDate *deadline;

  for (i = 0; i < [viewers count]; i++)
    {
      [client.app closeWindow: [[viewers objectAtIndex: i] objectForKey: WTPWindowNumber]];
    }
  [client waitUntilIdle: 10.0];
  if (option)
    {
      ShX(@"keydown Alt_R");
      [NSThread sleepForTimeInterval: 0.3];
    }
  ShPlain([client.app performMenuItem: [@"Go > " stringByAppendingString: item]]);
  [client waitUntilIdle: 10.0];
  if (option)
    {
      ShX(@"keyup Alt_R");
    }
  deadline = [NSDate dateWithTimeIntervalSinceNow: 5.0];
  do
    {
      viewers = ShWindowsOfKind(client, WTPKindViewer);
      if ([viewers count] == 1)
        {
          shown = [[[viewers objectAtIndex: 0] objectForKey: WTPWindowPath]
              stringByResolvingSymlinksInPath];
          break;
        }
      [NSThread sleepForTimeInterval: 0.1];
    }
  while ([deadline timeIntervalSinceNow] > 0);
  return shown;
}

static BOOL Is(NSString *shown, NSString *expected)
{
  return shown != nil && [shown isEqual: [expected stringByResolvingSymlinksInPath]];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("option goes to the other domain")
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *home = ShHome();
    NSString *user = DomainApplications(NSUserDomainMask);
    NSString *system = DomainApplications(NSSystemDomainMask);
    BOOL folder = NO;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    [fm createDirectoryAtPath: user withIntermediateDirectories: YES attributes: nil error: NULL];
    if (![fm fileExistsAtPath: system isDirectory: &folder] || !folder)
      {
        SKIP("the system Applications folder does not exist")
      }

    PASS(Is(Go(client, @"Home", NO), home), "S-VIEW-363 Go > Home opens the home folder")
    PASS(Is(Go(client, @"Computer", NO), @"/"), "S-VIEW-363 Go > Computer opens the root folder")
    PASS(Is(Go(client, @"Applications", NO), system),
         "S-VIEW-363 Go > Applications opens the SYSTEM Applications folder")
    PASS(Is(Go(client, @"Home", YES), @"/"),
         "S-VIEW-363 Option on Go > Home opens Computer (Q-B-0038)")
    PASS(Is(Go(client, @"Computer", YES), home),
         "S-VIEW-363 Option on Go > Computer opens Home (Q-B-0038)")
    PASS(Is(Go(client, @"Applications", YES), user),
         "S-VIEW-363 Option on Go > Applications opens the USER Applications folder")
    PASS(Is(Go(client, @"Desktop", YES), [home stringByAppendingPathComponent: @"Desktop"]),
         "S-VIEW-363 Option on an item with no counterpart opens it as it is")
    PASS(Is(Go(client, @"Home", NO), home),
         "S-VIEW-363 the key is up again afterwards: Home opens Home")
    ShX(@"keyup Alt_R");
  END_SET("option goes to the other domain")
  [pool release];
  return 0;
}
