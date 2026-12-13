/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 *
 * GWPreferencePane.h - finds a System Preferences pane, so the Desktop can
 * open the one for its picture.
 */

#ifndef GW_PREFERENCE_PANE_H
#define GW_PREFERENCE_PANE_H

#import <Foundation/Foundation.h>

/* The pane where the Desktop's picture is chosen. */
static NSString *const GWDesktopBackgroundPaneName = @"DesktopBackground";

/* The pane of that name (without .prefPane) in the Bundles folder of the
 * first of the Library folders that has it, the user's before the
 * system's; nil when none has it. */
NSString *GWPreferencePanePath(NSString *name, NSArray *libraryDirectories);

/* The Library folders of every domain, as GNUstep searches them. */
NSArray *GWLibraryDirectories(void);

#endif
