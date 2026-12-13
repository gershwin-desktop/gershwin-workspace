/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWCommandWindow.h"

NSWindow *
GWWindowForCommand(id sender, NSWindow *menuWindow)
{
  if ([sender respondsToSelector: @selector(representedObject)])
    {
      id window = [sender representedObject];

      if ([window isKindOfClass: [NSWindow class]])
        {
          return window;
        }
    }
  return menuWindow;
}
