/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The one view options panel; it follows the front viewer window
 * (S-VIEW-308, S-PREF-300 to S-PREF-306).  A change applies at once and is
 * written to the folder's records 0.4 seconds after the last one.  Only
 * its width can be changed (Q-C-0251); its place is kept in the defaults
 * as the upper left corner in pixels and the width in points. */

#import <AppKit/AppKit.h>

@class GWViewerWindowController;

/* The defaults key of the panel's place (S-PREF-306). */
extern NSString *const GWViewOptionsPanelPlacementKey;

/* The column view options are one set for every folder, kept in the
 * defaults (S-PREF-303); every column view follows this notice. */
extern NSString *const GWColumnViewOptionsDidChangeNotification;
/* textSize, columnWidth (NSNumber), showsIcons, showsIconPreview,
 * showsPreviewColumn (BOOL), arrangement (the stored code, "dnam" when
 * never set) and sortKey (GWSortKey as NSNumber). */
NSDictionary *GWColumnViewOptions(void);
/* Writes one option's own key (typed, S-VIEW-209) and announces it once;
 * a value already stored writes and announces nothing. */
void GWSetColumnViewDefault(NSString *key, id value);

@interface GWViewOptionsPanel : NSPanel <NSWindowDelegate>
+ (instancetype)sharedPanel;
/* Shows the options of viewer, or nothing to edit for nil.  A write still
 * pending for the window it showed goes out first (Q-C-0248). */
- (void)followViewer:(GWViewerWindowController *)viewer;
/* The window the panel acts on. */
@property (nonatomic, readonly, weak) GWViewerWindowController *viewer;
@end
