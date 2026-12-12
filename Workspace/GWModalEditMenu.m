/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWModalEditMenu.h"

BOOL GWModalEditItemIsEnabled(id<NSMenuItem> item, NSResponder *firstResponder)
{
  SEL action = [item action];

  if ([firstResponder isKindOfClass:[NSText class]] == NO) {
    return NO;
  }
  if (sel_isEqual(action, @selector(undo:))) {
    return [[firstResponder undoManager] canUndo];
  }
  if (sel_isEqual(action, @selector(redo:))) {
    return [[firstResponder undoManager] canRedo];
  }
  /* The menu's Select All goes to the text as -selectAll:, which needs
   * nothing to be selected first. */
  if (sel_isEqual(action, @selector(selectAllInViewer:))) {
    return [firstResponder respondsToSelector:@selector(selectAll:)];
  }
  if (sel_isEqual(action, @selector(cut:)) || sel_isEqual(action, @selector(copy:)) ||
      sel_isEqual(action, @selector(paste:))) {
    if ([firstResponder respondsToSelector:@selector(validateMenuItem:)]) {
      return [(id)firstResponder validateMenuItem:item];
    }
    return [firstResponder respondsToSelector:action];
  }
  return NO;
}
