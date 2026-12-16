/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The one table that describes the menus: title, key equivalent and action
 * of every command.  The menu bar is built from it and the test protocol
 * finds items by their "Menu > Item" path in the result, so the two cannot
 * disagree. */

#import <AppKit/AppKit.h>

@interface GWCommand : NSObject
@property (nonatomic, readonly, copy) NSString *menuTitle;
@property (nonatomic, readonly, copy) NSString *title;
@property (nonatomic, readonly, copy) NSString *keyEquivalent;
@property (nonatomic, readonly) NSUInteger modifiers;
@property (nonatomic, readonly) SEL action;
@end

@interface GWCommandTable : NSObject
+ (NSArray *)commands;
+ (NSMenu *)buildMainMenu;
/* The item of the installed main menu at the English path, or nil. */
+ (NSMenuItem *)menuItemAtPath:(NSString *)path;
@end
