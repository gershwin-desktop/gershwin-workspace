/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The global shortcuts (S-SHELL-210 to S-SHELL-225): key combinations that
 * work whatever program has the focus, each running a command of the user.
 * The Alt key is the Command key of the desktop.  The manager reads the
 * table from the defaults, grabs the combinations through GWKeyGrabbing and
 * starts the command of a pressed one through the launcher, so a shortcut
 * program gets the environment of every program started for the user.
 * Main thread only. */

#import <Foundation/Foundation.h>

#import <GWPlatform/GWShortcuts.h>

/* The preferences pane's names (S-SHELL-221, S-SHELL-224): the defaults
 * domain that holds the table, the object and the names of its notices
 * on the distributed notification center. */
extern NSString *const GWGlobalShortcutsDomain;
extern NSString *const GWGlobalShortcutsNoticeObject;
extern NSString *const GWGlobalShortcutsChangedNotice;
extern NSString *const GWGlobalShortcutsDisableNotice;
extern NSString *const GWGlobalShortcutsEnableNotice;

@interface GWGlobalShortcuts : NSObject

/* The window system that grabs; the application passes a window server of
 * its own connection. */
- (instancetype)initWithGrabber:(id<GWKeyGrabbing>)grabber;

@property (nonatomic, readonly) GWShortcutPhase phase;
/* The combinations that are grabbed now. */
@property (nonatomic, readonly) NSArray *entries;
/* The lines of the table that are not in use, as GWShortcutRejection. */
@property (nonatomic, readonly) NSArray *rejections;

/* Where the table comes from: a dictionary from combination to command.
 * The default is the merge of the system and local plists with the user's
 * GlobalShortcuts domain over them, read through a fresh defaults object
 * so a table another process changed is not hidden by cached values
 * (Q-B-0034, S-SHELL-224). */
@property (nonatomic, copy) NSDictionary * (^tableProvider)(void);
/* What runs a command: the words of its line.  The default starts the
 * program through the launcher, found in the folders of PATH. */
@property (nonatomic, copy) void (^runner)(NSArray *words);

/* S-SHELL-217: Stopped to Running, grabbing the table.  NO, and Stopped,
 * when the window system cannot grab keys. */
- (BOOL)start;
/* S-SHELL-217: releases the grabs and ends. */
- (void)stop;
/* S-SHELL-218: Running to Suspended, with the grabs released, while a key
 * combination is recorded or a modal session runs. */
- (BOOL)suspend;
/* S-SHELL-218: Suspended to Running, grabbing again. */
- (BOOL)resume;
/* S-SHELL-219: reads the table; only when a pair changed are the grabs
 * made again.  A Suspended manager grabs the new table and runs. */
- (void)reload;
/* The same for a table at hand. */
- (void)reloadFromTable:(NSDictionary *)table;
/* S-SHELL-220: what a grabbed key does; the grabber calls it. */
- (void)handleKey:(NSString *)keyName modifiers:(GWKeyModifiers)modifiers;

/* S-SHELL-224: the notices of the preferences pane, also called directly
 * by the tests.  A change notice that carries the table uses it, else the
 * defaults are read again; the recording notices suspend and resume. */
- (void)configurationChanged:(NSNotification *)notice;
- (void)temporaryDisable:(NSNotification *)notice;
- (void)reEnable:(NSNotification *)notice;

/* S-SHELL-221: starts the manager of the application. */
+ (GWGlobalShortcuts *)startShared;
@end
