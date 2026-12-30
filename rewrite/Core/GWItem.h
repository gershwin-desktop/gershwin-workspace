/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* One entry of a folder as every presentation sees it (Core.md 1.1, 1.4).
 * The name, coarse kind and identity come from the single directory pass
 * that built the snapshot (S-CORE-003); everything else is read once, on
 * first use (S-CORE-004), in three tiers (S-CORE-130): the flags (one
 * attribute read), the attributes (one lstat) and the full decoration
 * (-loadDecoration: both, the launcher's name and picture, the roles and
 * the kind).  Each tier may be loaded on any thread while another thread
 * reads the item.  An item never reads twice: the model replaces one that
 * went stale by the next listing's (S-CORE-036). */

#import <Foundation/Foundation.h>

#import "GWClassicFile.h"
#import "GWExecutableRole.h"

typedef NS_ENUM(NSInteger, GWItemKind) {
  GWItemKindOther = 0,
  GWItemKindFolder,
  GWItemKindFile,
  GWItemKindSymbolicLink
};

/* Finder label numbers (S-CORE-026): 0 is no label. */
typedef NS_ENUM(NSInteger, GWLabel) {
  GWLabelNone = 0,
  GWLabelGray = 1,
  GWLabelGreen = 2,
  GWLabelPurple = 3,
  GWLabelBlue = 4,
  GWLabelYellow = 5,
  GWLabelRed = 6,
  GWLabelOrange = 7
};

/* What identifies an item across reloads and renames (S-CORE-041): device
 * and inode where the file system has them, the name otherwise.  Usable as
 * a dictionary key. */
@interface GWItemIdentity : NSObject <NSCopying>
+ (instancetype)identityWithDevice:(unsigned long long)device inode:(unsigned long long)inode;
+ (instancetype)identityWithName:(NSString *)name;
@end

@interface GWItem : NSObject

/* The item at path as one directory pass described it.  Callers outside
 * the model use +itemAtPath:, which examines the path itself. */
- (instancetype)initWithFolder:(NSString *)folder
                          name:(NSString *)name
                          kind:(GWItemKind)kind
                      identity:(GWItemIdentity *)identity;
+ (instancetype)itemAtPath:(NSString *)path;

@property (nonatomic, readonly, copy) NSString *name;
@property (nonatomic, readonly, copy) NSString *path;
@property (nonatomic, readonly) GWItemKind kind;
/* A folder, or a symbolic link that leads to one.  A link's target is
 * examined at the first asking only: menus ask on every event. */
@property (nonatomic, readonly) BOOL leadsToFolder;
@property (nonatomic, readonly, strong) GWItemIdentity *identity;

/* The name as shown: depends on the extension display setting and drops
 * ".app" from application bundles (S-CORE-015). */
@property (nonatomic, readonly, copy) NSString *displayName;

/* Read on first use and cached for the life of the item (S-CORE-004).
 * The kind of a name with a known extension is told without reading
 * (S-CORE-131). */
@property (nonatomic, readonly) unsigned long long size;
/* The space the item takes on disk, which the Size column shows (S-VIEW-121). */
@property (nonatomic, readonly) unsigned long long spaceTaken;
@property (nonatomic, readonly, strong) NSDate *modificationDate;
@property (nonatomic, readonly, strong) NSDate *creationDate;
@property (nonatomic, readonly, copy) NSString *owner;
@property (nonatomic, readonly, copy) NSString *kindDescription;
/* The kind as far as memory tells it, for a row drawn before its item was
 * read (S-CORE-132): never reads, and is kindDescription once the
 * decoration is loaded. */
@property (nonatomic, readonly, copy) NSString *listedKindDescription;

/* Decoration (S-CORE-025).  Set by the model only. */
@property (nonatomic) GWLabel label;
@property (nonatomic) BOOL nameLocked;
@property (nonatomic) BOOL extensionHidden;
@property (nonatomic) BOOL invisible;
@property (nonatomic) BOOL cut;
/* Taking part in a running operation (S-OPS-007a). */
@property (nonatomic) BOOL busy;
/* Drawn dimmed: cut or busy (S-CORE-031, S-OPS-007a). */
@property (nonatomic, readonly) BOOL dimmed;
@property (nonatomic, copy) NSString *badge;

/* Whether the full decoration was read: then every getter of the item
 * answers from memory.  Reading is a file system access, so views draw the
 * plain picture until the decoration queue has read it (S-CORE-027); every
 * getter still reads its own tier at first use.  -loadDecoration may run
 * on any thread and reads once. */
@property (nonatomic, readonly) BOOL decorationLoaded;
- (void)loadDecoration;

/* The name and picture file a launcher gives itself, read with the other
 * decoration by the block +setLauncherDecorator: installs. */
@property (copy) NSString *launcherName;
@property (copy) NSString *launcherIcon;
+ (void)setLauncherDecorator:(void (^)(GWItem *item))decorator;

/* A Finder alias file (alias flag in its Finder information attribute) or
 * a symbolic link: what the views badge with the alias arrow
 * (S-ALIAS-206).  Read with the other decoration. */
@property (nonatomic, readonly) BOOL isAlias;
/* A folder that is one thing: by extension or the has-bundle flag (Q-A-0270). */
@property (nonatomic, readonly) BOOL isPackage;

/* The has-custom-icon bit of the Finder flags (S-INSP-209); the views
 * then draw the icon family the item keeps. */
@property (nonatomic, readonly) BOOL hasCustomIcon;

/* What the file is as an ELF file, read from its header (S-SHELL-115):
 * none for anything that is no ELF file or has a known kind by its name.
 * Read once, with the other decoration or on first use. */
@property (nonatomic, readonly) GWExecutableRole executableRole;

/* A classic application or document; read like executableRole, only for a
 * file no name explains. */
@property (nonatomic, readonly) GWClassicRole classicRole;

@end
