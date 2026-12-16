/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The path decisions of the shell commands, kept free of windows so they
 * are tested without a display: what Go to Folder makes of typed text and
 * which folder it suggests, which viewers an unmount closes, and how the
 * terminal program is started. */

#ifndef GW_SHELL_PATHS_H
#define GW_SHELL_PATHS_H

#import <Foundation/Foundation.h>

/* The absolute, standardized path typed text names: "~" is the home
 * folder, a relative path is taken from base (the folder of the front
 * window, nil for the home folder).  nil for empty text. */
NSString *GWGoToFolderPath(NSString *typed, NSString *base);

/* The suggestion Go to Folder offers for typed text: the rest of the name
 * of the first folder, in name order, whose name starts with the last
 * component typed.  Hidden folders only when that component starts with a
 * dot.  nil when the text ends with "/", names nothing to complete or
 * already names a folder exactly. */
NSString *GWFolderCompletionSuffix(NSString *typed, NSString *base);

/* A folder laid out as a bundle: a name with an extension and a Contents
 * folder inside, as document packages are made. */
BOOL GWHasPackageLayout(NSString *path);

/* S-PLAT-608: YES when path is root itself or inside it. */
BOOL GWPathIsAtOrInside(NSString *path, NSString *root);

/* The arguments of the terminal preference as a list: words separated by
 * white space, so a stored "-e sh" becomes two arguments. */
NSArray *GWTerminalArguments(NSString *arguments);

#endif
