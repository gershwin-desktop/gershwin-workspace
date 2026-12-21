/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* The application's commands must not act behind a modal dialog (S-VIEW-364,
 * Q-B-0040).  While one runs only Cut, Copy, Paste, Select All, Undo and
 * Redo stay enabled, and each only when the dialog's first responder can do
 * it now.  Plain functions, so the rule is tested without a display. */

#import <Foundation/Foundation.h>

/* YES for cut:, copy:, paste:, selectAll:, undo: and redo:. */
BOOL GWModalMenuIsEditAction(SEL action);

/* Whether the menu item of action is enabled while a dialog runs modally
 * and firstResponder is the dialog's first responder (an NSText, or an
 * NSUndoManager standing for what supplies undo).  Select All goes to a
 * text with or without a selection; Cut needs an editable text with a
 * selection, Copy a selection, Paste an editable text, Undo and Redo a step
 * to undo or redo. */
BOOL GWModalMenuAllows(SEL action, id firstResponder);
