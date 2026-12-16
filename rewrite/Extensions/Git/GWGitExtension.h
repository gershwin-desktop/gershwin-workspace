/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Git extension (Extensions.md, S-EXT-101 to S-EXT-108): a Git submenu
 * in the context menu of a selection inside a git working tree, and a
 * badge with the number of changed files on the top folder of a tree.
 * Every git run is a task of its own whose output is read as it comes, so
 * the application never waits for git. */

#import "GWExtension.h"

@interface GWGitExtension : NSObject <GWWorkspaceExtension>
@end
