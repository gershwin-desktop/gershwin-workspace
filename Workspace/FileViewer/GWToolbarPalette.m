/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWToolbarPalette.h"

#import <objc/runtime.h>

/* The palette is the target of the controls on its window (its Done
 * button, for one); it is not public, so it is found by its class name. */
static id paletteInView(NSView *view, Class paletteClass)
{
  NSEnumerator *e;
  NSView *subview;

  if ([view isKindOfClass:[NSControl class]]) {
    id target = [(NSControl *)view target];

    if ([target isKindOfClass:paletteClass]) {
      return target;
    }
  }
  e = [[view subviews] objectEnumerator];
  while ((subview = [e nextObject]) != nil) {
    id palette = paletteInView(subview, paletteClass);

    if (palette != nil) {
      return palette;
    }
  }
  return nil;
}

void GWCloseCustomizationPaletteOfToolbar(NSToolbar *toolbar)
{
  Class paletteClass = NSClassFromString(@"GSToolbarCustomizationPalette");
  Ivar toolbarIvar;
  NSEnumerator *e;
  NSWindow *window;

  if (toolbar == nil || paletteClass == Nil || [toolbar customizationPaletteIsRunning] == NO) {
    return;
  }
  /* Which toolbar a palette works for is its _toolbar.  Should a later
   * toolkit name it otherwise, nothing is closed, as before. */
  toolbarIvar = class_getInstanceVariable(paletteClass, "_toolbar");
  if (toolbarIvar == NULL) {
    return;
  }
  /* Closing a window takes it out of the list, so a copy is gone through. */
  e = [[[[NSApp windows] copy] autorelease] objectEnumerator];
  while ((window = [e nextObject]) != nil) {
    id palette;

    if ([window isVisible] == NO) {
      continue;
    }
    palette = paletteInView([window contentView], paletteClass);
    if (palette != nil && object_getIvar(palette, toolbarIvar) == toolbar) {
      /* The palette ends on its window's close: it tells the toolbar, which
       * is still there, and lets itself go. */
      [window close];
      return;
    }
  }
}
