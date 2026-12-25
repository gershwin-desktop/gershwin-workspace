/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Which tile a running program belongs to (S-DOCK-070): the one matcher
 * the Dock asks, whatever the tile points at (an application bundle, a
 * desktop entry, an AppImage or another program file) and however the
 * program was started (by Workspace, through a wrapper that forks or
 * execs the real program, or from elsewhere).  It goes by what stays the
 * same for a program: the processes of its launch and the launch ID they
 * inherit, the program files they run, the AppImage they come from, and
 * the window class against what the file declares.  A title never
 * identifies a program.  The match is pure; the readings of the system
 * are separate, so both are tested. */

#ifndef GW_APP_IDENTITY_H
#define GW_APP_IDENTITY_H

#import <Foundation/Foundation.h>

@class GWClientWindow;
@class GWProcessTree;

/* The variable the launcher gives every program it starts, with a value of
 * its own for each launch (S-SHELL-102); the processes a wrapper forks
 * inherit it, so they are known as that launch's even once the wrapper is
 * gone. */
#define GWLaunchIDVariable @"GW_LAUNCH_ID"

/* The value of the environment variable name of process pid; nil when it
 * has none or the system does not let it be read (Linux /proc, FreeBSD's
 * process table; not OpenBSD or Windows). */
NSString *GWEnvironmentValueOfProcess(int pid, NSString *name);

/* A process of the user (uid) whose launch ID is launchID; 0 when none. */
int GWProcessOfLaunch(NSString *launchID, int uid);

typedef NS_ENUM(NSInteger, GWAppMatch) {
  GWAppMatchNone = 0,
  /* The window class is one the file declares or is named as. */
  GWAppMatchClass,
  /* A process of the program runs the file's program file, or comes from
   * its AppImage. */
  GWAppMatchExecutable,
  /* A process of the program is of the tile's own launch. */
  GWAppMatchLaunch
};

/* What a file in the Dock starts. */
@interface GWAppIdentity : NSObject
/* Read from the file: the window classes and program files of a bundle,
 * a desktop entry (its StartupWMClass, its id, its program), an AppImage
 * (its name without version and processor) or a program file. */
+ (GWAppIdentity *)identityOfFile:(NSString *)path;
- (instancetype)initWithPath:(NSString *)path
                  classNames:(NSSet *)classNames
                 executables:(NSSet *)executables;
@property (nonatomic, readonly, copy) NSString *path;
/* Window classes, folded as GWFoldedWindowClass does. */
@property (nonatomic, readonly, copy) NSSet *classNames;
/* Program files, symbolic links resolved. */
@property (nonatomic, readonly, copy) NSSet *executables;
@end

/* What is known of a running program: the windows of one class. */
@interface GWRunningProgram : NSObject
/* Read from the system for the processes pids: what they run, the
 * AppImage and launch they come from, and the processes above them
 * (tree, read once by the caller). */
+ (GWRunningProgram *)programWithClass:(NSString *)windowClass
                              instance:(NSString *)instance
                                  pids:(NSSet *)pids
                                  tree:(GWProcessTree *)tree;
- (instancetype)initWithClass:(NSString *)windowClass
                     instance:(NSString *)instance
                         pids:(NSSet *)pids
                  executables:(NSSet *)executables
                    appImages:(NSSet *)appImages
                    launchIDs:(NSSet *)launchIDs
                    ancestors:(NSSet *)ancestors;
@property (nonatomic, readonly, copy) NSString *windowClass;
@property (nonatomic, readonly, copy) NSString *instance;
@property (nonatomic, readonly, copy) NSSet *pids;
@property (nonatomic, readonly, copy) NSSet *executables;
@property (nonatomic, readonly, copy) NSSet *appImages;
@property (nonatomic, readonly, copy) NSSet *launchIDs;
/* The processes and every process above them. */
@property (nonatomic, readonly, copy) NSSet *ancestors;
@end

/* How program belongs to the tile of identity whose launch started
 * launchedPid with launchID (0 and nil when it did not launch it): the
 * strongest reason that holds. */
GWAppMatch GWAppIdentityMatch(GWAppIdentity *identity, GWRunningProgram *program, int launchedPid,
                              NSString *launchID);

/* The same for one window, read on the spot. */
GWAppMatch GWAppIdentityMatchWindow(GWAppIdentity *identity, GWClientWindow *window,
                                    int launchedPid, NSString *launchID, GWProcessTree *tree);

#endif
