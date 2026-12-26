/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The open and save panels other programs ask for (S-PLAT-710 to
 * S-PLAT-717): the file panel server of GWPlatform with a presenter that
 * shows one toolkit panel per request, beside the application's own
 * windows and beside each other. */

#import <AppKit/AppKit.h>

#import <GWPlatform/GWFilePanelServer.h>

@interface GWFilePanels : NSObject <GWFilePanelPresenter>
/* Vends the server under the name of the environment (S-PLAT-710); NO
 * when another process holds it. */
- (BOOL)start;
/* Closes the panels, answers their callers Cancel and gives up the name. */
- (void)stop;
@end
