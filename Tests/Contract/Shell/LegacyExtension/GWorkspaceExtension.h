/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The extension protocol of the shipping application, as its extension
 * documentation tells an extension built outside its tree to declare it:
 * a local copy of the header.  Every method is optional. */

#import <AppKit/AppKit.h>

@class FSNode;

@protocol GWorkspaceExtension <NSObject>
@optional
- (BOOL)extensionCanHandleNodes:(NSArray *)nodes;
- (void)extensionAppendToContextMenu:(NSMenu *)menu forNodes:(NSArray *)nodes;
- (NSImage *)badgeImageForNode:(FSNode *)node;
@end
