/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Which entries of a folder are shown (Core.md 1.2). */

#import <Foundation/Foundation.h>

@class GWItem;

/* +isAlwaysHiddenName: for a name as the system gives it, which is how a
 * listing asks before it makes anything of an entry. */
BOOL GWIsAlwaysHiddenRawName(const char *name);

@interface GWHiddenPolicy : NSObject

/* The policy the settings describe now: the dot-file switch and the
 * hidden-path list (S-CORE-008, S-CORE-010). */
+ (instancetype)currentPolicy;

- (instancetype)initWithHideDotFiles:(BOOL)hideDotFiles hiddenPaths:(NSArray *)hiddenPaths;

@property (nonatomic, readonly) BOOL hideDotFiles;

/* Names that are never shown, whatever the settings (S-CORE-006). */
+ (BOOL)isAlwaysHiddenName:(NSString *)name;

/* Whether item is shown in its folder; folderHiddenNames are the lines of
 * the folder's `.hidden` file (S-CORE-009).  Reads at most the item's
 * flags, and those only when dot files are hidden and the name does not
 * decide (S-CORE-130). */
- (BOOL)showsItem:(GWItem *)item folderHiddenNames:(NSSet *)folderHiddenNames;

/* The lines of the folder's `.hidden` file (S-CORE-009) in their order,
 * trimmed and each once; empty when it has none.  Reads the disk. */
+ (NSArray *)hiddenNamesInFolder:(NSString *)path;

/* The entries a `.hidden` file can hide, in name order: every one but the
 * dot files, which the dot-file switch governs (S-PREF-106).  Reads the
 * disk. */
+ (NSArray *)hideableNamesInFolder:(NSString *)path;

/* Writes names, one per line, as the folder's `.hidden` file, an empty
 * list as an empty file (S-PREF-106).  NO when it cannot be written. */
+ (BOOL)writeHiddenNames:(NSArray *)names inFolder:(NSString *)path;

@end
