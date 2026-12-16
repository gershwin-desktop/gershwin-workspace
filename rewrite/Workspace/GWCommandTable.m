/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWCommandTable.h"

@implementation GWCommand

- (instancetype)initWithMenu:(NSString *)menu
                       title:(NSString *)title
                         key:(NSString *)key
                   modifiers:(NSUInteger)modifiers
                      action:(SEL)action
{
  self = [super init];
  if (self != nil) {
    _menuTitle = [menu copy];
    _title = [title copy];
    _keyEquivalent = [key copy];
    _modifiers = modifiers;
    _action = action;
  }
  return self;
}

@end

@implementation GWCommandTable

+ (NSArray *)commands
{
  static NSArray *table;
  if (table == nil) {
    NSMutableArray *rows = [NSMutableArray array];
    struct {
      __unsafe_unretained NSString *menu;
      __unsafe_unretained NSString *title;
      __unsafe_unretained NSString *key;
      NSUInteger modifiers;
      const char *action;
    } spec[] = {
      {@"WorkspaceNext", @"Quit", @"q", NSCommandKeyMask, "terminate:"},
      {@"File", @"Close Window", @"w", NSCommandKeyMask, "closeViewerWindow:"},
      {@"Edit", @"Cut", @"x", NSCommandKeyMask, "cut:"},
      {@"Edit", @"Copy", @"c", NSCommandKeyMask, "copy:"},
      {@"Edit", @"Select All", @"a", NSCommandKeyMask, "selectAll:"},
      {@"View", @"as Icons", @"1", NSCommandKeyMask, "viewAsIcons:"},
      {@"View", @"as List", @"2", NSCommandKeyMask, "viewAsList:"},
      {@"View", @"Enter Full Screen", @"f", NSCommandKeyMask | NSControlKeyMask,
       "toggleViewerFullScreen:"},
    };
    for (size_t i = 0; i < sizeof(spec) / sizeof(spec[0]); i++) {
      [rows addObject:[[GWCommand alloc] initWithMenu:spec[i].menu
                                                title:spec[i].title
                                                  key:spec[i].key
                                            modifiers:spec[i].modifiers
                                               action:sel_registerName(spec[i].action)]];
    }
    table = [rows copy];
  }
  return table;
}

+ (NSMenu *)buildMainMenu
{
  NSMenu *main = [[NSMenu alloc] initWithTitle:@"Main Menu"];
  NSMutableDictionary *submenus = [NSMutableDictionary dictionary];
  for (GWCommand *command in [self commands]) {
    NSMenu *submenu = [submenus objectForKey:command.menuTitle];
    if (submenu == nil) {
      submenu = [[NSMenu alloc] initWithTitle:command.menuTitle];
      [submenus setObject:submenu forKey:command.menuTitle];
      NSMenuItem *top = (NSMenuItem *)[main addItemWithTitle:command.menuTitle action:NULL keyEquivalent:@""];
      [main setSubmenu:submenu forItem:top];
    }
    NSMenuItem *item = (NSMenuItem *)[submenu addItemWithTitle:command.title
                                          action:command.action
                                   keyEquivalent:command.keyEquivalent];
    [item setKeyEquivalentModifierMask:command.modifiers];
  }
  return main;
}

+ (NSMenuItem *)menuItemAtPath:(NSString *)path
{
  NSMenu *menu = [NSApp mainMenu];
  NSMenuItem *found = nil;
  for (NSString *title in [path componentsSeparatedByString:@" > "]) {
    found = (NSMenuItem *)[menu itemWithTitle:title];
    if (found == nil) {
      return nil;
    }
    menu = [found submenu];
  }
  return found;
}

@end
