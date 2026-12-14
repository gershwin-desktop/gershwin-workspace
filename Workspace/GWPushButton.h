/*
 * GWPushButton.h
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef GW_PUSH_BUTTON_H
#define GW_PUSH_BUTTON_H

#import <AppKit/AppKit.h>

/* A rounded push button, autoreleased: every panel and bar shows its text
 * buttons the same way. */
static inline NSButton *GWPushButton(NSString *title, id target, SEL action, NSRect frame)
{
  NSButton *button = [[[NSButton alloc] initWithFrame:frame] autorelease];

  [button setButtonType:NSMomentaryPushInButton];
  [button setBezelStyle:NSRoundedBezelStyle];
  [button setTitle:title];
  [button setTarget:target];
  [button setAction:action];
  return button;
}

#endif /* GW_PUSH_BUTTON_H */
