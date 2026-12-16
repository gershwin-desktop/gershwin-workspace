/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Alias files as Finder writes and resolves them (Operations.md part 5).
 * An alias file is an empty data fork plus two pieces of metadata: the
 * Finder information that marks it as an alias and a resource fork that
 * holds the alias record as resource 0 of type alis.  The record names
 * the original by its path below its volume's mount point and by an id,
 * so the original is found again after a move (S-ALIAS-101).
 *
 * Written from the public descriptions of the alias record, the resource
 * fork, the Finder information and the AppleDouble format. */

#import <Foundation/Foundation.h>

/* The name of an alias of name (S-ALIAS-008): "report alias.txt",
 * "Projects alias", then "report alias 2.txt" and so on, the first that
 * isTaken rejects. */
NSString *GWAliasName(NSString *name, BOOL folder, BOOL (^isTaken)(NSString *candidate));

@interface GWAlias : NSObject

/* The record of the item at path (not following a link at path), nil when
 * there is no such item.  Links in the folders above it are resolved. */
+ (instancetype)aliasForPath:(NSString *)path;
/* A parsed version 2 record (S-ALIAS-005); nil when malformed. */
+ (instancetype)aliasWithRecord:(NSData *)record;

/* The record as written (S-ALIAS-005). */
- (NSData *)record;

@property (nonatomic, readonly) BOOL isFolder;
@property (nonatomic, readonly, copy) NSString *targetName;
@property (nonatomic, readonly, copy) NSString *volumeName;
/* Tag 18: relative to the mount point (S-ALIAS-006). */
@property (nonatomic, readonly, copy) NSString *posixPath;
/* Tag 19. */
@property (nonatomic, readonly, copy) NSString *mountPoint;
/* The mount point joined with the stored path; nil without a stored path. */
@property (nonatomic, readonly, copy) NSString *targetPath;
/* Low 32 bits of the inode numbers; zero when unknown (S-ALIAS-007). */
@property (nonatomic, readonly) uint32_t targetID;
@property (nonatomic, readonly) uint32_t parentID;

/* Path first, then the bounded search (S-ALIAS-101); nil when the
 * original cannot be found. */
- (NSString *)resolvedPath;

/* The containers (S-ALIAS-003, S-ALIAS-004). */
- (NSData *)finderInfo;
+ (NSData *)resourceForkWithRecord:(NSData *)record;
/* A classic resource fork that holds one resource: type is four
 * characters, the resource has no name. */
+ (NSData *)resourceForkWithType:(const char *)type resourceID:(int16_t)ident data:(NSData *)data;
/* The alis resource with id 0, else the first alis resource; nil when
 * fork holds none or is malformed. */
+ (NSData *)recordInResourceFork:(NSData *)fork;
/* The resource of type with exactly that id (custom icons, S-INSP-209). */
+ (NSData *)resourceOfType:(const char *)type
                resourceID:(int16_t)ident
            inResourceFork:(NSData *)fork;
+ (NSData *)appleDoubleWithFinderInfo:(NSData *)finderInfo resourceFork:(NSData *)fork;
/* An AppleDouble entry (9 Finder information, 2 resource fork); nil when
 * data is not AppleDouble or has no such entry. */
+ (NSData *)entry:(uint32_t)entry inAppleDouble:(NSData *)data;

/* Writes the Finder information and the fork of an item as extended
 * attributes, or into its sidecar when an attribute is refused or
 * useSidecar is set (S-ALIAS-002). */
+ (BOOL)storeFinderInfo:(NSData *)finderInfo
           resourceFork:(NSData *)fork
                 atPath:(NSString *)path
             useSidecar:(BOOL)useSidecar
                  error:(NSError **)error;

/* The Finder information and fork of an item, from its extended
 * attributes, else from its sidecar. */
+ (NSData *)finderInfoAtPath:(NSString *)path;
+ (NSData *)resourceForkAtPath:(NSString *)path;

/* Makes a new alias file at aliasPath, which must be free, leading to the
 * item at target.  NO and a POSIX error when target is gone or the file or
 * its metadata cannot be written; nothing is left behind then. */
+ (BOOL)makeAliasOfPath:(NSString *)target atPath:(NSString *)aliasPath error:(NSError **)error;

/* A regular file whose Finder information has the alias flag
 * (S-ALIAS-001). */
+ (BOOL)isAliasFileAtPath:(NSString *)path;
/* The record of an alias file; nil when path is no alias file or its
 * record does not parse. */
+ (instancetype)aliasOfFileAtPath:(NSString *)path;

/* The original of an alias file or a symbolic link, nil when path is
 * neither or the original is gone (S-ALIAS-102). */
+ (NSString *)originalOfItemAtPath:(NSString *)path;
/* Exactly one path, an alias file or a symbolic link (S-ALIAS-205). */
+ (BOOL)canShowOriginalForPaths:(NSArray *)paths;

@end
