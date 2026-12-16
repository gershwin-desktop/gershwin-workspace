/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The extension manager's rules (S-EXT-001 to S-EXT-013): which bundles
 * load in which order, which classes qualify, and that an extension that
 * raises leaves the menu and the icons as they were. */

#import "../Platform/PlatformTestSupport.h"
#include "GWExtensionRules.m"
#import "Testing.h"

@interface GoodExtension : NSObject <GWWorkspaceExtension>
@end

@implementation GoodExtension
- (BOOL)extensionCanHandlePaths:(NSArray *)paths
{
  return [[paths firstObject] hasSuffix:@".txt"];
}
- (void)extensionAppendToContextMenu:(NSMenu *)menu forPaths:(NSArray *)paths
{
  [menu addItemWithTitle:@"Good" action:@selector(description) keyEquivalent:@""];
}
- (NSImage *)extensionBadgeImageForPath:(NSString *)path
{
  return [[[NSImage alloc] initWithSize:NSMakeSize(8, 8)] autorelease];
}
- (NSInteger)extensionBadgeCountForPath:(NSString *)path
{
  return 3;
}
@end

@interface RaisingExtension : NSObject <GWWorkspaceExtension>
@end

@implementation RaisingExtension
- (BOOL)extensionCanHandlePaths:(NSArray *)paths
{
  return YES;
}
- (void)extensionAppendToContextMenu:(NSMenu *)menu forPaths:(NSArray *)paths
{
  [menu addItemWithTitle:@"Half" action:@selector(description) keyEquivalent:@""];
  [NSException raise:NSInternalInconsistencyException format:@"broken"];
}
- (NSImage *)extensionBadgeImageForPath:(NSString *)path
{
  [NSException raise:NSInternalInconsistencyException format:@"broken"];
  return nil;
}
@end

@interface SilentExtension : NSObject <GWWorkspaceExtension>
@end

@implementation SilentExtension
@end

@interface NotAnExtension : NSObject
@end

@implementation NotAnExtension
@end

static void MakeDir(NSString *path)
{
  [[NSFileManager defaultManager] createDirectoryAtPath:path
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
}

static NSArray *Titles(NSMenu *menu)
{
  NSMutableArray *titles = [NSMutableArray array];
  for (NSMenuItem *item in [menu itemArray]) {
    [titles addObject:[item isSeparatorItem] ? @"-" : [item title]];
  }
  return titles;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_Extensions-%d", getpid()]];
  NSString *user = [root stringByAppendingPathComponent:@"user"];
  NSString *system = [root stringByAppendingPathComponent:@"system"];

  START_SET("discovery")
  MakeDir([user stringByAppendingPathComponent:@"Zed.gwext"]);
  MakeDir([user stringByAppendingPathComponent:@"Git.gwext"]);
  MakeDir([user stringByAppendingPathComponent:@"Plain.bundle"]);
  [@"x" writeToFile:[user stringByAppendingPathComponent:@"File.gwext"] atomically:NO];
  MakeDir([system stringByAppendingPathComponent:@"Git.gwext"]);
  MakeDir([system stringByAppendingPathComponent:@"Cloud.gwext"]);
  MakeDir([system stringByAppendingPathComponent:@"Off.gwext"]);
  NSArray *found = GWExtensionBundlePaths(
      @[ user, [root stringByAppendingPathComponent:@"missing"], system ], @[ @"Off" ]);
  NSArray *expected = @[
    [system stringByAppendingPathComponent:@"Cloud.gwext"],
    [user stringByAppendingPathComponent:@"Git.gwext"],
    [user stringByAppendingPathComponent:@"Zed.gwext"]
  ];
  PASS_EQUAL(found, expected,
             "bundles sorted by name, the first folder wins a name, files and disabled skipped");
  PASS(
      [[[GWExtensionSearchFolders() lastObject] lastPathComponent] isEqualToString:@"Extensions"] &&
          [[GWExtensionSearchFolders() lastObject] rangeOfString:@"/WorkspaceNext/"].location !=
              NSNotFound,
      "extensions are looked for where only WorkspaceNext looks");
  PASS(GWExtensionClassIsUsable([GoodExtension class]) &&
           GWExtensionClassIsUsable([SilentExtension class]) &&
           !GWExtensionClassIsUsable([NotAnExtension class]) && !GWExtensionClassIsUsable(Nil),
       "only a class adopting the protocol is an extension");
  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  END_SET("discovery")

  START_SET("isolation")
  /* Menus are windows in this toolkit, so they need the application and
   * a display: a private one. */
  NSString *display = StartPrivateServer();
  if (display == nil) {
    SKIP("no Xvfb could start")
  }
  setenv("DISPLAY", [display UTF8String], 1);
  [NSApplication sharedApplication];
  NSMenu *menu = [[[NSMenu alloc] initWithTitle:@""] autorelease];
  NSString *failure = nil;
  GoodExtension *good = [[GoodExtension new] autorelease];
  RaisingExtension *raising = [[RaisingExtension new] autorelease];
  SilentExtension *silent = [[SilentExtension new] autorelease];

  [menu addItemWithTitle:@"Open" action:@selector(description) keyEquivalent:@""];
  PASS(GWExtensionAppendItems(good, menu, @[ @"/tmp/a.txt" ], &failure),
       "a working extension is called");
  PASS_EQUAL(Titles(menu), (@[ @"Open", @"-", @"Good" ]),
             "its items follow the application's after a separator");
  PASS(GWExtensionAppendItems(good, menu, @[ @"/tmp/a.png" ], &failure) &&
           [[menu itemArray] count] == 3,
       "an extension that declines adds nothing");
  PASS(!GWExtensionAppendItems(raising, menu, @[ @"/tmp/a.txt" ], &failure) && [failure length] > 0,
       "an extension that raises reports a failure");
  PASS_EQUAL(Titles(menu), (@[ @"Open", @"-", @"Good" ]),
             "and leaves nothing of its half-built items");
  PASS(GWExtensionAppendItems(silent, menu, @[ @"/tmp/a.txt" ], &failure) &&
           [[menu itemArray] count] == 3,
       "an extension without menu methods is skipped");

  NSMenu *empty = [[[NSMenu alloc] initWithTitle:@""] autorelease];
  GWExtensionAppendItems(good, empty, @[ @"/tmp/a.txt" ], &failure);
  PASS_EQUAL(Titles(empty), (@[ @"Good" ]), "no separator leads an empty menu");

  BOOL failed = NO;
  PASS(GWExtensionBadgeImage(good, @"/tmp/a", &failed) != nil && !failed &&
           GWExtensionBadgeCount(good, @"/tmp/a", &failed) == 3 && !failed,
       "badges are asked of the extension");
  PASS(GWExtensionBadgeImage(raising, @"/tmp/a", &failed) == nil && failed,
       "a badge call that raises shows no badge and is reported");
  failed = NO;
  PASS(GWExtensionBadgeImage(silent, @"/tmp/a", &failed) == nil &&
           GWExtensionBadgeCount(silent, @"/tmp/a", &failed) == 0 && !failed,
       "an extension without badge methods has none");
  END_SET("isolation")
  /* The application holds the display open until it exits, and Xlib ends
   * a process whose server goes away; so the server is only told to go. */
  if (privateServer != nil) {
    kill([privateServer processIdentifier], SIGTERM);
  }

  [pool release];
  return 0;
}
