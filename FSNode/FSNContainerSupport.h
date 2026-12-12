/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* What the icon, list and column views do alike as containers of the
 * items of a folder, written once for all of them. */

#ifndef FSN_CONTAINER_SUPPORT_H
#define FSN_CONTAINER_SUPPORT_H

#import <Foundation/Foundation.h>

@class FSNode;

/* What a view showing the contents of folder does after a file operation
 * of its info: it selects what the operation brought in and scrolls to it,
 * and opens the name of a single item the user just made for typing.  The
 * host is the view's FSNodeRepContainer and FSNRenameHost. */
void FSNSelectItemsBroughtIn(id host, NSString *folder, NSDictionary *opinfo);

/* What a view showing shown does once the contents of changed were read
 * again: it reloads when it shows changed itself, and when a folder between
 * changed and shown has gone, it shows the folder that holds the first one
 * missing.  The host is the view's FSNodeRepContainer. */
void FSNReloadShownNodeFrom(id host, FSNode *shown, FSNode *changed);

#endif
