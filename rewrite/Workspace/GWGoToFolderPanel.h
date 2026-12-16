/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Go > Go to Folder: a modal dialog with one path field.  After a short
 * pause in typing, the rest of the first matching folder name is shown in
 * grey after the caret; it is not part of the text until Right Arrow (or
 * Tab) takes it over, and it is offered only while the caret is at the
 * end.  A path that names nothing is refused with a beep and the dialog
 * stays, so no second panel opens on top of it. */

#import <AppKit/AppKit.h>

@interface GWGoToFolderPanel : NSObject
/* Runs the dialog; relative text is taken from base (nil: the home
 * folder).  Answers the existing path to go to, or nil when cancelled. */
+ (NSString *)runWithBase:(NSString *)base;
@end
