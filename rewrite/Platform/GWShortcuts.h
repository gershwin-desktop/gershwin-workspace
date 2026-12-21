/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The pure parts of the global shortcuts (S-SHELL-210 to S-SHELL-225): the
 * spelling of a key combination, the table of combinations and commands,
 * the Stopped, Running and Suspended state machine and the split of a
 * command line.  Nothing here talks to a window system; GWWindowServer does
 * the grabbing through GWKeyGrabbing. */

#ifndef GW_SHORTCUTS_H
#define GW_SHORTCUTS_H

#import <Foundation/Foundation.h>

/* The modifiers a global shortcut may use, as the preferences pane writes
 * them (S-SHELL-211).  Command is the Alt key on the left of the space bar
 * (the X modifier Mod1: "cmd", "command", "mod1"); Option is the Option key
 * the toolkit reports as Alternate (the right Alt key: "alt", "option"). */
typedef NS_OPTIONS(NSUInteger, GWKeyModifiers) {
  GWKeyModifierShift = 1 << 0,
  GWKeyModifierControl = 1 << 1,
  GWKeyModifierCommand = 1 << 2,
  GWKeyModifierSuper = 1 << 3, /* Mod4 */
  GWKeyModifierOption = 1 << 4,
  GWKeyModifierMod2 = 1 << 5,
  GWKeyModifierMod3 = 1 << 6,
  GWKeyModifierMod5 = 1 << 7
};

/* One key combination: a key name as the window system spells it (in
 * lower case, the multimedia names of the pane under their X names) and the
 * modifiers; none only for the multimedia keys and Print. */
@interface GWKeyCombo : NSObject
@property (nonatomic, readonly, copy) NSString *keyName;
@property (nonatomic, readonly) GWKeyModifiers modifiers;
/* The one spelling of the combination, the modifiers in the order ctrl,
 * shift, option, cmd, super, mod2, mod3, mod5 and then the key, joined by
 * plus signs, so that two spellings compare equal. */
@property (nonatomic, readonly, copy) NSString *canonicalString;
/* nil when the text is not a combination (S-SHELL-211). */
+ (GWKeyCombo *)comboWithString:(NSString *)text;
@end

/* S-SHELL-211: the names the window system may know the key under, in the
 * order to try them (lower case first, then as X capitalizes them). */
NSArray *GWShortcutKeysymNames(NSString *keyName);

/* One accepted line of the table. */
@interface GWShortcutEntry : NSObject
@property (nonatomic, readonly, strong) GWKeyCombo *combo;
@property (nonatomic, readonly, copy) NSString *command;
@end

/* Reasons a line of the table is refused (S-SHELL-212). */
extern NSString *const GWShortcutRejectInvalid;
extern NSString *const GWShortcutRejectDuplicate;
extern NSString *const GWShortcutRejectEmptyCommand;
extern NSString *const GWShortcutRejectInUse;

/* A refused line: the text the user wrote and why. */
@interface GWShortcutRejection : NSObject
@property (nonatomic, readonly, copy) NSString *text;
@property (nonatomic, readonly, copy) NSString *reason;
+ (instancetype)rejectionWithText:(NSString *)text reason:(NSString *)reason;
@end

@interface GWShortcutTable : NSObject
/* S-SHELL-212: the lines of a dictionary from combination text to command
 * line, in the order of the combination texts (so the first of two
 * spellings of one combination is the same on every run).  Lines that
 * cannot be used go to rejections, which may be NULL. */
+ (NSArray *)entriesFromDictionary:(NSDictionary *)table rejections:(NSArray **)rejections;
/* S-SHELL-213: whether the two lists differ in any pair of combination and
 * command. */
+ (BOOL)entries:(NSArray *)first differFromEntries:(NSArray *)second;
@end

typedef NS_ENUM(NSInteger, GWShortcutPhase) {
  GWShortcutPhaseStopped = 0, /* no connection, no grabs */
  GWShortcutPhaseRunning,     /* grabbed and handled */
  GWShortcutPhaseSuspended    /* grabs released, connection kept */
};

/* S-SHELL-214: the one state of the manager; every change goes through a
 * method that answers whether it was allowed, so a half-failed start
 * cannot leave flags that disagree. */
@interface GWShortcutState : NSObject
@property (nonatomic, readonly) GWShortcutPhase phase;
/* Stopped to Running. */
- (BOOL)start;
/* Any phase to Stopped; NO when it already was. */
- (BOOL)stop;
/* Running to Suspended. */
- (BOOL)suspend;
/* Suspended to Running. */
- (BOOL)resume;
/* Whether new combinations are to be grabbed now.  Suspended becomes
 * Running, because the user finished recording the new combination. */
- (BOOL)reconfigure;
@end

/* S-SHELL-215: the words of a command line, with single and double quotes
 * and a backslash outside single quotes, and no shell.  nil when empty or
 * a quote is not closed. */
NSArray *GWShortcutSplitCommandLine(NSString *line);

/* S-SHELL-224: the tables laid over each other, later ones overriding the
 * lines of earlier ones; entries that are not dictionaries are skipped. */
NSDictionary *GWShortcutMergeTables(NSArray *tables);

/* S-SHELL-224: the table that the preferences pane's change notice carries:
 * an array of dictionaries with the combination under "key" and the
 * command under "command".  nil when it is not such an array. */
NSDictionary *GWShortcutTableFromPayload(NSArray *shortcuts);

/* S-SHELL-216: the absolute path of program: itself when absolute, home
 * expanded for a leading tilde, else the first executable of the folders of
 * path (a PATH string).  nil when there is none. */
NSString *GWShortcutResolveProgram(NSString *program, NSString *path);

/* What GWWindowServer offers the manager (S-PLAT-404 to S-PLAT-406). */
@protocol GWKeyGrabbing <NSObject>
/* NO without a window system that can grab keys. */
- (BOOL)keyGrabsAvailable;
/* Grabs the combination on the root window, in every state of the lock
 * keys.  NO when the key is unknown or another client holds the grab. */
- (BOOL)grabKey:(NSString *)keyName modifiers:(GWKeyModifiers)modifiers;
- (void)releaseKeyGrabs;
/* Called on the main run loop for each press of a grabbed combination. */
- (void)setKeyHandler:(void (^)(NSString *keyName, GWKeyModifiers modifiers))handler;
@end

#endif
