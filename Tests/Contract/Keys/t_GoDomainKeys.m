/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_GoDomainKeys.m - the key equivalents of the Go places that have a
 * counterpart in the other domain, pressed as real keys (xdotool; Command
 * is the left Alt key, Option the right one): with Option held as well,
 * Shift-Command-A opens the USER Applications folder instead of the SYSTEM
 * one, Shift-Command-H opens Computer and Shift-Command-C opens Home; the
 * same keys without Option open the places themselves.  Option with the key
 * of an item that has no counterpart (Desktop, Utilities) is no key of the
 * menu and opens nothing.  The toolkit has to match the key to the menu
 * item although one more modifier is down.  S-VIEW-363, S-PLAT-403. */

#import "ViewersCommon.h"
#import "ShellHelpers.h"

static WTPClient *client;

static NSString *DomainApplications(NSSearchPathDomainMask domain)
{
  return [NSSearchPathForDirectoriesInDomains(NSApplicationDirectory, domain, YES) firstObject];
}

/* Closes every folder window, so that the next test starts as it found
 * the application: this one opens the places of both domains. */
static void CloseViewers(void)
{
  NSArray *viewers = ShWindowsOfKind(client, WTPKindViewer);
  NSUInteger i;

  for (i = 0; i < [viewers count]; i++)
    {
      [client.app closeWindow: [[viewers objectAtIndex: i] objectForKey: WTPWindowNumber]];
    }
  [client waitUntilIdle: 10.0];
}

/* Whether a folder window shows path after chord is pressed in a folder
 * window on start, with the right Alt key held when option. */
static BOOL KeyGoes(NSString *start, NSString *chord, BOOL option, NSString *path)
{
  NSNumber *w;
  BOOL shown;

  CloseViewers();
  w = VOpen(client, start, YES);
  if (w == nil || !VFocus(client, w))
    {
      return NO;
    }
  if (option)
    {
      ShX(@"keydown Alt_R");
      [NSThread sleepForTimeInterval: 0.3];
    }
  ShX([NSString stringWithFormat: @"key %@", chord]);
  [NSThread sleepForTimeInterval: 0.5];
  if (option)
    {
      ShX(@"keyup Alt_R");
    }
  [client waitUntilIdle: 20.0];
  shown = VPOLL(5.0, [VViewersShowing(client, path) count] > 0);
  return shown;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Option with the keys of the Go places")
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *home = ShHome();
    NSString *user = DomainApplications(NSUserDomainMask);
    NSString *system = DomainApplications(NSSystemDomainMask);
    NSString *desktop = [home stringByAppendingPathComponent: @"Desktop"];
    NSString *root, *start;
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
    root = VTempRoot(@"godomainkeys");
    start = VMkdir(root, @"start");

    PASS(KeyGoes(start, @"alt+shift+a", NO, system),
         "S-VIEW-363 Shift-Command-A opens the SYSTEM Applications folder")
    PASS(KeyGoes(start, @"alt+shift+a", YES, user),
         "S-VIEW-363 Option-Shift-Command-A opens the USER Applications folder")
    PASS(KeyGoes(start, @"alt+shift+h", NO, home), "S-VIEW-363 Shift-Command-H opens Home")
    PASS(KeyGoes(start, @"alt+shift+h", YES, @"/"),
         "S-VIEW-363 Option-Shift-Command-H opens Computer")
    PASS(KeyGoes(start, @"alt+shift+c", NO, @"/"), "S-VIEW-363 Shift-Command-C opens Computer")
    PASS(KeyGoes(start, @"alt+shift+c", YES, home),
         "S-VIEW-363 Option-Shift-Command-C opens Home")
    PASS(KeyGoes(start, @"alt+shift+d", NO, desktop), "S-VIEW-363 Shift-Command-D opens Desktop")
    PASS(!KeyGoes(start, @"alt+shift+d", YES, desktop),
         "S-VIEW-363 Option-Shift-Command-D, with no counterpart, is no key of the Go menu")
    PASS(!KeyGoes(start, @"alt+shift+u", YES, [system stringByAppendingPathComponent: @"Utilities"]),
         "S-VIEW-363 Option-Shift-Command-U, with no counterpart, is no key of the Go menu")
    PASS(KeyGoes(start, @"alt+shift+a", NO, system),
         "S-VIEW-363 the key is up again afterwards: Shift-Command-A opens the SYSTEM folder")
    ShX(@"keyup Alt_R");
    CloseViewers();
    VRemove(root);
  END_SET("Option with the keys of the Go places")
  [pool release];
  return 0;
}
