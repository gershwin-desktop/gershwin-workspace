/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Trash folder and where its items came from (S-OPS-401 to S-OPS-406).
 * Origins live in the Trash folder's own .DS_Store as the ptbN (original
 * name) and ptbL (original folder, from the root without the leading slash
 * and ending in a slash) records, keyed by the name in the Trash, so a put
 * back works after a restart and other tools that read the store agree. */

#import <Foundation/Foundation.h>

@interface GWTrash : NSObject

/* The user's Trash, ~/.Trash. */
+ (instancetype)defaultTrash;

/* A Trash at another folder; tests use a temporary one. */
- (instancetype)initWithPath:(NSString *)path;

@property (nonatomic, readonly, copy) NSString *path;

/* (T-036) The origins are read but never written: the administrator side
 * leaves the store to the user's side, so it never becomes root's file. */
@property (nonatomic) BOOL keepsOriginsUnchanged;

/* Makes the folder if it is missing. */
- (BOOL)ensureExists:(NSError **)error;

/* YES when path is the Trash folder or inside it. */
- (BOOL)containsPath:(NSString *)path;

/* Why the item at path cannot be renamed, or nil: nothing in the Trash can
 * be (S-CORE-079). */
- (NSString *)renameRefusalForPath:(NSString *)path;

/* name, or its copy name when name is taken in the Trash (S-OPS-402). */
- (NSString *)freeNameForName:(NSString *)name;

/* The entries the user sees: the store and sidecars do not count
 * (S-OPS-406). */
- (NSArray *)visibleNames;
- (BOOL)isEmpty;

/* Where the item called name in the Trash came from, or nil. */
- (NSString *)originalPathForName:(NSString *)name;

/* Adds origins (trash name -> original full path) and drops the records of
 * items no longer in the Trash.  A store that exists but cannot be read is
 * left untouched and NO is returned (S-OPS-403). */
- (BOOL)recordOrigins:(NSDictionary *)originalPathsByName;

/* Drops records of items no longer in the Trash. */
- (BOOL)pruneOrigins;

/* Put Back is possible for every name: origin known, the original folder
 * exists and is a folder, nothing at the original path (S-OPS-404). */
- (BOOL)canPutBackNames:(NSArray *)names;

@end
