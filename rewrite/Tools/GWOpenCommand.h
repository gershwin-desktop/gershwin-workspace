/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The wopen command (S-PLAT-730 to S-PLAT-734): opens files, folders and
 * applications in the running Workspace from a shell, through the request
 * the application serves under the Distributed Objects name "Workspace"
 * (S-PLAT-704).  The command line rules live here, apart from the
 * connection, so the tests drive them with a stand-in application. */

#import <Foundation/Foundation.h>

/* What the application answers under its name: YES once the request is
 * accepted, the opening itself runs later in the application. */
@protocol GWOpenRequests
- (BOOL)application:(id)sender openFile:(NSString *)path;
@end

/* Runs wopen with arguments (without the program name) from directory cwd.
 * connect is called at most once, only when there is something to open,
 * and answers the application or nil when none runs.  What the command
 * prints goes to output and errors.  Answers the exit status. */
int GWOpenCommandRun(NSArray *arguments, NSString *cwd, id<GWOpenRequests> (^connect)(void),
                     NSMutableString *output, NSMutableString *errors);
