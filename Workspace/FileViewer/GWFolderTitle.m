/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "GWFolderTitle.h"
#import "FSNode.h"

NSString *GWFolderTitle(FSNode *node, NSString *trashPath)
{
  /* "Recycler" is the Trash's name throughout the application's strings. */
  if (trashPath != nil && [[node path] isEqual:trashPath]) {
    return NSLocalizedString(@"Recycler", @"");
  }
  return [node name];
}
