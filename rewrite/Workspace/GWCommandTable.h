/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The one table that describes the menus: title, key equivalent, action
 * and tag of every command, by its English menu path.  The menu bar and the
 * context menus are built from it and the test protocol finds items by
 * their "Menu > Item" path in the result, so they cannot disagree.  Which
 * object performs and validates a command is the responder chain's
 * business (PLAN 7.2), not the table's. */

#import <AppKit/AppKit.h>

/* Tags of the Sort By and Clean Up By items: a GWSortKey, or none. */
enum { GWCommandTagNone = -1 };

/* (T-039) The pages the Help menu opens, by tag (S-DESK-048). */
enum { GWHelpLinkGershwin = 0, GWHelpLinkFeedback = 1, GWHelpLinkLegal = 2 };

@interface GWCommand : NSObject
/* "View > Sort By" for an item of that submenu. */
@property (nonatomic, readonly, copy) NSString *menuPath;
@property (nonatomic, readonly, copy) NSString *title; /* "-" is a separator */
@property (nonatomic, readonly, copy) NSString *keyEquivalent;
@property (nonatomic, readonly) NSUInteger modifiers;
@property (nonatomic, readonly) SEL action;
@property (nonatomic, readonly) NSInteger tag;
@end

@interface GWCommandTable : NSObject
+ (NSArray *)commands;
+ (NSMenu *)buildMainMenu;
/* The item of the installed main menu at the English path, or nil. */
+ (NSMenuItem *)menuItemAtPath:(NSString *)path;
/* The same, with every item of each menu on the way validated first: an
 * item whose title follows the selection (File > Compress) is found by the
 * title it has now, not by the one the last validation left it with. */
+ (NSMenuItem *)menuItemAtPath:(NSString *)path validating:(BOOL (^)(NSMenuItem *item))validate;
/* Calls block for each item but separators of the menu at menuPath ("" for
 * the menu bar) with the item's path and what validate answered for it,
 * after validate has seen it, so that the path names the item by the title
 * it has now.  NO when there is no menu at menuPath. */
+ (BOOL)enumerateItemsUnder:(NSString *)menuPath
                 validating:(BOOL (^)(NSMenuItem *item))validate
                 usingBlock:(void (^)(NSMenuItem *item, NSString *path, BOOL enabled))block;
/* A menu item for the command at path, for a context menu; title may
 * replace the table's (a Compress item names what it compresses). */
+ (NSMenuItem *)itemForPath:(NSString *)path title:(NSString *)title;
/* The title of File > Compress for a selection: it names the one item, or
 * counts the several; plain "Compress" when nothing is selected. */
+ (NSString *)compressTitleForCount:(NSUInteger)count firstName:(NSString *)name;
/* The toolbar's Action menu: the same commands in the same order whatever
 * is selected, titled by the selection (count items, the first named
 * firstName), with no shortcuts shown.  The caller sets the targets. */
+ (NSMenu *)actionMenuForSelectionCount:(NSUInteger)count firstName:(NSString *)name;
@end
