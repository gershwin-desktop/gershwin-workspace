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
 * distributed-object part.  Files for one whose process lives but cannot
 * be asked yet wait in GWOpenQueue (S-SHELL-150).  Only the start of a new
 * process is ours.  That is why NSWorkspace launchApplication: is not used
 * for a new process: it builds the task itself and gives no place to set an
 * environment, to capture stderr or to watch the exit.  Everything else it does for a start
 * is repeated here (the will-launch notice, the -GSFilePath, -GSTempPath
 * and -GSOpenURL arguments); the did-launch notice is sent by the
 * application itself.
 *
 * Main thread only. */

#import <Foundation/Foundation.h>

@class GWDesktopEntry;
@class GWItem;

typedef NS_ENUM(NSInteger, GWLaunchOutcome) {
  /* The process was started. */
  GWLaunchStarted = 0,
  /* Not started and the user was told why (a foreign binary). */
  GWLaunchRefused,
  /* Not started and nothing was shown: no such program, not executable. */
  GWLaunchFailed
};

/* Posted on the default centre as a new process of an application is
 * about to be started (before the fork) and once it was, so the Dock shows
 * the launch at once whoever asked for it (S-DOCK-022, S-SHELL-104).  The
 * user info has NSApplicationName and NSApplicationPath (the bundle), and
 * in the second NSApplicationProcessIdentifier, 0 when the start failed,
 * and GWLaunchID, the launch ID of the process (S-DOCK-070). */
extern NSString *const GWLauncherWillStartApplicationNotification;
extern NSString *const GWLauncherDidStartApplicationNotification;

@interface GWLauncher : NSObject

/* Starts a program that is not a bundle: Run, Open in Terminal.  directory
 * may be nil. */
+ (GWLaunchOutcome)launchProgramAtPath:(NSString *)path
                             arguments:(NSArray *)arguments
                             directory:(NSString *)directory;

/* YES for a file that opening runs rather than shows (S-SHELL-108,
 * S-SHELL-140): a program of this or another system that has its
 * executable bit, or a desktop entry whose program exists.  Scripts are
 * text and are not; neither are libraries, object files and core dumps,
 * whatever their bits (S-SHELL-118). */
+ (BOOL)isProgramFile:(NSString *)path;

/* YES for a script ("#!") and for a .desktop file: read in the text editor
 * when no application claims them and they are no launcher (S-SHELL-109,
 * S-SHELL-140). */
+ (BOOL)opensAsText:(NSString *)path;

/* Runs such a file; the process id, or 0 when nothing was started (the
 * user was told why). */
+ (int)runProgramFile:(NSString *)path;

/* The entry of a .desktop file that may start a program, else nil. */
+ (GWDesktopEntry *)desktopEntryOfFile:(NSString *)path;

/* Fills in the name and picture a desktop entry gives itself. */
+ (void)decorateLauncher:(GWItem *)item;

/* Starts the application (a name or a path) unless it is running, in which
 * case it comes to the front.  YES when it runs or was started. */
+ (BOOL)launchApplication:(NSString *)application;

/* The same; a new process gets the arguments. */
+ (BOOL)launchApplication:(NSString *)application arguments:(NSArray *)arguments;

/* Starts a new process of the application (a name or a path) in directory,
 * whether or not one runs: Open in Terminal, as the Terminal application
 * opens its first window in the folder it was started in.  YES when it was
 * started. */
+ (BOOL)startApplication:(NSString *)application inDirectory:(NSString *)directory;

/* Opens the file in the application that claims it. */
+ (BOOL)openFile:(NSString *)path;

/* Opens the file in the application; nil means the one that claims it.
 * Files for an application whose process lives but cannot be asked yet
 * wait for it, in order (S-SHELL-150 to S-SHELL-154). */
+ (BOOL)openFile:(NSString *)path withApplication:(NSString *)application;

/* Opens a temporary file (S-SHELL-155): the application may delete it when
 * done.  A new process gets -GSTempPath; otherwise as openFile:. */
+ (BOOL)openTempFile:(NSString *)path;

/* The same in the application; nil means the one that claims it. */
+ (BOOL)openTempFile:(NSString *)path withApplication:(NSString *)application;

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

/* The table in ToolkitEnvironment.plist of the application, read once. */
+ (NSArray *)toolkitTable;

/* The launch ID (GWLaunchIDVariable) the process pid was started with
 * here, nil when it was not (S-DOCK-070). */
+ (NSString *)launchIDOfProcess:(int)pid;

/* Where the stderr of a program called name is kept. */
+ (NSString *)logPathForProgramNamed:(NSString *)name;

/* The seam of the tests: when set, an alert goes to this block (title,
 * message) instead of a panel. */
+ (void)setAlertHandler:(void (^)(NSString *title, NSString *message))handler;

/* The seam of the tests: when set, a question goes to this block (title,
 * message, the button that agrees), which answers YES to agree, instead of
 * an alert panel. */
+ (void)setQuestionHandler:(BOOL (^)(NSString *title, NSString *message, NSString *action))handler;

/* The seam of the tests: when set, the line that says which files were
 * given up (S-SHELL-153) goes to this block instead of the log. */
+ (void)setQueueLogHandler:(void (^)(NSString *line))handler;

@end
