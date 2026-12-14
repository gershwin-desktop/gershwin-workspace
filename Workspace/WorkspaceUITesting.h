/*
 *  WorkspaceUITesting.h - Protocol for GUI testing support in Workspace
 *
 *  Copyright (C) 2025 Free Software Foundation, Inc.
 *
 *  This program is free software; you can redistribute it and/or modify
 *  it under the terms of the GNU General Public License as published by
 *  the Free Software Foundation; either version 2 of the License, or
 *  (at your option) any later version.
 */

#ifndef WORKSPACE_UI_TESTING_H
#define WORKSPACE_UI_TESTING_H

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>

/* The interface the uitest tool uses, over distributed objects, to inspect
 * and drive a Workspace started with -d. Workspace implements it in
 * Workspace+UITesting.m. */
@protocol WorkspaceUITesting <NSObject>
- (NSString *)currentWindowHierarchyAsJSON;
- (NSArray *)allWindowTitles;
- (NSString *)allMenuItemsWithStateAsJSON;
- (NSDictionary *)clickAtX:(CGFloat)x y:(CGFloat)y;
- (NSDictionary *)openMenu:(NSString *)menuPath;
- (NSDictionary *)sendShortcut:(NSString *)shortcut;
- (oneway void)showFailureHighlightInWindow:(NSString *)windowTitle
                                   withText:(NSString *)elementText
                                   duration:(CGFloat)duration;
- (NSDictionary *)clearAllHighlights;
- (NSDictionary *)findElementInWindow:(NSString *)windowTitle withText:(NSString *)text;
- (NSDictionary *)waitForWindow:(NSString *)windowTitle timeout:(CGFloat)timeout;
- (NSDictionary *)closeWindow:(NSString *)windowTitle;
@end

#endif /* WORKSPACE_UI_TESTING_H */
