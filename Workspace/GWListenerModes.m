/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import <objc/runtime.h>
#import "GWListenerModes.h"

void GWListenerServesModalPanels(void)
{
  /* GSServicesManager keeps the listener connection to itself; it is the
   * one whose root object is the GSListener. That is a proxy, so its class
   * is read from the runtime rather than asked for. */
  Class listenerClass = NSClassFromString(@"GSListener");

  for (NSConnection *connection in [NSConnection allConnections]) {
    if (object_getClass([connection rootObject]) == listenerClass) {
      [connection addRequestMode: NSModalPanelRunLoopMode];
    }
  }
}
