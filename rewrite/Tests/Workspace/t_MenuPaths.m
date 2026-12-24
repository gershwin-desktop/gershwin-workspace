/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Menu items by path, as the test protocol lists and performs them.  An
 * item such as File > Compress takes its title from the selection when it
 * is validated, and nothing else need have validated it since the
 * selection changed: the session's menu client validates only once a pass
 * of the run loop has ended, or not at all without a menu server.  So a
 * listing names each item by the title validation gives it, and a path
 * that names an item by that title finds it while the item still carries
 * the one it had before. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWCommandTable.h"
#import "Testing.h"

static NSString *Quoted(NSString *name)
{
  return [GWCommandTable compressTitleForCount:1 firstName:name];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("menu items by path")
  PASS(StartApplicationServer(), "an application can be created");
  [NSApp setMainMenu:[GWCommandTable buildMainMenu]];
  NSMenuItem *compress = [GWCommandTable menuItemAtPath:@"File > Compress"];
  PASS(compress != nil, "File > Compress is in the menu bar");

  /* Validation as the application's targets do it: Compress names the
   * selected item, and every item is enabled. */
  __block NSString *selected = @"goodfolder";
  BOOL (^validate)(NSMenuItem *) = ^BOOL(NSMenuItem *item) {
    if (sel_isEqual([item action], @selector(compress:))) {
      [item setTitle:Quoted(selected)];
    }
    return YES;
  };

  NSMutableArray *paths = [NSMutableArray array];
  NSMutableArray *states = [NSMutableArray array];
  BOOL found =
      [GWCommandTable enumerateItemsUnder:@"File"
                               validating:validate
                               usingBlock:^(NSMenuItem *item, NSString *path, BOOL enabled) {
                                 [paths addObject:path];
                                 [states addObject:@(enabled)];
                               }];
  NSString *named = [@"File > " stringByAppendingString:Quoted(@"goodfolder")];
  PASS(found && [paths containsObject:named] && ![paths containsObject:@"File > Compress"],
       "a listing names Compress by the title its validation gives it (%s)",
       [[paths description] UTF8String]);
  PASS([states count] == [paths count] && ![states containsObject:@NO],
       "and says what the validation answered for each item");
  PASS(![paths containsObject:@"File > "], "separators are not listed");
  PASS(![GWCommandTable enumerateItemsUnder:@"No Such Menu"
                                 validating:validate
                                 usingBlock:^(NSMenuItem *item, NSString *path, BOOL enabled){
                                 }],
       "a menu that is not there is said to be missing");

  /* The selection changes, and nothing validates the menu before the
   * item is asked for by its new title. */
  selected = @"badfolder";
  NSString *next = [@"File > " stringByAppendingString:Quoted(@"badfolder")];
  PASS([GWCommandTable menuItemAtPath:next] == nil,
       "unvalidated, the item still carries the title of the last selection");
  PASS([GWCommandTable menuItemAtPath:next validating:validate] == compress,
       "validated on the way, it is found by the title that names the selection");
  PASS([GWCommandTable menuItemAtPath:named validating:validate] == nil,
       "and no longer by the title of the selection before");
  PASS([GWCommandTable menuItemAtPath:@"File > Move to Trash" validating:validate] != nil,
       "an item with a fixed title is found as before");
  PASS([GWCommandTable menuItemAtPath:@"File > Nothing" validating:validate] == nil &&
           [GWCommandTable menuItemAtPath:@"Nowhere > Compress" validating:validate] == nil,
       "a path that names no item finds none");
  END_SET("menu items by path")
  [pool release];
  return 0;
}
