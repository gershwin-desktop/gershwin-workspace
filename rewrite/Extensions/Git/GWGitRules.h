/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The decisions of the Git extension that need no window and no git run
 * (Extensions.md, S-EXT-101 to S-EXT-108): which working tree a selection
 * belongs to, what a command runs, how git's status output reads.  Plain
 * functions without object state, so the tests include them as they are. */

#ifndef GW_GIT_RULES_H
#define GW_GIT_RULES_H

#import <Foundation/Foundation.h>

/* The commands of the Git menu.  Branch and Terminal are entries of the
 * menu that are no git run of their own: Branch holds a submenu, Terminal
 * asks the application for a terminal in the tree. */
typedef NS_ENUM(NSInteger, GWGitCommand) {
  GWGitCommandStatus = 0,
  GWGitCommandLog,
  GWGitCommandDiff,
  GWGitCommandAdd,
  GWGitCommandDiscard,
  GWGitCommandCommit,
  GWGitCommandPull,
  GWGitCommandPush,
  GWGitCommandDiffStaged,
  GWGitCommandStageAll,
  GWGitCommandUnstageAll,
  GWGitCommandFetch,
  GWGitCommandStash,
  GWGitCommandPopStash,
  GWGitCommandRemotes,
  GWGitCommandBranch,
  GWGitCommandBranchList, /* the choices of the branch panels */
  GWGitCommandSwitchBranch,
  GWGitCommandNewBranch,
  GWGitCommandDeleteBranch,
  GWGitCommandOpenRemote,
  GWGitCommandRemoteURL, /* what Open Remote asks git for */
  GWGitCommandTerminal,
  GWGitCommandInit,  /* Initialize Repository Here, outside a tree */
  GWGitCommandClone, /* Clone..., outside a tree */
  GWGitCommandCount  /* the badge count: status for the machine */
};

/* The entries of the menu in groups (a separator between groups), as
 * NSNumbers of commands.  The commands that act on the selection itself,
 * Add and Discard Changes, make a group of their own at the end and only
 * when the selection holds a file (S-EXT-102). */
NSArray *GWGitMenuGroups(BOOL selectionHasFiles);

/* A folder in no working tree offers the two commands that make one: the old
 * application offers its Git submenu on every folder (S-EXT-110). */
NSArray *GWGitPlainFolderCommands(void);
/* Whether that submenu is for paths: one folder, in no tree. */
BOOL GWGitOffersInitClone(NSArray *paths);

/* The window title of a command's output: the old application's "Git Init"
 * and "Git Clone <address>", else "Git <command> - <tree name>"; argument
 * is the address of a clone. */
NSString *GWGitWindowTitle(GWGitCommand command, NSString *treeName, NSString *argument);

/* The commands of the Branch submenu. */
NSArray *GWGitBranchCommands(void);

/* The command's title in a window title: the menu title without its
 * ellipsis, "Switch to Branch..." being "Switch Branch". */
NSString *GWGitWindowWord(GWGitCommand command);

/* The page a remote's address stands for (a web address with .git cut off,
 * the ssh forms of a host and path as https), or nil for a local path or
 * nothing. */
NSURL *GWGitRemoteWebURL(NSString *remote);

/* The executable named name in the colon-separated search path, or nil. */
NSString *GWGitFindExecutable(NSString *name, NSString *searchPath);

/* The top folder of the working tree that holds path: the nearest folder,
 * path itself included, that has a .git entry (a folder, or the file of a
 * linked tree).  nil outside a tree and for anything inside a .git
 * folder. */
NSString *GWGitWorkTreeRoot(NSString *path);

/* The one working tree all paths are in, or nil. */
NSString *GWGitCommonWorkTree(NSArray *paths);

/* Whether path is the top of a working tree (S-EXT-106). */
BOOL GWGitIsWorkTreeRoot(NSString *path);

/* paths relative to root, "." for root itself. */
NSArray *GWGitRelativePaths(NSArray *paths, NSString *root);

/* The arguments of git for command on the relative paths; message is the
 * commit message.  nil when the command cannot run (an empty message). */
NSArray *GWGitArguments(GWGitCommand command, NSArray *relativePaths, NSString *message);

/* The menu title and the window title word of command. */
NSString *GWGitCommandTitle(GWGitCommand command);

/* Whether command reaches a server, which allows it a longer time. */
BOOL GWGitCommandUsesNetwork(GWGitCommand command);

/* The environment git runs in: base, but never waiting for a password or
 * an editor (S-EXT-103). */
NSDictionary *GWGitEnvironment(NSDictionary *base);

/* The entries of "git status --porcelain=v1 -z": dictionaries with
 * "status" (the two letters) and "path"; a rename or copy also has
 * "from". */
NSArray *GWGitParseStatus(NSData *output);

/* The most the badge shows is "99+", so counting needs one entry more than
 * 99 and no further (S-EXT-109). */
extern const NSUInteger GWGitCountLimit;

/* Counts the entries of "git status --porcelain=v1 -z" as the output
 * arrives, in pieces of any size, keeping only the unfinished field: a
 * working tree with millions of untracked files is never held in memory.
 * It reads fields exactly as GWGitParseStatus does.  Once limit entries are
 * counted it reports so and ignores the rest. */
@interface GWGitStatusCounter : NSObject
- (instancetype)initWithLimit:(NSUInteger)limit;
- (void)appendData:(NSData *)chunk;
@property (nonatomic, readonly) NSUInteger count;
@property (nonatomic, readonly) BOOL reachedLimit;
@end

/* S-EXT-107: whether a change the event stream reports in folder may
 * change the count of the working tree root.  Inside .git a change while
 * a count runs, or within GWGitQuietTime after it, is git's own refresh of
 * its index and is ignored, or every count would start the next one. */
extern const NSTimeInterval GWGitQuietTime;
BOOL GWGitChangeAffectsCount(NSString *root, NSString *folder, BOOL counting,
                             NSTimeInterval sinceCount);

#endif
