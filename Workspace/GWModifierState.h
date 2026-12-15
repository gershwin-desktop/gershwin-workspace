/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-or-later
 */

/* GWModifierState.h - the Option key as the keyboard reports it right now. */

#ifndef GWMODIFIERSTATE_H
#define GWMODIFIERSTATE_H

#import <Foundation/Foundation.h>

/* The X keysym names the user has made Option, read from the same defaults
 * and with the same fallback libs-back uses. Option is not tied to one X
 * modifier: with the usual GSFirstCommandKey Alt_L, Alt (Mod1) is Command. */
NSArray *GWOptionKeysymNames(NSUserDefaults *defaults);

/* Whether Option is held at this moment. A menu item chosen in the global
 * Menu arrives over DBus with a timestamp but no modifiers, and the event
 * -[NSApp currentEvent] still holds is an older one, so the keyboard itself
 * is asked. NO when there is no X connection to ask. */
BOOL GWOptionKeyIsDown(void);

#endif
