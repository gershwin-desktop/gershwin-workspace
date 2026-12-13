/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef GW_FOLDER_TITLE_H
#define GW_FOLDER_TITLE_H

#import <Foundation/Foundation.h>

@class FSNode;

/* What a window showing "node" is titled: the Trash as the Trash, never by
 * the hidden folder at "trashPath" that holds it; any other folder by its
 * name, which for a disk is the disk's own. */
NSString *GWFolderTitle(FSNode *node, NSString *trashPath);

#endif /* GW_FOLDER_TITLE_H */
