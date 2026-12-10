/* FSNode.m
 *  
 * Copyright (C) 2004-2025 Free Software Foundation, Inc.
 *
 * Authors: Enrico Sersale
 *          Riccardo Mottola
 * Date: March 2004
 *
 * This file is part of the GNUstep FSNode framework
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 * 
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 * 
 * You should have received a copy of the GNU General Public License
 * along with this program; if not, write to the Free Software
 * Foundation, Inc., 31 Milk Street #960789 Boston, MA 02196 USA.
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <GNUstepBase/GNUstep.h>
#import "FSNKindNames.h"
#import "FSNode.h"
#import "GSFileMetadata.h"
#import "FSNodeRep.h"
#import "FSNFunctions.h"
#import "FSNMetadataProvider.h"
#import "FSNDirEntry.h"


@implementation FSNode

- (void)dealloc
{
  RELEASE (path);
  RELEASE (relativePath);
  RELEASE (lastPathComponent);
  RELEASE (name);  
  RELEASE (attributes);  
  RELEASE (fileType);
  RELEASE (typeDescription);
  RELEASE (crDate);
  RELEASE (modDate);
  RELEASE (owner);
  RELEASE (ownerId);
  RELEASE (group);
  RELEASE (groupId);

  [super dealloc];
}

+ (FSNode *)nodeWithPath:(NSString *)apath
{
  return AUTORELEASE ([[FSNode alloc] initWithRelativePath: apath parent: nil]);
}

+ (FSNode *)nodeWithRelativePath:(NSString *)rpath
                          parent:(FSNode *)aparent
{
  return AUTORELEASE ([[FSNode alloc] initWithRelativePath: rpath
                                                    parent: aparent]);
}

- (id)initWithRelativePath:(NSString *)rpath
                    parent:(FSNode *)aparent
{
  return [self initWithRelativePath: rpath
                             parent: aparent
                     snapshotEntry: nil];
}

+ (NSArray *)nodesFromDirectorySnapshot:(NSArray *)snapshot
                                 parent:(FSNode *)aparent
{
  CREATE_AUTORELEASE_POOL(arp);
  NSMutableArray *nodes = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [snapshot count]; i++)
    {
      FSNDirEntry *entry = [snapshot objectAtIndex: i];
      FSNode *node = [[FSNode alloc] initWithRelativePath: [entry name]
                                                   parent: aparent
                                           snapshotEntry: entry];

      [nodes addObject: node];
      RELEASE (node);
    }

  RETAIN (nodes);
  RELEASE (arp);

  return [[nodes autorelease] makeImmutableCopyOnFail: NO];
}

- (id)initWithRelativePath:(NSString *)rpath
                    parent:(FSNode *)aparent
            snapshotEntry:(FSNDirEntry *)entry
{
  self = [super init];

  if (self)
    {
      fsnodeRep = [FSNodeRep sharedInstance];
      fm = [NSFileManager defaultManager];
      ws = [NSWorkspace sharedWorkspace];

      parent = aparent;
      ASSIGN (relativePath, rpath);
      lastPathComponent = [[relativePath lastPathComponent] retain];
      name = nil;

      if (parent)
        {
          NSString *parentPath = [parent path];

          if ([parentPath isEqual: path_separator()])
            {
              parentPath = @"";
            }
          ASSIGN (path, ([NSString stringWithFormat: @"%@%@%@",
                                   parentPath, path_separator(), lastPathComponent]));
        }
      else
        {
          ASSIGN (path, relativePath);
        }

      flags.readable = -1;
      flags.writable = -1;
      flags.executable = -1;
      flags.deletable = -1;
      flags.plain = -1;
      flags.directory = -1;
      flags.link = -1;
      flags.socket = -1;
      flags.charspecial = -1;
      flags.blockspecial = -1;
      flags.mountpoint = -1;
      flags.application = -1;
      flags.package = -1;
      flags.unknown = -1;

      crDate = nil;
      modDate = nil;
      owner = nil;
      ownerId = nil;
      group = nil;
      groupId = nil;

      filesize = 0;
      permissions = 0;

      fileType = nil;
      typeDescription = nil;

      application = nil;

      attributesDeferred = (entry != nil);
      attributes = nil;

      if (entry)
        {
          /* Pre-seed the kind flags from the readdir snapshot so viewers
           * can lay out cells without a stat(); the remaining flags stay
           * uncomputed (-1) and get the full treatment on first access. */
          switch ([entry kind])
            {
              case FSNDirEntryKindDirectory:
                flags.directory = 1;
                flags.plain = 0;
                break;
              case FSNDirEntryKindPlain:
                flags.plain = 1;
                flags.directory = 0;
                break;
              case FSNDirEntryKindLink:
                flags.link = 1;
                break;
              default:
                break;
            }
        }

      if (attributesDeferred == NO)
        {
          attributes = [[fm fileAttributesAtPath: path traverseLink: NO] retain];
        }

      /* we localize only directories which could be special */
      if ([self isDirectory])
        ASSIGN (name, NSLocalizedStringFromTableInBundle(lastPathComponent, nil, [NSBundle bundleForClass:[self class]], @""));
      else
        ASSIGN (name, lastPathComponent);
    }

  return self;
}

- (void)loadAttributesIfNeeded
{
  if (attributesDeferred)
    {
      attributesDeferred = NO;
      attributes = [[fm fileAttributesAtPath: path traverseLink: NO] retain];
    }
}

- (NSUInteger)hash
{
  return [path hash];
}

- (BOOL)isEqual:(id)other
{
  if (other == self) {
    return YES;
  }
  if ([other isKindOfClass: [FSNode class]]) {
    return [self isEqualToNode: (FSNode *)other];
  }
  return NO;
}

- (BOOL)isEqualToNode:(FSNode *)anode
{
  if (anode == self)
    {
      return YES;
    }
  return [path isEqualToString: [anode path]];
}

- (NSArray *)lazySubNodes
{
  return [FSNode nodesFromDirectorySnapshot:
                   [fsnodeRep directorySnapshotAtPath: path]
                                     parent: self];
}

- (NSArray *)subNodes 
{
  CREATE_AUTORELEASE_POOL(arp);
  NSMutableArray *nodes = [NSMutableArray array];
  NSArray *fnames = [fsnodeRep directoryContentsAtPath: path];
  NSUInteger i;

  for (i = 0; i < [fnames count]; i++)
    {
      NSString *fname = [fnames objectAtIndex: i];
      FSNode *node = [[FSNode alloc] initWithRelativePath: fname parent: self];

      [nodes addObject: node];
      RELEASE (node);
    }

  RETAIN (nodes);
  RELEASE (arp);
    
  return [[nodes autorelease] makeImmutableCopyOnFail: NO];
}

- (NSArray *)subNodeNames 
{
  return [fsnodeRep directoryContentsAtPath: path];
}

- (NSArray *)subNodesOfParent
{
  CREATE_AUTORELEASE_POOL(arp);
  NSMutableArray *nodes = [NSMutableArray array];
  NSArray *fnames = [fsnodeRep directoryContentsAtPath: [self parentPath]];
  FSNode *pnd = nil;
  NSUInteger i;
  
  if (parent != nil) {
    pnd = [parent parent];
  }
  
  for (i = 0; i < [fnames count]; i++) {
    NSString *fname = [fnames objectAtIndex: i];
    FSNode *node = [[FSNode alloc] initWithRelativePath: fname parent: pnd];

    [nodes addObject: node];
    RELEASE (node);
  }
  
  RETAIN (nodes);
  RELEASE (arp);
    
  return [[nodes autorelease] makeImmutableCopyOnFail: NO];
}

- (NSArray *)subNodeNamesOfParent
{
  return [fsnodeRep directoryContentsAtPath: [self parentPath]];
}

+ (NSArray *)nodeComponentsToNode:(FSNode *)anode
{
  CREATE_AUTORELEASE_POOL(arp);
  NSArray *pcomps = [self pathComponentsToNode: anode];
  NSMutableArray *components = [NSMutableArray array];
  NSUInteger i;
  
  for (i = 0; i < [pcomps count]; i++) {
    NSString *pcomp = [pcomps objectAtIndex: i];
    FSNode *pnode = (i == 0) ? nil : [components objectAtIndex: (i-1)];
    FSNode *node = [self nodeWithRelativePath: pcomp parent: pnode];
    
    [components insertObject: node atIndex: [components count]];
  }
  
  RETAIN (components);
  RELEASE (arp);
  
  return [[components autorelease] makeImmutableCopyOnFail: NO];
}

+ (NSArray *)pathComponentsToNode:(FSNode *)anode
{
  return [[anode path] pathComponents];
}

+ (NSArray *)nodeComponentsFromNode:(FSNode *)firstNode 
                             toNode:(FSNode *)secondNode
{
  if ([secondNode isSubnodeOfNode: firstNode])
    {
      CREATE_AUTORELEASE_POOL(arp);
      NSString *p1 = [firstNode path];
      NSString *p2 = [secondNode path];
      NSUInteger index = ([p1 isEqual: path_separator()]) ? [p1 length] : ([p1 length] +1);
      NSArray *pcomps = [[p2 substringFromIndex: index] pathComponents];
      NSMutableArray *components = [NSMutableArray array];
      FSNode *node;
      NSUInteger i;
    
      node = [self nodeWithPath: p1];
      [components addObject: node];
    
      for (i = 0; i < [pcomps count]; i++)
        {
          FSNode *pnode = [components objectAtIndex: i];
          NSString *rpath = [pcomps objectAtIndex: i];
      
          node = [self nodeWithRelativePath: rpath parent: pnode];
          [components insertObject: node atIndex: [components count]];
        }
    
      RETAIN (components);
      RELEASE (arp);
    
      return [[components autorelease] makeImmutableCopyOnFail: NO];
    }
  else if ([secondNode isEqual: firstNode])
    {
      return [NSArray arrayWithObject: firstNode];
    }

  return nil;
}

+ (NSArray *)pathComponentsFromNode:(FSNode *)firstNode 
                             toNode:(FSNode *)secondNode
{
  if ([secondNode isSubnodeOfNode: firstNode])
    {
      NSString *p1 = [firstNode path];
      NSString *p2 = [secondNode path];
      int index = ([p1 isEqual: path_separator()]) ? [p1 length] : ([p1 length] +1);
    
      return [[p2 substringFromIndex: index] pathComponents];
    }
  else if ([secondNode isEqual: firstNode])
    {
      return [NSArray arrayWithObject: [firstNode name]];
    }

  return nil;
}

+ (NSArray *)pathsOfNodes:(NSArray *)nodes
{
  CREATE_AUTORELEASE_POOL(arp);
  NSMutableArray *paths = [NSMutableArray array];
  NSUInteger i;
  
  for (i = 0; i < [nodes count]; i++) {
    [paths addObject: [[nodes objectAtIndex: i] path]];
  }
  
  RETAIN (paths);
  RELEASE (arp);
  
  return [[paths autorelease] makeImmutableCopyOnFail: NO];
}

+ (NSUInteger)indexOfNode:(FSNode *)anode 
               inComponents:(NSArray *)nodes
{
  return [nodes indexOfObject: anode];
}

+ (NSUInteger)indexOfNodeWithPath:(NSString *)apath 
                       inComponents:(NSArray *)nodes
{
  NSUInteger i;

  for (i = 0; i < [nodes count]; i++) {
    FSNode *node = [nodes objectAtIndex: i];

    if ([[node path] isEqual: apath]) {
      return i;
    }
  }
  
  return NSNotFound;
}

+ (FSNode *)subnodeWithName:(NSString *)aname 
                 inSubnodes:(NSArray *)subnodes
{
  NSUInteger i;

  for (i = 0; i < [subnodes count]; i++) {
    FSNode *node = [subnodes objectAtIndex: i];

    if ([node isValid] && [[node name] isEqual: aname]) {
      return node;
    }
  }
  
  return nil;
}

+ (FSNode *)subnodeWithPath:(NSString *)apath 
                 inSubnodes:(NSArray *)subnodes
{
  NSUInteger i;

  for (i = 0; i < [subnodes count]; i++)
    {
      FSNode *node = [subnodes objectAtIndex: i];

      if ([node isValid] && [[node path] isEqual: apath])
        {
          return node;
        }
    }
  
  return nil;
}

+ (BOOL)pathOfNode:(FSNode *)anode
        isEqualOrDescendentOfPath:(NSString *)apath
                  containingFiles:(NSArray *)files
{
  NSString *nodepath = [anode path];
  
  if ([nodepath isEqual: apath])
    return YES;

  if (isSubpathOfPath(apath, nodepath))
    {
      NSUInteger i;

      if (files == nil)
        {
          return YES;
        }
      else
        {
          for (i = 0; i < [files count]; i++)
            {
              NSString *fname = [files objectAtIndex: i];
              NSString *fpath = [apath stringByAppendingPathComponent: fname];

              if (([fpath isEqual: nodepath]) || (isSubpathOfPath(fpath, nodepath)))
                {
                  return YES;
                }
            }
        }
    }

  return NO;
}

- (FSNode *)parent
{
  return parent;
}

- (NSString *)parentPath
{
  return [path stringByDeletingLastPathComponent];
}

- (NSString *)parentName
{
  return [parent name];
}

- (BOOL)isSubnodeOfNode:(FSNode *)anode
{
  return isSubpathOfPath([anode path], path);
}

- (BOOL)isSubnodeOfPath:(NSString *)apath
{
  return isSubpathOfPath(apath, path);
}

- (BOOL)isParentOfNode:(FSNode *)anode
{
  return isSubpathOfPath(path, [anode path]);
}

- (BOOL)isParentOfPath:(NSString *)apath
{
  return isSubpathOfPath(path, apath);
}

- (NSString *)path
{
  return path;
}

- (NSString *)relativePath
{
  return relativePath;
}

/** use as never-translated name */
- (NSString *)lastPathComponent
{
  return lastPathComponent;
}

/* What a disk goes by: its file system label, as the application's volume
 * naming reads it, or "System Disk" for a root without one; nil for
 * anything that is not a disk. Its name is never a file name, so no
 * extension is hidden in it. */
static NSString *volumeNameOfPath(NSString *path)
{
  NSString *label = [[FSNodeRep sharedInstance] nameOfVolumeAtPath:path];

  if (label != nil) {
    return label;
  }
  if ([path isEqualToString:@"/"]) {
    return NSLocalizedStringFromTableInBundle(@"System Disk", nil,
                                              [NSBundle bundleForClass:[FSNode class]], @"");
  }
  return nil;
}

/** essentially lastPathComponent which might be translated */
- (NSString *)name
{
  NSString *volumeName = volumeNameOfPath(path);

  if (volumeName != nil) {
    return volumeName;
  }
  return name;
}

- (NSString *)displayName
{
  NSString *volumeName = volumeNameOfPath(path);

  if (volumeName != nil) {
    return volumeName;
  }
  /* The global display mode is the user's "show all filename extensions"
   * choice (GSFilenameExtensionDisplayAll); it already exists as a Workspace
   * preference, so the file's own bit is combined with it rather than with
   * a second key. */
  return GSDisplayNameForFilenameHidingExtension(name, GSCurrentExtensionDisplayMode(),
                                                 [fsnodeRep isExtensionHiddenForPath: path]);
}

- (NSString *)fileType
{
  [self loadAttributesIfNeeded];

  if (attributes && (fileType == nil)) {
    ASSIGN (fileType, [attributes fileType]);
  }
  return (fileType ? fileType : (NSString *)[NSString string]);
}

- (NSString *)application
{
  if ([self isApplication] == NO) {
    return application;
  }
  return nil;
}

- (void)setTypeFlags
{
  flags.plain = 0;
  flags.directory = 0;
  flags.link = 0;
  flags.socket = 0;
  flags.charspecial = 0;
  flags.blockspecial = 0;
  flags.mountpoint = 0;
  flags.application = 0;
  flags.package = 0;
  flags.unknown = 0;

  [self loadAttributesIfNeeded];

  if (fileType == nil) {
    [self fileType];
  }
  
  if (fileType) {
    if (fileType == NSFileTypeRegular) {
      flags.plain = 1;

    } else if (fileType == NSFileTypeDirectory) {
	    NSString *defApp = nil, *type = nil;

	    [ws getInfoForFile: path application: &defApp type: &type]; 
      
      if (defApp) {
        ASSIGN (application, defApp);
      }
      
      flags.directory = 1;

	    if (type == NSApplicationFileType) {
        /* Verify bundle structure: check for Resources/Info.plist
         * or Resources/Info-gnustep.plist to avoid treating bare
         * directories with a .app suffix as apps. Also reject
         * directories that contain a GNUmakefile at the root (likely
         * a source tree, not a built bundle). */
        NSString *plistPath = [path stringByAppendingPathComponent: @"Resources/Info.plist"];
        NSString *gnustepPlistPath = [path stringByAppendingPathComponent: @"Resources/Info-gnustep.plist"];
        NSString *makefilePath = [path stringByAppendingPathComponent: @"GNUmakefile"];
        BOOL hasPlist = ([fm fileExistsAtPath: plistPath] || [fm fileExistsAtPath: gnustepPlistPath]);
        BOOL hasMakefile = [fm fileExistsAtPath: makefilePath];
        if (hasPlist && !hasMakefile) {
          flags.application = 1;
          flags.package = 1;
        } else if (hasPlist == NO) {
          /* Not a valid bundle at all — don't set package either,
           * so double-click navigates into it as a plain directory. */
        }
	    } else if ([FSNode isPackageDirectoryAtPath: path]) {
        flags.package = 1;
      }

    } else if (fileType == NSFileTypeSymbolicLink) {
      NSDictionary *attrs = [fm fileAttributesAtPath: path traverseLink: YES];

      if (attrs) {
        [self setFlagsForSymLink: attrs];
      }

      flags.link = 1;
    } else if (fileType == NSFileTypeSocket) {
      flags.socket = 1;
    } else if (fileType == NSFileTypeCharacterSpecial) {
      flags.charspecial = 1;
    } else if (fileType == NSFileTypeBlockSpecial) {
      flags.blockspecial = 1;
    } else {
      flags.unknown = 1;
    } 
  } else {
    flags.unknown = 1;
  }
}

- (void)setFlagsForSymLink:(NSDictionary *)attrs
{  
  NSString *ftype = [attrs fileType];

  if (ftype == NSFileTypeRegular) {
    flags.plain = 1;

  } else if (ftype == NSFileTypeDirectory) {
	  NSString *defApp = nil, *type = nil;

	  [ws getInfoForFile: path application: &defApp type: &type]; 
      
    if (defApp) {
      ASSIGN (application, defApp);
    }
    
      flags.directory = 1;

	    if (type == NSApplicationFileType) {
        /* Verify bundle structure: check for Resources/Info.plist
         * or Resources/Info-gnustep.plist to avoid treating bare
         * directories with a .app suffix as apps. Also reject
         * directories that contain a GNUmakefile at the root (likely
         * a source tree, not a built bundle). */
        NSString *plistPath = [path stringByAppendingPathComponent: @"Resources/Info.plist"];
        NSString *gnustepPlistPath = [path stringByAppendingPathComponent: @"Resources/Info-gnustep.plist"];
        NSString *makefilePath = [path stringByAppendingPathComponent: @"GNUmakefile"];
        BOOL hasPlist = ([fm fileExistsAtPath: plistPath] || [fm fileExistsAtPath: gnustepPlistPath]);
        BOOL hasMakefile = [fm fileExistsAtPath: makefilePath];
        if (hasPlist && !hasMakefile) {
          flags.application = 1;
          flags.package = 1;
        } else if (hasPlist == NO) {
          /* Not a valid bundle at all — don't set package either,
           * so double-click navigates into it as a plain directory. */
        }
	    } else if ([FSNode isPackageDirectoryAtPath: path]) {
        flags.package = 1;
      } else if (type == NSFilesystemFileType) {
        flags.mountpoint = 1;
      } 

    } else if (ftype == NSFileTypeSymbolicLink) {
      attrs = [fm fileAttributesAtPath: path traverseLink: YES];
    if (attrs) {
      [self setFlagsForSymLink: attrs];
    }
  } else if (ftype == NSFileTypeSocket) {
    flags.socket = 1;
  } else if (ftype == NSFileTypeCharacterSpecial) {
    flags.charspecial = 1;
  } else if (ftype == NSFileTypeBlockSpecial) {
    flags.blockspecial = 1;
  } else {
    flags.unknown = 1;
  } 

  ASSIGN (typeDescription, NSLocalizedStringFromTableInBundle(@"symbolic link", nil, [NSBundle bundleForClass:[self class]], @""));
}

/* Native GNUstep description of the kind of a plain file, based on the
   extension map that make_services builds (.GNUstepAppList).  Prefers the
   human-readable type name an application declares for the extension
   (e.g. "Text Document"), then the name of the application that opens the
   file (e.g. "TextEdit document").  Returns nil if nothing is registered. */
- (NSString *)typeDescriptionForPlainFile
{
  NSString *ext = [[path pathExtension] lowercaseString];
  NSDictionary *apps;

  NSString *known;

  if (ext == nil || [ext length] == 0)
    {
      return nil;
    }
  known = [FSNKindNames kindForExtension: ext];
  if (known != nil)
    {
      return known;
    }
  apps = [ws infoForExtension: ext];
  if (apps == nil || [apps count] == 0)
    {
      return nil;
    }

  /* Prefer a declared human-readable type name from any application that
     opens this kind of file (keys sorted for determinism). */
  {
    NSArray *names = [[apps allKeys] sortedArrayUsingSelector:
      @selector(compare:)];
    NSEnumerator *e = [names objectEnumerator];
    NSString *appName;

    while ((appName = [e nextObject]) != nil)
      {
        NSDictionary *typeInfo = [apps objectForKey: appName];
        NSString *human = [typeInfo objectForKey: @"NSHumanReadableName"];
        NSString *typeName;

        if (human == nil)
          {
            human = [typeInfo objectForKey: @"NSTypeName"];
          }
        typeName = human;
        /* Applications often declare a pasteboard type or UTI here. */
        if ([typeName length] > 0 && ![FSNKindNames isIdentifierName: typeName])
          {
            return typeName;
          }
      }
  }

  /* Otherwise name the application that would open the file. */
  {
    NSString *appName = [ws getBestAppInRole: nil forExtension: ext];
    NSString *doc = NSLocalizedStringFromTableInBundle(@"document", nil,
      [NSBundle bundleForClass:[self class]], @"");

    if (appName == nil)
      {
        appName = [[apps allKeys] objectAtIndex: 0];
      }
    if (appName != nil && [appName length] > 0)
      {
        appName = [appName stringByDeletingPathExtension];
        return [NSString stringWithFormat: @"%@ %@", appName, doc];
      }
  }
  return nil;
}

- (NSString *)typeDescription
{
  if (typeDescription == nil) {
    if ([self isPlain]) {
      if ([self isExecutable])
        {
          /* Files with the execute bit set are executables, regardless of
             what application would open them. */
          ASSIGN (typeDescription, NSLocalizedStringFromTableInBundle(@"executable", nil, [NSBundle bundleForClass:[self class]], @""));
        }
      else
        {
          NSString *desc = [self typeDescriptionForPlainFile];
          if (desc != nil)
            {
              ASSIGN (typeDescription, desc);
            }
          else
            {
              ASSIGN (typeDescription, NSLocalizedStringFromTableInBundle(@"plain file", nil, [NSBundle bundleForClass:[self class]], @""));
            }
        }
    } else if ([self isDirectory]) {
      if ([self isApplication]) {
        ASSIGN (typeDescription, NSLocalizedStringFromTableInBundle(@"application", nil, [NSBundle bundleForClass:[self class]], @""));
      } else if ([self isPackage]) {
        ASSIGN (typeDescription, NSLocalizedStringFromTableInBundle(@"package", nil, [NSBundle bundleForClass:[self class]], @""));
      } else if ([self isMountPoint]) {
        ASSIGN (typeDescription, NSLocalizedStringFromTableInBundle(@"mount point", nil, [NSBundle bundleForClass:[self class]], @""));
      } else {
        ASSIGN (typeDescription, NSLocalizedStringFromTableInBundle(@"directory", nil, [NSBundle bundleForClass:[self class]], @""));
      }
    } else if ([self isLink]) {
      ASSIGN (typeDescription, NSLocalizedStringFromTableInBundle(@"symbolic link", nil, [NSBundle bundleForClass:[self class]], @""));
    } else if ([self isSocket]) {
      ASSIGN (typeDescription, NSLocalizedStringFromTableInBundle(@"socket", nil, [NSBundle bundleForClass:[self class]], @""));
    } else if ([self isCharspecial]) {
      ASSIGN (typeDescription, NSLocalizedStringFromTableInBundle(@"character special", nil, [NSBundle bundleForClass:[self class]], @""));
    } else if ([self isBlockspecial]) {
      ASSIGN (typeDescription, NSLocalizedStringFromTableInBundle(@"block special", nil, [NSBundle bundleForClass:[self class]], @""));
    } else {
      ASSIGN (typeDescription, NSLocalizedStringFromTableInBundle(@"unknown", nil, [NSBundle bundleForClass:[self class]], @""));
    }
  }

  return typeDescription;
}

- (NSDate *)creationDate
{
  [self loadAttributesIfNeeded];

  if (attributes && (crDate == nil)) {
    ASSIGN (crDate, [attributes fileCreationDate]);
  }
  return (crDate ? crDate : (NSDate *)[NSDate date]);
}

/* Not cached: "Today" turns into "Yesterday" at midnight. */
static NSString *
finderDateText(NSDate *date)
{
  return FSNFinderDateDescription (date, [NSDate date], YES, nil);
}

- (NSString *)crDateDescription
{
  return finderDateText ([self creationDate]);
}

- (NSDate *)modificationDate
{
  [self loadAttributesIfNeeded];

  if (attributes && (modDate == nil)) {
    ASSIGN (modDate, [attributes fileModificationDate]);
  }
  return (modDate ? modDate : (NSDate *)[NSDate date]);
}

- (NSString *)modDateDescription
{
  return finderDateText ([self modificationDate]);
}

- (unsigned long long)fileSize
{
  [self loadAttributesIfNeeded];

  if ((filesize == 0) && attributes) {
    filesize = [attributes fileSize];
  }
  return filesize;
}


- (NSString *)sizeDescription
{
  unsigned long long fsize = [self fileSize];
  NSString *sizeStr;

  sizeStr = sizeDescription(fsize);
    
  return sizeStr;
}

- (NSString *)owner
{
  [self loadAttributesIfNeeded];

  if (attributes && (owner == nil)) {
    ASSIGN (owner, [attributes fileOwnerAccountName]);
  }
  return (owner ? owner : (NSString *)[NSString string]);
}

- (NSNumber *)ownerId
{
  [self loadAttributesIfNeeded];

  if (attributes && (ownerId == nil)) {
    ASSIGN (ownerId, [attributes objectForKey: NSFileOwnerAccountID]);
  }
  return (ownerId ? ownerId : [NSNumber numberWithInt: 0]);
}

- (NSString *)group
{
  [self loadAttributesIfNeeded];

  if (attributes && (group == nil)) {
    ASSIGN (group, [attributes fileGroupOwnerAccountName]);
  }
  return (group ? group : (NSString *)[NSString string]);
}

- (NSNumber *)groupId
{
  [self loadAttributesIfNeeded];

  if (attributes && (groupId == nil)) {
    ASSIGN (groupId, [attributes objectForKey: NSFileGroupOwnerAccountID]);
  }
  return (groupId ? groupId : [NSNumber numberWithInt: 0]);
}

- (unsigned long)permissions
{
  [self loadAttributesIfNeeded];

  if ((permissions == 0) && attributes) {
    permissions = [attributes filePosixPermissions];
  }
  return permissions;
}

- (BOOL)isPlain 
{
  if (flags.plain == -1) {
    [self setTypeFlags];
  }
  return (flags.plain ? YES : NO);  
}

- (BOOL)isDirectory 
{
  if (flags.directory == -1) {
    [self setTypeFlags];
  }
  return (flags.directory ? YES : NO);
}

- (BOOL)isLink 
{
  if (flags.link == -1) {
    [self setTypeFlags];
  }
  return (flags.link ? YES : NO);
}

- (BOOL)isSocket
{
  if (flags.socket == -1) {
    [self setTypeFlags];
  }
  return (flags.socket ? YES : NO);
}

- (BOOL)isCharspecial
{
  if (flags.charspecial == -1) {
    [self setTypeFlags];
  }
  return (flags.charspecial ? YES : NO);
}

- (BOOL)isBlockspecial
{
  if (flags.blockspecial == -1) {
    [self setTypeFlags];
  }
  return (flags.blockspecial ? YES : NO);
}

- (BOOL)isMountPoint
{
  if (flags.mountpoint == -1) {
    [self setTypeFlags];
  }

  if (flags.mountpoint) {
    return YES;
  }

  /* Also consult FSNodeRep global volumes (for e.g. FUSE mounts tracked by NetworkVolumeManager) */
  NSSet *vols = [[FSNodeRep sharedInstance] volumes];
  if (vols && [vols containsObject: path]) {
    return YES;
  }

  return NO;
}

- (void)setMountPoint:(BOOL)value
{
  flags.mountpoint = value;
}

/* The one place that decides whether a directory is shown as a single item
 * (opened with its application, browsable only via Open as Folder). The
 * workspace's file-type guess is not consulted: it called any folder with a
 * registered extension a package. .app is decided by -setTypeFlags, which
 * also demands a valid bundle structure. */
+ (BOOL)isPackageExtension:(NSString *)ext
{
  static NSSet *exts = nil;

  if (exts == nil) {
    exts = [[NSSet alloc] initWithObjects:
      @"rtfd", @"pages", @"numbers", @"key", @"bundle", @"plugin",
      @"kext", @"prefpane", @"playground", @"xcodeproj",
      @"xcworkspace", @"qlgenerator", @"mdimporter", @"saver", @"wdgt",
      @"component", @"vst", @"vst3", @"appex", @"xpc", @"dsym", @"workflow",
      @"action", @"photoslibrary", @"nib", @"gorm", @"theme", @"service", nil];
  }
  return [exts containsObject: [ext lowercaseString]];
}

+ (BOOL)isPackageDirectoryAtPath:(NSString *)path
{
  GSFileMetadata *md;

  if ([self isPackageExtension: [path pathExtension]]) {
    return YES;
  }
  /* Finder's kHasBundle marks a folder as a package whatever its name. */
  md = [GSFileMetadata metadataForFileAtPath: path];
  return (md != nil && [md hasBundle]);
}

- (BOOL)isApplication 
{
  if (flags.application == -1) {
    [self setTypeFlags];
  }
  return (flags.application ? YES : NO);
}

- (BOOL)isPackage
{
  if (flags.package == -1) {
    [self setTypeFlags];
  }
  return (flags.package ? YES : NO);
}

- (BOOL)isReadable 
{
  if (flags.readable == -1) {
    flags.readable = [fm isReadableFileAtPath: path];
  }
  return (flags.readable ? YES : NO);
}

- (BOOL)isWritable 
{
  if (flags.writable == -1) {
    flags.writable = [fm isWritableFileAtPath: path];
  }
  return (flags.writable ? YES : NO);
}

- (void)checkWritable
{
  flags.writable = [fm isWritableFileAtPath: path];
}

- (BOOL)isParentWritable
{
  return [fm isWritableFileAtPath: [self parentPath]];
}

- (BOOL)isExecutable
{
  if (flags.executable == -1) {
    flags.executable = [fm isExecutableFileAtPath: path];
  }
  return (flags.executable ? YES : NO);
}

- (BOOL)isDeletable
{
  if (flags.deletable == -1) {
    flags.deletable = [fm isDeletableFileAtPath: path];
  }
  return (flags.deletable ? YES : NO);
}

- (BOOL)isLocked
{
  return [fsnodeRep isNodeLocked: self];
}

- (BOOL)isNameLocked
{
  return [fsnodeRep isNameLockedForPath: path];
}

- (BOOL)isFinderInvisible
{
    if ([self isPlain] || [self isDirectory])
        return [[fsnodeRep metadataProvider] isInvisibleAtPath: path];
    return NO;
}

- (BOOL)isValid
{
  BOOL valid;

  [self loadAttributesIfNeeded];

  valid = (attributes != nil);

  if (valid) {
    valid = [fm fileExistsAtPath: path];

    if ((valid == NO) && flags.link) {
      valid = ([fm fileAttributesAtPath: path traverseLink: NO] != nil);
    }
  }

  return valid;
}

- (BOOL)hasValidPath
{
  return [fm fileExistsAtPath: path];
}

- (BOOL)isReserved
{
  return [fsnodeRep isReservedName: name];
}

- (BOOL)willBeValidAfterFileOperation:(NSDictionary *)opinfo
{
  NSString *operation = [opinfo objectForKey: @"operation"];
  NSString *source = [opinfo objectForKey: @"source"];
  NSString *destination = [opinfo objectForKey: @"destination"];
  NSArray *files = [opinfo objectForKey: @"files"];
  NSUInteger i;

  if ([operation isEqual: @"WorkspaceRenameOperation"]) {      
    files = [NSArray arrayWithObject: [source lastPathComponent]]; 
    source = [source stringByDeletingLastPathComponent];            
  } 

  /* Unmount operations: the node will not be valid after the volume is gone */
  if ([operation isEqual: @"UnmountOperation"]) {
    NSString *unmountedPath = [opinfo objectForKey: @"unmounted"];
    if (unmountedPath) {
      if ([path isEqual: unmountedPath] || isSubpathOfPath(unmountedPath, path)) {
        return NO;
      }
    }
  }

  if ([self isSubnodeOfPath: source]) {
    if ([operation isEqual: NSWorkspaceMoveOperation]
        || [operation isEqual: NSWorkspaceDestroyOperation]
        || [operation isEqual: @"WorkspaceRenameOperation"]
			  || [operation isEqual: NSWorkspaceRecycleOperation]
			  || [operation isEqual: @"WorkspaceRecycleOutOperation"]
			  || [operation isEqual: @"WorkspaceemptyTrashOperation"]) { 
      for (i = 0; i < [files count]; i++) {
        NSString *fname = [files objectAtIndex: i];
        NSString *fpath = [source stringByAppendingPathComponent: fname];

        if ([path isEqual: fpath] || [self isSubnodeOfPath: fpath]) {  
          return NO;      
        }
      }
    } 
  }

  if ([self isSubnodeOfPath: destination]) {
    if ([operation isEqual: NSWorkspaceMoveOperation]
          || [operation isEqual: NSWorkspaceCopyOperation]
          || [operation isEqual: NSWorkspaceLinkOperation]
	|| [operation isEqual: NSWorkspaceRecycleOperation]
	|| [operation isEqual: @"WorkspaceRecycleOutOperation"]) { 
      for (i = 0; i < [files count]; i++) {
        NSString *fname = [files objectAtIndex: i];
        NSString *fpath = [destination stringByAppendingPathComponent: fname];

        if ([path isEqual: fpath]) {
          NSString *srcpath = [source stringByAppendingPathComponent: fname];
          NSDictionary *attrs = [fm fileAttributesAtPath: srcpath 
                                            traverseLink: NO];
          if ((attrs == nil) 
                      || ([[attrs fileType] isEqual: [self fileType]] == NO)) {
            return NO;
          }

        } else if ([self isSubnodeOfPath: fpath]) {  
          NSString *ppart = subtractFirstPartFromPath(path, fpath);
          NSString *srcpath = [source stringByAppendingPathComponent: fname];
          
          srcpath = [srcpath stringByAppendingPathComponent: ppart];

          if ([fm fileExistsAtPath: srcpath]) {
            NSDictionary *attrs = [fm fileAttributesAtPath: srcpath  
                                              traverseLink: NO];
            if ((attrs == nil) 
                        || ([[attrs fileType] isEqual: [self fileType]] == NO)) {
              return NO;
            }
          } else {
            return NO;
          }
        }
      }
    }
  }
  
  return YES;
}

- (BOOL)involvedByFileOperation:(NSDictionary *)opinfo
{
  NSString *operation = [opinfo objectForKey: @"operation"];
  NSString *source = [opinfo objectForKey: @"source"];
  NSString *destination = [opinfo objectForKey: @"destination"];	 
  NSArray *files = [opinfo objectForKey: @"files"];    
  NSUInteger i;  	 

  /* Special handling for unmount operations */
  if ([operation isEqual: @"UnmountOperation"]) {
    NSString *unmountedPath = [opinfo objectForKey: @"unmounted"];
    if (unmountedPath) {
      /* Check if this node is the unmounted path or a subpath */
      if ([path isEqual: unmountedPath] || isSubpathOfPath(unmountedPath, path)) {
        return YES;
      }
    }
  }

  if ([operation isEqual: @"WorkspaceRenameOperation"])
    {
      files = [NSArray arrayWithObject: [source lastPathComponent]];
      source = [source stringByDeletingLastPathComponent];
      destination = [destination stringByDeletingLastPathComponent];
    }

  if ([path isEqual: source] || [path isEqual: destination])
    {
      return YES;
    }

  if (isSubpathOfPath(source, path))
    {
      for (i = 0; i < [files count]; i++)
        {
          NSString *fname = [files objectAtIndex: i];
          NSString *fpath = [source stringByAppendingPathComponent: fname];

          if (([fpath isEqual: path]) || (isSubpathOfPath(fpath, path)))
            {
              return YES;
            }
        }
    }

  if ([operation isEqual: @"WorkspaceRenameOperation"])
    {
      destination = [opinfo objectForKey: @"destination"];
      files = [NSArray arrayWithObject: [destination lastPathComponent]];
      destination = [destination stringByDeletingLastPathComponent];
    }

  if (isSubpathOfPath(destination, path))
    {
      for (i = 0; i < [files count]; i++)
        {
          NSString *fname = [files objectAtIndex: i];
          NSString *fpath = [destination stringByAppendingPathComponent: fname];

          if (([fpath isEqual: path]) || (isSubpathOfPath(fpath, path)))
            {
              return YES;
            }
        }
    }

  return NO;
}

@end


/* Case-insensitive, digit runs by value ("file2" before "file10"), files and
 * folders mixed.  Written out because GNUstep's localizedStandardCompare:
 * does none of that and its numeric search drops the case folding. */
static NSComparisonResult
FSNFinderNameCompare(NSString *n1, NSString *n2)
{
  NSCharacterSet *digits = [NSCharacterSet decimalDigitCharacterSet];
  NSUInteger l1 = [n1 length], l2 = [n2 length], i = 0, j = 0;

  while (i < l1 && j < l2)
    {
      BOOL d1 = [digits characterIsMember: [n1 characterAtIndex: i]];
      BOOL d2 = [digits characterIsMember: [n2 characterAtIndex: j]];

      if (d1 && d2)
        {
          NSUInteger si = i, sj = j, zi, zj;

          while (i < l1 && [digits characterIsMember: [n1 characterAtIndex: i]]) i++;
          while (j < l2 && [digits characterIsMember: [n2 characterAtIndex: j]]) j++;
          /* Leading zeros do not count; a longer run is the bigger number. */
          for (zi = si; zi + 1 < i && [n1 characterAtIndex: zi] == '0'; zi++);
          for (zj = sj; zj + 1 < j && [n2 characterAtIndex: zj] == '0'; zj++);
          if ((i - zi) != (j - zj))
            {
              return (i - zi) < (j - zj) ? NSOrderedAscending : NSOrderedDescending;
            }
          {
            NSComparisonResult r = [[n1 substringWithRange: NSMakeRange (zi, i - zi)]
                                     compare: [n2 substringWithRange: NSMakeRange (zj, j - zj)]];
            if (r != NSOrderedSame) return r;
          }
        }
      else
        {
          NSString *c1 = [n1 substringWithRange: NSMakeRange (i, 1)];
          NSString *c2 = [n2 substringWithRange: NSMakeRange (j, 1)];
          NSComparisonResult r;

          /* A digit sorts before any other character, as in the standard order. */
          if (d1 != d2) return d1 ? NSOrderedAscending : NSOrderedDescending;
          r = [c1 caseInsensitiveCompare: c2];
          if (r != NSOrderedSame) return r;
          i++;
          j++;
        }
    }
  if (i < l1) return NSOrderedDescending;
  if (j < l2) return NSOrderedAscending;
  return NSOrderedSame;
}

@implementation FSNode (Comparing)

- (NSComparisonResult)compareAccordingToPath:(FSNode *)aNode
{
  return [path compare: [aNode path]];
}

- (NSComparisonResult)compareAccordingToName:(FSNode *)aNode
{
  /* Finder orders by the name it shows (an application without .app). */
  return FSNFinderNameCompare ([self displayName], [aNode displayName]);
}

- (NSComparisonResult)compareAccordingToParent:(FSNode *)aNode
{
  CREATE_AUTORELEASE_POOL(pool);
  NSString *p1 = [self parentPath];
  NSString *p2 = [aNode parentPath];
  NSComparisonResult result = [p1 compare: p2];
  RELEASE (pool);
  return result;
}

- (NSComparisonResult)compareAccordingToKind:(FSNode *)aNode
{
  unsigned i1, i2;

  if ([self isDirectory]) { 
    i1 = 2; 
  } else if ([self isExecutable]) { 
    i1 = 1; 
  } else { 
    i1 = 0; 
  } 

  if ([aNode isDirectory]) { 
    i2 = 2; 
  } else if ([aNode isExecutable]) { 
    i2 = 1; 
  } else { 
    i2 = 0; 
  } 

  if (i1 == i2) {	
    return [self compareAccordingToExtension: aNode];
  }   

  return ((i1 > i2) ? NSOrderedAscending : NSOrderedDescending);
}

- (NSComparisonResult)compareAccordingToExtension:(FSNode *)aNode
{
  NSString *e1 = [[self path] pathExtension];
  NSString *e2 = [[aNode path] pathExtension];
  
  if ([e1 isEqual: e2]) {
    return [self compareAccordingToName: aNode];
  }
  
  return [e1 caseInsensitiveCompare: e2];
}

- (NSComparisonResult)compareAccordingToDate:(FSNode *)aNode
{
  return [[aNode modificationDate] compare: [self modificationDate]];
}

- (NSComparisonResult)compareAccordingToCrDate:(FSNode *)aNode
{
  return [[aNode creationDate] compare: [self creationDate]];
}

- (NSComparisonResult)compareAccordingToSize:(FSNode *)aNode
{
  unsigned long long fs1 = [self fileSize];  
  unsigned long long fs2 = [aNode fileSize];  
  return (fs1 > fs2) ? NSOrderedAscending : NSOrderedDescending;
}

- (NSComparisonResult)compareAccordingToOwner:(FSNode *)aNode
{
  return [[self owner] compare: [aNode owner]]; 
}

- (NSComparisonResult)compareAccordingToGroup:(FSNode *)aNode
{
  return [[self group] compare: [aNode group]]; 
}

@end




