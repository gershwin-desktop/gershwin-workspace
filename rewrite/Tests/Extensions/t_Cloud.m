/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Cloud extension's rules (S-EXT-201 to S-EXT-209): Cloud Storage is
 * on only with its settings file, the daemon is started without the
 * password on the command line and only on this computer, storages open
 * on folders of their own, and the submenu offers what the storages
 * allow.  No daemon and no network is needed. */

#import "../Platform/ApplicationTestSupport.h"
#import "CloudRCClient.h"
#include "GWCloudRules.m"
#import "Testing.h"

static NSArray *Titles(NSMenu *menu)
{
  NSMutableArray *titles = [NSMutableArray array];
  for (NSMenuItem *item in [menu itemArray]) {
    [titles addObject:[item isSeparatorItem] ? @"-" : [item title]];
  }
  return titles;
}

static NSMenuItem *Item(NSMenu *menu, NSString *title)
{
  return [menu itemAtIndex:[menu indexOfItemWithTitle:title]];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("settings and daemon")
  NSString *settings = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_Cloud-%d.plist", getpid()]];
  PASS([CloudRCClient clientWithSettingsAtPath:settings] == nil,
       "without the settings file Cloud Storage is off");
  NSDictionary *stored =
      @{ @"URL" : @"http://127.0.0.1:5573/", @"User" : @"gershwin", @"Password" : @"s3cret" };
  [stored writeToFile:settings atomically:NO];
  PASS([CloudRCClient clientWithSettingsAtPath:settings] != nil,
       "with the settings file Cloud Storage is on");
  [[NSFileManager defaultManager] removeItemAtPath:settings error:NULL];

  NSArray *arguments = nil;
  NSDictionary *environment = nil;
  PASS(GWCloudDaemonLaunch(stored, &arguments, &environment), "the daemon can be started");
  NSString *log =
      [NSHomeDirectory() stringByAppendingPathComponent:@".cache/rclone/gershwin-rcd.log"];
  PASS_EQUAL(arguments, (@[ @"rcd", @"--rc-addr", @"127.0.0.1:5573", @"--log-file", log ]),
             "rclone serves remote control at the stored address");
  PASS_EQUAL(GWCloudDaemonLog(), log,
             "S-EXT-204 it writes its log where the Sharing preferences say to look");
  PASS([[environment objectForKey:@"RCLONE_RC_USER"] isEqualToString:@"gershwin"] &&
           [[environment objectForKey:@"RCLONE_RC_PASS"] isEqualToString:@"s3cret"],
       "user and password go in the environment");
  PASS(![[arguments componentsJoinedByString:@" "] containsString:@"s3cret"],
       "the password is never on the command line");
  PASS(GWCloudDaemonLaunch(@{ @"URL" : @"http://localhost/", @"User" : @"u", @"Password" : @"p" },
                           &arguments, &environment) &&
           [[arguments objectAtIndex:2] isEqualToString:@"localhost:5572"],
       "without a port, rclone's default port");
  PASS(!GWCloudDaemonLaunch(
           @{ @"URL" : @"http://192.0.2.7:5572/", @"User" : @"u", @"Password" : @"p" }, &arguments,
           &environment),
       "a daemon is never started for another computer");
  PASS(!GWCloudDaemonLaunch(@{ @"URL" : @"http://127.0.0.1:5572/" }, &arguments, &environment),
       "nor without user and password");
  PASS_EQUAL(GWCloudMountFolder(@"/home/u/Cloud", @"Work Drive"), @"/home/u/Cloud/Work Drive",
             "a storage opens on a folder of its own name");
  PASS(CloudRCIsValidRemoteName(@"Work Drive") && !CloudRCIsValidRemoteName(@"-x") &&
           !CloudRCIsValidRemoteName(@"a/b"),
       "storage names follow rclone's rule");
  END_SET("settings and daemon")

  START_SET("S-EXT-209 the folder watched for the settings file")
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *top = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_Cloud-watch-%d", getpid()]];
  NSString *folder = [top stringByAppendingPathComponent:@"config/rclone"];
  NSString *file = [folder stringByAppendingPathComponent:@"gershwin-rc.plist"];
  [fm createDirectoryAtPath:top withIntermediateDirectories:YES attributes:nil error:NULL];
  PASS_EQUAL(GWCloudWatchedFolder(file), top,
             "while the settings folder is missing, its nearest existing ancestor is watched");
  [fm createDirectoryAtPath:[top stringByAppendingPathComponent:@"config"]
      withIntermediateDirectories:YES
                       attributes:nil
                            error:NULL];
  PASS_EQUAL(GWCloudWatchedFolder(file), [top stringByAppendingPathComponent:@"config"],
             "the watch moves down as the folders are made");
  [fm createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
  PASS_EQUAL(GWCloudWatchedFolder(file), folder, "then the settings folder itself is watched");
  /* A file where the folder should be is no folder to watch. */
  [fm removeItemAtPath:folder error:NULL];
  [@"x" writeToFile:folder atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  PASS_EQUAL(GWCloudWatchedFolder(file), [top stringByAppendingPathComponent:@"config"],
             "a file in the place of a folder is skipped");
  [fm removeItemAtPath:top error:NULL];
  END_SET("S-EXT-209 the folder watched for the settings file")

  START_SET("submenu")
  /* Menus are windows in this toolkit, so they need the application and
   * a display: a private one. */
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }

  NSMenu *none = GWCloudSubmenu(@[], @{}, nil);
  PASS_EQUAL(Titles(none), (@[ @"Copy to", @"Open", @"-", @"Add Storage...", @"Remove Storage" ]),
             "without storages: no Disconnect");
  PASS(![Item(none, @"Copy to") isEnabled] && ![Item(none, @"Open") isEnabled] &&
           ![Item(none, @"Remove Storage") isEnabled] && [Item(none, @"Add Storage...") isEnabled],
       "and only Add Storage is enabled");

  NSMenu *menu = GWCloudSubmenu(@[ @"Box", @"Work" ], @{ @"Work" : @"/home/u/Cloud/Work" }, nil);
  PASS_EQUAL(Titles(menu),
             (@[ @"Copy to", @"Open", @"Disconnect", @"-", @"Add Storage...", @"Remove Storage" ]),
             "with an open storage: Disconnect");
  NSMenu *copy = [Item(menu, @"Copy to") submenu];
  PASS_EQUAL(Titles(copy), (@[ @"Box", @"Work" ]), "every storage can be copied to");
  PASS([[copy itemAtIndex:1] action] == @selector(copyToRemote:) &&
           [[[copy itemAtIndex:1] representedObject] isEqualToString:@"Work"],
       "an item names its storage");
  NSMenu *open = [Item(menu, @"Open") submenu];
  PASS([[open itemAtIndex:1] state] == NSOnState && [[open itemAtIndex:0] state] == NSOffState,
       "an open storage is checked");
  PASS_EQUAL(Titles([Item(menu, @"Disconnect") submenu]), (@[ @"Work" ]),
             "only open storages can be disconnected");
  PASS([[[Item(menu, @"Remove Storage") submenu] itemAtIndex:0] action] == @selector(removeRemote:),
       "every storage can be removed");
  END_SET("submenu")
  /* The application holds the display open until it exits, and Xlib ends
   * a process whose server goes away; so the server is only told to go. */
  if (privateServer != nil) {
    kill([privateServer processIdentifier], SIGTERM);
  }

  [pool release];
  return 0;
}
