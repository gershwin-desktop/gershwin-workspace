/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWModalEditMenu.h"
#import <AppKit/AppKit.h>

BOOL GWModalMenuIsEditAction(SEL action)
{
  return sel_isEqual(action, @selector(cut:)) || sel_isEqual(action, @selector(copy:)) ||
         sel_isEqual(action, @selector(paste:)) || sel_isEqual(action, @selector(selectAll:)) ||
         sel_isEqual(action, @selector(undo:)) || sel_isEqual(action, @selector(redo:));
}

BOOL GWModalMenuAllows(SEL action, id firstResponder)
{
  if (!GWModalMenuIsEditAction(action) || firstResponder == nil) {
    return NO;
  }
  if (sel_isEqual(action, @selector(undo:)) || sel_isEqual(action, @selector(redo:))) {
    NSUndoManager *manager = [firstResponder isKindOfClass:[NSUndoManager class]]
                                 ? firstResponder
                                 : ([firstResponder respondsToSelector:@selector(undoManager)]
                                        ? [firstResponder undoManager]
                                        : nil);
    return sel_isEqual(action, @selector(undo:)) ? [manager canUndo] : [manager canRedo];
  }
  if (![firstResponder isKindOfClass:[NSText class]]) {
    return NO;
  }
  NSText *text = firstResponder;
  BOOL selection = [text selectedRange].length > 0;
  if (sel_isEqual(action, @selector(selectAll:))) {
    return YES;
  }
  if (sel_isEqual(action, @selector(copy:))) {
    return selection;
  }
  if (sel_isEqual(action, @selector(cut:))) {
    return selection && [text isEditable];
  }
  return [text isEditable];
}
