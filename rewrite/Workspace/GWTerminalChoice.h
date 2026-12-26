/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Open in Terminal (S-PREF-402, Q-B-0085): the choices, made without a
 * window so they can be tested. */

#import <Foundation/Foundation.h>

/* The folder the terminal starts in: the one selected item when it is a
 * folder (firstIsFolder), else the window's folder. */
NSString *GWTerminalFolder(NSString *windowFolder, NSArray *selectedPaths, BOOL firstIsFolder);

/* The program the Terminal preference names; xterm when it is empty. */
NSString *GWTerminalProgramName(NSString *preference);

/* Whether Open in Terminal hands the folder to the Terminal application:
 * where it is installed, unless the user chose a program of their own in
 * place of xterm and does not ask for the terminal service. */
BOOL GWTerminalUsesApplication(BOOL service, NSString *preference, BOOL installed);

/* Where that program is: an absolute path as it is, a name on the search
 * path.  nil when it is not an executable. */
NSString *GWTerminalProgram(NSString *preference);
