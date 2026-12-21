/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The commands of the menu bar that are not about one window: the standard
 * places of the Go menu, Recents, the summary window, Print and the
 * default window kind.  They sit in a category of the application delegate
 * so GWAppDelegate.m stays the owner of windows only. */

#import "GWAppDelegate.h"

@interface GWAppDelegate (GWMainMenuCommands)
/* Sets the answer for the commands of this file and returns YES, or
 * returns NO for any other item (validation, with its check marks). */
- (BOOL)validateMainMenuItem:(NSMenuItem *)item answer:(BOOL *)answer;
/* Services and the window list are filled by the toolkit once the menus
 * are installed. */
- (void)attachToolkitMenus;
@end
