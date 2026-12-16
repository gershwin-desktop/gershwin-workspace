/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Tools > Run... (S-DESK-048, T-039): a dialog with one command line.  The
 * line is split into words, double quotes keeping spaces in one word, and
 * the program is started directly, without a shell, so nothing in the
 * line is expanded.  A program that cannot be found is refused with a beep
 * and the dialog stays. */

#import <AppKit/AppKit.h>

/* The words of a command line; nil for an empty line or an open quote. */
NSArray *GWRunCommandWords(NSString *line);

/* The executable a command word names: a path as it is, a bare name
 * looked up in the directories of PATH; nil when there is none. */
NSString *GWRunCommandExecutable(NSString *word);

@interface GWRunPanel : NSObject
/* Runs the dialog until a command started or it was cancelled. */
+ (void)run;
@end
