/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Extensions written for the shipping application's protocol (S-EXT-030):
 * their principal class adopts a protocol named GWorkspaceExtension and is
 * handed node objects instead of paths.  GWLegacyExtension wraps one in
 * the interface of GWExtension.h, so the manager treats it as any other;
 * the nodes it hands over answer the node calls such extensions use. */

#import "GWExtension.h"

/* <Library>/Bundles of every domain, the user's first: where the shipping
 * application finds its extensions. */
NSArray *GWLegacyExtensionSearchFolders(void);

/* The shipping application's own extensions, which WorkspaceNext's own
 * replace; they are never loaded. */
NSArray *GWLegacyExtensionReplacedNames(void);

/* Whether class adopts the older protocol, which is known by its name
 * only. */
BOOL GWLegacyExtensionClassIsUsable(Class principal);

@interface GWLegacyExtension : NSObject <GWWorkspaceExtension>
- (instancetype)initWithExtension:(id)extension;
@end

/* What an extension of the older protocol is handed for each path: the
 * calls of a node it can make, answered from the file system. */
@interface GWLegacyNode : NSObject
+ (instancetype)nodeWithPath:(NSString *)path;
- (NSString *)path;
- (NSString *)name;
- (NSString *)lastPathComponent;
- (NSString *)parentPath;
- (NSString *)parentName;
- (GWLegacyNode *)parent;
- (BOOL)isDirectory;
- (BOOL)isPlain;
- (BOOL)isLink;
- (BOOL)isApplication;
- (BOOL)isPackage;
- (BOOL)isMountPoint;
- (BOOL)isValid;
- (BOOL)isReadable;
- (BOOL)isWritable;
- (BOOL)isExecutable;
- (unsigned long long)fileSize;
- (NSDate *)modificationDate;
- (NSDate *)creationDate;
@end
