/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Opens and keeps the Info windows (S-INSP-001, S-INSP-003), moves them
 * with their items and closes them when the items go (S-INSP-302).  File >
 * Get Info reaches it through -getInfo: of the viewers and the desktop. */

#import "GWInspectorWindowController.h"
#import <AppKit/AppKit.h>

@interface GWInspector : NSObject <GWInspectorOwner>
+ (instancetype)sharedInspector;
/* What the live Inspector shows: the selection of the window the commands
 * act on, or that window's folder when nothing is selected (S-INSP-502). */
@property (nonatomic, copy) NSArray * (^selectionSource)(void);
/* Puts File > Show Inspector into menu after Get Summary Info while the
 * setting is on, and takes it out again when it is turned off. */
- (void)attachToFileMenu:(NSMenu *)menu;
/* File > Show Inspector: opens the live Inspector, or closes it when it is
 * open (S-INSP-501). */
- (void)showInspector:(id)sender;
/* The window the live Inspector shows now, or nil when it is closed. */
- (NSWindow *)liveInspectorWindow;
/* Shows what the selection source answers now; selection changes call it
 * on the next turn of the run loop. */
- (void)followSelection;
/* One window per item up to ten, else the summary window.  Also the entry
 * of other processes' requests (S-INSP-304). */
- (void)showInfoForPaths:(NSArray *)paths;
/* The open Info windows, oldest first. */
- (NSArray *)infoWindows;
/* The command that runs the lock helper on path as the administrator, or
 * nil when there is no route (S-INSP-205). */
- (NSArray *)lockCommandForLocked:(BOOL)locked path:(NSString *)path;
@end

/* The privileged helper's entry (S-INSP-205): main() calls it when the
 * application was started as "--set-locked 0|1 path" through the
 * elevation tool, before any window exists. */
int GWInspectorLockHelperMain(const char *flag, const char *path);
