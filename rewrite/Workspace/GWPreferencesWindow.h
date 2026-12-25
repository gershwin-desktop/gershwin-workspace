/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The preferences window (Search.md section 3): one window, a toolbar of
 * panes and the pane it shows, built from the setting descriptions of
 * GWPreferencesDescriptions with the control chosen by the setting's type
 * (S-PREF-200).  Every control writes its setting when it changes, never
 * at close or quit (S-PREF-004, S-PREF-005), and shows changes made
 * elsewhere while open. */

#import <AppKit/AppKit.h>

@interface GWPreferencesWindow : NSWindowController
+ (instancetype)sharedWindow;
/* The pane shown, by name; the toolbar's selection follows (S-PREF-002). */
- (void)showPane:(NSString *)pane;
@property (nonatomic, readonly, copy) NSString *shownPane;
/* Makes a picture file the desktop picture and switches it on (S-PREF-107);
 * NO for a file the toolkit reads no picture from.  Used by the pane's drop
 * target and its Choose button. */
- (BOOL)useBackgroundPicture:(NSString *)path;
/* Where the labels are looked up, by their English text as the key, in the
 * table "Preferences" (S-PREF-201); the application's bundle by default. */
@property (nonatomic, strong) NSBundle *stringsBundle;
@end
