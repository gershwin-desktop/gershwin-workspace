/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The one place that starts programs for the user (S-SHELL-100 to
 * S-SHELL-132): opening a file, a double click, the Dock, Open With, Run
 * and Open in Terminal all end here.  The launcher gives the program the
 * environment of GWLaunchEnvironment, refuses binaries that cannot run on
 * this system, resets the out-of-memory score on Linux, keeps the stderr in
 * a log and shows an alert when the program fails within ten seconds.
 *
 * Applications that are already running are never started again: the file
 * or the activation goes to them through NSWorkspace, which does the
 * distributed-object part.  Only the start of a new process is ours.  That
 * is why NSWorkspace launchApplication: is not used for a new process:
 * it builds the task itself and gives no place to set an environment, to
 * capture stderr or to watch the exit.  Everything else it does for a start
 * is repeated here (the will-launch notice, the -GSFilePath, -GSTempPath
 * and -GSOpenURL arguments); the did-launch notice is sent by the
 * application itself.
 *
 * Main thread only. */

#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, GWLaunchOutcome) {
  /* The process was started. */
  GWLaunchStarted = 0,
  /* Not started and the user was told why (a foreign binary). */
  GWLaunchRefused,
  /* Not started and nothing was shown: no such program, not executable. */
  GWLaunchFailed
};

@interface GWLauncher : NSObject

/* Starts a program that is not a bundle: Run, Open in Terminal.  directory
 * may be nil. */
+ (GWLaunchOutcome)launchProgramAtPath:(NSString *)path
                             arguments:(NSArray *)arguments
                             directory:(NSString *)directory;

/* Starts the application (a name or a path) unless it is running, in which
 * case it comes to the front.  YES when it runs or was started. */
+ (BOOL)launchApplication:(NSString *)application;

/* Opens the file in the application that claims it. */
+ (BOOL)openFile:(NSString *)path;

/* Opens the file in the application; nil means the one that claims it. */
+ (BOOL)openFile:(NSString *)path withApplication:(NSString *)application;

/* Opens the address in the program that handles its scheme (S-SHELL-300 to
 * S-SHELL-318): a file address goes the way of a file; a GNUstep
 * application that declares the scheme comes first; then the handler the
 * freedesktop association files name, started like any program.  When
 * nothing handles the scheme the user is told so.  YES when a handler runs
 * or was started. */
+ (BOOL)openURL:(NSURL *)url;

/* The seam of the tests: the variables (the XDG folders and PATH) the URL
 * opener reads; nil restores the environment of the process. */
+ (void)setURLEnvironment:(NSDictionary *)environment;

/* The list of the environment table, read once from the Library folders. */
+ (NSArray *)toolkitTable;

/* Where the stderr of a program called name is kept. */
+ (NSString *)logPathForProgramNamed:(NSString *)name;

/* The seam of the tests: when set, an alert goes to this block (title,
 * message) instead of a panel. */
+ (void)setAlertHandler:(void (^)(NSString *title, NSString *message))handler;

@end
