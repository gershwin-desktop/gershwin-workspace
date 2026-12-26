/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* What the shell offers beyond the windows themselves: the freedesktop
 * FileManager1 bus service (S-PLAT-701 to S-PLAT-703, S-INSP-304), the
 * open and save panels of other programs (S-PLAT-710), closing
 * the viewers of a volume that goes away (S-PLAT-608), Go to Folder and
 * Open in Terminal (S-PREF-101, S-PREF-402). */

#import "GWAppDelegate.h"
#import "GWViewerWindowController.h"

@interface GWShellServices : NSObject
/* Started once at launch; the services live as long as the application. */
+ (void)startForOwner:(GWAppDelegate *)owner;
/* At quit: the services that other processes wait on let them go. */
+ (void)stop;
/* A terminal in the folder, as the Terminal preferences choose it. */
+ (void)openTerminalAt:(NSString *)folder;
@end

@interface GWAppDelegate (GWShell)
/* Go > Go to Folder: asks for a path, then goes there as the Go menu
 * places do; a file is shown selected in its folder. */
- (void)goToFolder:(id)sender;
@end

@interface GWViewerWindowController (GWShell)
/* File > Open in Terminal: the one selected folder, else the window's. */
- (void)openInTerminal:(id)sender;
@end
