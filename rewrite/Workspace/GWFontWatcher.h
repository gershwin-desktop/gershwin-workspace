/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Keeps the font cache current (S-SHELL-280 to S-SHELL-289): a font put in
 * or taken out of a font folder shows up in running applications without a
 * log out.  GWFontCacheSchedule is the pure part (when to run); GWFontWatcher
 * watches the folders, runs the cache tool and sends the font-list notice.
 *
 * Main thread only. */

#import <Foundation/Foundation.h>

/* Seconds without a further change before the tool runs (S-SHELL-282). */
extern const NSTimeInterval GWFontCacheDelay;

/* The debounce and the one-run-at-a-time rule, with the time passed in so
 * that nothing here waits or reads a clock. */
@interface GWFontCacheSchedule : NSObject

- (instancetype)initWithDelay:(NSTimeInterval)delay;

/* A change was seen in folder at time now.  The wait starts over. */
- (void)noteChangeInFolder:(NSString *)folder at:(NSTimeInterval)now;

/* Seconds from now until a run may start, 0 when it may start at once, or
 * a negative number when there is nothing to wait for (no change pending or
 * a run is active: its end asks again). */
- (NSTimeInterval)secondsUntilRunAt:(NSTimeInterval)now;

/* Starts a run when one is due at now: returns the changed folders, sorted,
 * and forgets them.  nil when nothing is due. */
- (NSArray *)beginRunAt:(NSTimeInterval)now;

/* The active run ended.  Changes seen meanwhile stay pending and make
 * exactly one more run. */
- (void)endRun;

@property (nonatomic, readonly, getter=isRunning) BOOL running;
@property (nonatomic, readonly) BOOL hasPendingChanges;

@end

/* The environment of the cache tool (S-SHELL-288): base with HOME set to
 * home and FONTCONFIG_PATH to the system preferences folder, which holds
 * the font configuration. */
NSDictionary *GWFontToolEnvironment(NSDictionary *base, NSString *home,
                                    NSString *systemPreferences);

/* The font folders of this system (S-SHELL-280): the Fonts folder of each
 * Library domain, whether it exists yet or not. */
NSArray *GWFontFolders(void);

@interface GWFontWatcher : NSObject

/* Folders to watch; the system's by default.  Set before start. */
@property (nonatomic, copy) NSArray *folders;
/* Debounce in seconds; GWFontCacheDelay by default. */
@property (nonatomic) NSTimeInterval delay;
/* The tool to run; found as fc-cache on the search path when nil. */
@property (nonatomic, copy) NSString *toolPath;
/* Environment of the tool; GWFontToolEnvironment of the process by default. */
@property (nonatomic, copy) NSDictionary *environment;
/* Called after a successful run; posts the font-list notice when nil. */
@property (nonatomic, copy) void (^didUpdate)(void);

/* Starts watching.  A folder that does not exist yet is waited for through
 * its nearest existing ancestor (S-SHELL-281).  YES when something is
 * watched. */
- (BOOL)start;
/* Stops watching.  A run in progress is left to end and sends no notice. */
- (void)stop;

@end
