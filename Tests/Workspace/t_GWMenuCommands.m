/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-or-later
 */

/* Open in Terminal folder choice, Option counterparts of the Go menu and
 * the application a typed Open With name stands for. Headless. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "GWMenuCommands.h"
#import "GWModifierState.h"

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *tag = [NSString stringWithFormat: @"gwmenucommands-%d", (int)getpid()];
  NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent: tag];
  NSString *folder = [root stringByAppendingPathComponent: @"folder"];
  NSString *file = [folder stringByAppendingPathComponent: @"a.txt"];
  NSString *other = [root stringByAppendingPathComponent: @"other"];
  NSString *missing = [root stringByAppendingPathComponent: @"missing"];

  [fm removeFileAtPath: root handler: nil];
  [fm createDirectoryAtPath: folder withIntermediateDirectories: YES attributes: nil error: NULL];
  [fm createDirectoryAtPath: other withIntermediateDirectories: YES attributes: nil error: NULL];
  [@"x" writeToFile: file atomically: NO encoding: NSUTF8StringEncoding error: NULL];

  /* Terminal folder */
  PASS_EQUAL(GWTerminalFolderForPaths([NSArray arrayWithObject: folder], other), folder,
             "a selected folder is where the shell starts");
  PASS_EQUAL(GWTerminalFolderForPaths([NSArray arrayWithObject: file], other), folder,
             "a selected file gives its folder");
  PASS_EQUAL(GWTerminalFolderForPaths([NSArray arrayWithObjects: file, other, nil], other), folder,
             "the first selected item decides");
  PASS_EQUAL(GWTerminalFolderForPaths(nil, other), other,
             "no selection gives the folder shown");
  PASS_EQUAL(GWTerminalFolderForPaths([NSArray array], other), other,
             "an empty selection gives the folder shown");
  PASS(GWTerminalFolderForPaths(nil, nil) == nil, "nothing to go by gives nothing");
  PASS(GWTerminalFolderForPaths(nil, missing) == nil, "a folder that is gone gives nothing");
  PASS(GWTerminalFolderForPaths([NSArray arrayWithObject: [missing stringByAppendingPathComponent: @"x"]], other) == nil,
       "a selected item whose folder is gone is refused, not replaced by the shown folder");

  /* Go counterparts */
  PASS_EQUAL(GWGoPathForPlace(GWGoPlaceHome, NO), NSHomeDirectory(), "Home is the home folder");
  PASS_EQUAL(GWGoPathForPlace(GWGoPlaceHome, YES), @"/", "Option-Home is the computer root");
  PASS_EQUAL(GWGoPathForPlace(GWGoPlaceComputer, NO), @"/", "Computer is the root");
  PASS_EQUAL(GWGoPathForPlace(GWGoPlaceComputer, YES), NSHomeDirectory(),
             "Option-Computer is the home folder");
  {
    NSString *sys = GWGoPathForPlace(GWGoPlaceApplications, NO);
    NSString *usr = GWGoPathForPlace(GWGoPlaceApplications, YES);

    PASS(sys != nil && usr != nil && [sys isEqual: usr] == NO,
         "Applications and its Option counterpart differ");
    PASS([usr hasPrefix: NSHomeDirectory()], "the counterpart of Applications is the user's");
    PASS([sys hasPrefix: NSHomeDirectory()] == NO, "Applications is not under the home folder");
  }
  PASS(GWGoPathForPlace(@"Nowhere", YES) == nil, "an unknown place has no path");

  /* Sidebar places swap like their Go items */
  PASS_EQUAL(GWCounterpartOfPath(NSHomeDirectory()), @"/", "the home folder swaps to the root");
  PASS_EQUAL(GWCounterpartOfPath([NSHomeDirectory() stringByAppendingString: @"/"]), @"/",
             "a trailing slash does not hide the home folder");
  PASS_EQUAL(GWCounterpartOfPath(@"/"), NSHomeDirectory(), "the root swaps to the home folder");
  PASS_EQUAL(GWCounterpartOfPath(GWGoPathForPlace(GWGoPlaceApplications, YES)),
             GWGoPathForPlace(GWGoPlaceApplications, NO),
             "the user's Applications swaps to the system's");
  PASS(GWCounterpartOfPath([NSHomeDirectory() stringByAppendingPathComponent: @"Documents"]) == nil,
       "Documents has no counterpart");

  /* The Option keys follow GNUstep's own defaults, not one X modifier */
  {
    NSUserDefaults *d = [[NSUserDefaults alloc] init];

    /* Only a private domain is searched, so the tester's own settings do not
     * leak in. */
    [d setSearchList: [NSArray arrayWithObject: @"GWOptionTest"]];
    [d setVolatileDomain: [NSDictionary dictionary] forName: @"GWOptionTest"];
    PASS_EQUAL(GWOptionKeysymNames(d), [NSArray arrayWithObject: @"Alt_R"],
               "unset, Option is libs-back's default Alt_R");
    [d removeVolatileDomainForName: @"GWOptionTest"];
    [d setVolatileDomain: [NSDictionary dictionaryWithObjectsAndKeys:
                            @"Alt_R", @"GSFirstAlternateKey",
                            @"Super_L", @"GSSecondAlternateKey", nil]
                 forName: @"GWOptionTest"];
    PASS_EQUAL(GWOptionKeysymNames(d), ([NSArray arrayWithObjects: @"Alt_R", @"Super_L", nil]),
               "both configured Option keys count");
    [d removeVolatileDomainForName: @"GWOptionTest"];
    [d setVolatileDomain: [NSDictionary dictionaryWithObjectsAndKeys:
                            @"Super_L", @"GSFirstAlternateKey",
                            @"Super_L", @"GSSecondAlternateKey", nil]
                 forName: @"GWOptionTest"];
    PASS_EQUAL(GWOptionKeysymNames(d), [NSArray arrayWithObject: @"Super_L"],
               "the same key twice counts once");
    [d release];
  }

  /* The Option form of a Go shortcut finds its item: Command-Shift-H is
   * "H" with Command; Shift is part of the key, not the mask. */
  /* NSMenu creates its panel, which needs NSApp and so a display. */
  if (getenv("DISPLAY") == NULL)
    {
      printf("no DISPLAY, skipping the Go shortcut lookup\n");
    }
  else
  {
    NSMenu *menu;
    NSMenu *go;
    NSMenuItem *home;

    [NSApplication sharedApplication];
    menu = [[NSMenu alloc] initWithTitle: @"Main"];
    go = [[NSMenu alloc] initWithTitle: @"Go"];
    [[menu addItemWithTitle: @"Go" action: NULL keyEquivalent: @""] setSubmenu: go];
    home = (NSMenuItem *)[go addItemWithTitle: @"Home" action: NSSelectorFromString(@"goToHome:")
                  keyEquivalent: @"H"];
    [go addItemWithTitle: @"Recents" action: NSSelectorFromString(@"goToRecents:")
           keyEquivalent: @"F"];
    PASS(GWOptionCounterpartItem(menu, @"H", NSCommandKeyMask) == home,
         "Command-Option-Shift-H finds Home inside the Go submenu");
    PASS(GWOptionCounterpartItem(menu, @"H", NSCommandKeyMask | NSControlKeyMask) == nil,
         "a different Control state is another shortcut");
    PASS(GWOptionCounterpartItem(menu, @"F", NSCommandKeyMask) == nil,
         "an item without an Option counterpart is not taken");
    [go release];
    [menu release];
  }

  /* Typed application names */
  {
    NSString *(^lookup)(NSString *) = ^NSString *(NSString *n) {
      return [n isEqual: @"Edit"] ? @"/Apps/Edit.app" : nil;
    };

    PASS_EQUAL(GWApplicationPathForTypedName(@"Edit", lookup), @"/Apps/Edit.app",
               "a plain name is looked up");
    PASS_EQUAL(GWApplicationPathForTypedName(@"  Edit.app \n", lookup), @"/Apps/Edit.app",
               "blanks and .app are dropped");
    PASS(GWApplicationPathForTypedName(@"Nothing", lookup) == nil, "unknown name gives nothing");
    PASS(GWApplicationPathForTypedName(@"   ", lookup) == nil, "blank gives nothing");
    PASS_EQUAL(GWApplicationPathForTypedName(folder, lookup), folder,
               "an existing absolute path is taken as it is");
    PASS(GWApplicationPathForTypedName(missing, lookup) == nil,
         "a path that does not exist gives nothing, the lookup is not asked");
  }

  [fm removeFileAtPath: root handler: nil];
  [arp release];
  return 0;
}
