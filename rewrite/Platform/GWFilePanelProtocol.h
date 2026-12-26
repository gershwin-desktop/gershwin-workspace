/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The file panel service (S-PLAT-710 to S-PLAT-717): programs of other
 * toolkits ask the desktop for its open and save panels instead of showing
 * their own dialogs.  The toolkit modules of the global menu carry an
 * identical copy of this file (Menu/ToolkitModules/core/filepanel.h), so it
 * uses Foundation only.
 *
 * The server is vended under GWFilePanelServerName on the default port
 * name server of Distributed Objects, the one the menu server uses.  The
 * environment variable GAD_FILEPANEL_SERVER_NAME names another server, for
 * tests.
 *
 * Request keys (Mode and RequestID are required, every other key is
 * optional):
 *   RequestID         NSString, unique per caller ("pid-counter")
 *   Mode              "Open", "Save" or "ChooseFolder"
 *   Title             NSString, the panel's title
 *   Prompt            NSString, the label of the accept button
 *   AllowsMultiple    NSNumber BOOL (Open, ChooseFolder)
 *   CanChooseFolders  NSNumber BOOL (Open: files and folders)
 *   Filters           NSArray of NSDictionary {Name: NSString,
 *                     Patterns: NSArray of "*.txt", MIMETypes: NSArray}
 *   CurrentFilter     NSNumber, index into Filters
 *   Folder            NSString, absolute path of the folder to show
 *   Name              NSString, the proposed name (Save)
 *   File              NSString, absolute path of the item to preselect
 *   ConfirmOverwrite  NSNumber BOOL (Save, YES when absent)
 *   ParentWindow      NSNumber, the X11 window id of the program's window
 *   AppName           NSString, the asking program's name
 *   PID               NSNumber, the asking program's process id
 *   Choices           NSArray of NSDictionary {ID: NSString, Label:
 *                     NSString, Options: NSArray of {ID, Label}, or absent
 *                     for a checkbox, Default: NSString}
 *
 * Reply keys:
 *   Result            "OK" or "Cancel"
 *   Paths             NSArray of absolute paths (OK only)
 *   CurrentFilter     NSNumber, index of the filter in effect
 *   Choices           NSDictionary ID -> the chosen option ID, or "true" /
 *                     "false" for a checkbox
 */

#ifndef GW_FILE_PANEL_PROTOCOL_H
#define GW_FILE_PANEL_PROTOCOL_H

#import <Foundation/Foundation.h>

#define GWFilePanelServerName @"io.github.gershwin-desktop.FilePanelServer"
#define GWFilePanelServerNameVariable @"GAD_FILEPANEL_SERVER_NAME"

@protocol GWFilePanelServer
/* Shows a panel and returns when the user closes it. */
- (bycopy NSDictionary *)runFilePanel:(bycopy NSDictionary *)request;
/* The program closed its dialog itself: the panel closes and
 * runFilePanel: returns Cancel. */
- (oneway void)cancelFilePanel:(bycopy NSString *)requestID;
@end

#endif
