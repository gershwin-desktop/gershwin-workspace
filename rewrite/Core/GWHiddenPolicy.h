/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Which entries of a folder are shown (Core.md 1.2). */

#import <Foundation/Foundation.h>

@class GWItem;

@interface GWHiddenPolicy : NSObject

/* The policy the settings describe now: the dot-file switch and the
 * hidden-path list (S-CORE-008, S-CORE-010). */
+ (instancetype)currentPolicy;

- (instancetype)initWithHideDotFiles:(BOOL)hideDotFiles hiddenPaths:(NSArray *)hiddenPaths;

@property (nonatomic, readonly) BOOL hideDotFiles;

/* Names that are never shown, whatever the settings (S-CORE-006). */
+ (BOOL)isAlwaysHiddenName:(NSString *)name;

/* Whether item is shown in its folder; folderHiddenNames are the lines of
 * the folder's `.hidden` file (S-CORE-009). */
- (BOOL)showsItem:(GWItem *)item folderHiddenNames:(NSSet *)folderHiddenNames;

@end
