/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-or-later
 */

#ifndef GW_CONFLICT_PANEL_H
#define GW_CONFLICT_PANEL_H

#import <AppKit/AppKit.h>

/* The question about an item whose name is taken at the destination of an
 * operation: up to five choices and an Apply to All checkbox, which
 * NSRunAlertPanel (three buttons) and this AppKit's NSAlert (no accessory
 * view, no suppression checkbox) cannot show. */
@interface GWConflictPanel : NSObject {
  NSPanel *_panel;
  NSButton *_applyToAll;
  NSInteger _choice;
}

/* Runs the panel modally and returns the chosen entry of choices (NSNumbers,
 * the default first, each shown with the title at the same index), with
 * allFlag added when Apply to All is on.  Escape answers stopChoice. */
+ (NSInteger)runWithQuestion:(NSString *)question
                 explanation:(NSString *)explanation
                     choices:(NSArray *)choices
                      titles:(NSArray *)titles
             applyToAllTitle:(NSString *)applyToAllTitle
                  stopChoice:(NSInteger)stopChoice
                     allFlag:(NSInteger)allFlag;

@end

#endif
