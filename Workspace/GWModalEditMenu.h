/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef GW_MODAL_EDIT_MENU_H
#define GW_MODAL_EDIT_MENU_H

#import <AppKit/AppKit.h>

/* Whether a menu item is on while a dialog runs modally: only the commands
 * that edit text - Cut, Copy, Paste, Select All, Undo and Redo - are, and
 * only when the first responder of the dialog is the text being typed and
 * can do them now. */
BOOL GWModalEditItemIsEnabled(id<NSMenuItem> item, NSResponder *firstResponder);

#endif
