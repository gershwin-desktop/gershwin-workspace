/*
 * FSNAuthorization.h
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef FSN_AUTHORIZATION_H
#define FSN_AUTHORIZATION_H

#import <Foundation/Foundation.h>

/* What the user may change in the file system as themselves, and where an
 * administrator may change it for them. File operations ask before they
 * start, so a drop into a folder owned by someone else can ask for an
 * administrator password instead of failing item by item. */

/* Whether the user may add items to the folder at dir, and remove or
 * rename the ones in it. */
BOOL FSNUserCanChangeDirectory(NSString *dir);

/* Whether the user may remove or rename the item at path: its folder is
 * one they may change and, where that folder is sticky (/tmp), they own
 * the item or the folder. */
BOOL FSNUserCanRemoveItem(NSString *path);

/* Whether the user may remove the item at path together with everything
 * in it. Looks at no more than limit entries below it and answers YES
 * when it runs out: the operation then still reports what it cannot do,
 * item by item. */
BOOL FSNUserCanRemoveTree(NSString *path, NSUInteger limit);

/* Whether an administrator could change what the user may not at path:
 * sudo is there to ask for the password, and the volume of path takes
 * changes at all (a CD or a read-only mount refuses them to root too). */
BOOL FSNAdministratorCanChangePath(NSString *path);

/* Whether the folder at dir takes changes from the user, by themselves or
 * once they authenticate: what commands and drops that add items check. */
BOOL FSNCanChangeDirectoryWithAuthorization(NSString *dir);

/* Whether the item at path can go from its folder, by the user or once
 * they authenticate: what commands that take items away check. */
BOOL FSNCanRemoveItemWithAuthorization(NSString *path);

#endif
