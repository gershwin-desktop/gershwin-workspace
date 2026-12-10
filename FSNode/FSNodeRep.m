/* FSNodeRep.m
 *  
 * Copyright (C) 2004-2016 Free Software Foundation, Inc.
 *
 * Author: Enrico Sersale <enrico@imago.ro>
 *         Riccardo Mottola <rm@gnu.org>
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

#include <math.h>
#include <dirent.h>
#include <string.h>
#ifdef _WIN32
#include <sys/stat.h>
#endif

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <GNUstepGUI/GSTheme.h>

#import "FSNodeRep.h"
#import "FSNFunctions.h"
#import "ExtendedInfo.h"
#import "config.h"
#import "FSNMetadataProvider.h"
#import "FSNDirEntry.h"


#ifdef HAVE_GETMNTINFO
  #include <sys/param.h>
  #include <sys/ucred.h>
  #include <sys/mount.h>
#ifdef HAVE_SYS_TYPES_H
  #include <sys/types.h>
#ifdef HAVE_SYS_STATVFS_H
  #include <sys/statvfs.h>
  #ifdef __NetBSD__
    #define statfs statvfs
  #endif
#endif
#endif /* HAVE_SYSTYPES */
#else 
  #if	defined(HAVE_GETMNTENT) && defined (MNT_DIR) \
	&& !defined(__FreeBSD__) && !defined(__NetBSD__) \
	&& !defined(__OpenBSD__) && !defined(__DragonFly__)
    #if	defined(HAVE_MNTENT_H)
      #include <mntent.h>
    #elif defined(HAVE_SYS_MNTENT_H)
      #include <sys/mntent.h>
    #else
      #undef HAVE_GETMNTENT
    #endif
  #endif
#endif

/* GNUstep's -fileSystemRepresentation returns UTF-16 on Windows, but the C
   library calls here take narrow strings, so use the UTF-8 form there. On
   the other platforms this is the plain -fileSystemRepresentation call. */
#ifdef _WIN32
#define GW_FSREP(path) [(path) UTF8String]
#else
#define GW_FSREP(path) [(path) fileSystemRepresentation]
#endif

#define LABEL_W_FACT (8.0)
#define FONT_H_FACT (1.5)

static FSNodeRep *shared = nil;

NSString * const FSNInfoTypeDefaultsKey = @"fsn_info_type";
NSString *const FSNVolumeNameDidChangeNotification = @"FSNVolumeNameDidChangeNotification";
NSString * const FSNExtendedInfoTypeDefaultsKey = @"extended_info_type";
NSString * const FSNLabelTextSizeDefaultsKey = @"labeltxtsize";

@implementation FSNodeRep (PrivateMethods)

+ (void)initialize
{
  static BOOL initialized = NO;

  if (initialized == NO) {
    if ([self class] == [FSNodeRep class]) {
      [FSNodeRep sharedInstance];     
    }
    initialized = YES;
  }
}

/*
 * Loads and caches named images
 * Images coming from GSTheme need to be recached on a theme change
 */
- (void)cacheIcons
{
  [multipleSelIcon release];
  multipleSelIcon = [[NSImage imageNamed:NSImageNameMultipleDocuments] retain];
  [trashIcon release];
  trashIcon = [[NSImage imageNamed:NSImageNameTrashEmpty] retain];
  [trashFullIcon release];
  trashFullIcon = [[NSImage imageNamed:NSImageNameTrashFull] retain];
}

- (id)initSharedInstance
{    
  self = [super init];
    
  if (self) {
    NSBundle *bundle = [NSBundle bundleForClass: [FSNodeRep class]];
    NSString *imagepath;
    BOOL isdir;
    NSString *libraryDir;
    NSNotificationCenter *nc;
    
    fm = [NSFileManager defaultManager];
    nc = [NSNotificationCenter defaultCenter];
          
    labelWFactor = LABEL_W_FACT;

    /* images coming form GSTheme */
    [self cacheIcons];

    /* images for which we provide our own resources */
    imagepath = [bundle pathForImageResource: @"FolderOpen"];
    openFolderIcon = [[NSImage alloc] initWithContentsOfFile: imagepath]; 
    imagepath = [bundle pathForImageResource: @"HardDisk"];
    hardDiskIcon = [[NSImage alloc] initWithContentsOfFile: imagepath]; 
    imagepath = [bundle pathForImageResource: @"HardDiskOpen"];
    openHardDiskIcon = [[NSImage alloc] initWithContentsOfFile: imagepath]; 
    
    iconsCache = [[FSNBoundedCache alloc] initWithCapacity: FSNIconCacheCapacity];
    rootPath = path_separator();
    RETAIN (rootPath);
    
    libraryDir = [NSSearchPathForDirectoriesInDomains(NSLibraryDirectory, NSUserDomainMask, YES) lastObject];
    if (([fm fileExistsAtPath: libraryDir isDirectory: &isdir] && isdir) == NO)
      {
        if ([fm createDirectoryAtPath: libraryDir attributes: nil] == NO)
          {
            [NSApp terminate: self];
          }
      }
    
    defSortOrder = FSNInfoNameType;
    hideSysFiles = NO;
    usesThumbnails = YES;
      
    lockedPaths = [NSMutableArray new];	
    hiddenPaths = [NSArray new];
    volumes = [[NSMutableSet alloc] initWithCapacity: 1];
    [self setVolumes:[[NSWorkspace sharedWorkspace] mountedRemovableMedia]];
    diskImageVolumes = [[NSMutableSet alloc] initWithCapacity: 1];
    reservedNames = [[NSMutableSet alloc] initWithCapacity: 1];
    
    [self loadExtendedInfoModules];

    /* we observe a theme change to re-cache icons */
    [nc addObserver:self selector:@selector(themeDidActivate:) name:GSThemeDidActivateNotification object:nil];
  }
    
  return self;
}

- (void)loadExtendedInfoModules
{
  NSString *bundlesDir;
  NSMutableArray *bundlesPaths;
  NSEnumerator *enumerator;
  NSMutableArray *loaded;
  NSUInteger i;
  
  bundlesPaths = [NSMutableArray array];

  enumerator = [NSSearchPathForDirectoriesInDomains
    (NSLibraryDirectory, NSAllDomainsMask, YES) objectEnumerator];
  while ((bundlesDir = [enumerator nextObject]) != nil)
    {
      bundlesDir = [bundlesDir stringByAppendingPathComponent: @"Bundles"];
      [bundlesPaths addObjectsFromArray:
	[self bundlesWithExtension: @"extinfo" inPath: bundlesDir]];
    }

  loaded = [NSMutableArray array];
  
  for (i = 0; i < [bundlesPaths count]; i++) {
    NSString *bpath = [bundlesPaths objectAtIndex: i];
    NSBundle *bundle = [NSBundle bundleWithPath: bpath];
     
    if (bundle) {
			Class principalClass = [bundle principalClass];

			if ([principalClass conformsToProtocol: @protocol(ExtendedInfo)]) {	
	      CREATE_AUTORELEASE_POOL (pool);
        id module = [[principalClass alloc] init];
	  		NSString *name = [module menuName];
        BOOL exists = NO;	
        int j;
        			
				for (j = 0; j < [loaded count]; j++) {
					if ([name isEqual: [[loaded objectAtIndex: j] menuName]]) {
						exists = YES;
						break;
					}
				}

				if (exists == NO) {
          [loaded addObject: module];
        }

	  		RELEASE ((id)module);			
        RELEASE (pool);		
			}
    }
  }
  
  ASSIGN (extInfoModules, loaded);
}

- (NSArray *)bundlesWithExtension:(NSString *)extension 
			   inPath:(NSString *)path
{
  NSMutableArray *bundleList = [NSMutableArray array];
  NSEnumerator *enumerator;
  NSString *dir;
  BOOL isDir;
  
  if ((([fm fileExistsAtPath: path isDirectory: &isDir]) && isDir) == NO) {
		return nil;
  }
	  
  enumerator = [[fm directoryContentsAtPath: path] objectEnumerator];
  while ((dir = [enumerator nextObject])) {
    if ([[dir pathExtension] isEqualToString: extension]) {
			[bundleList addObject: [path stringByAppendingPathComponent: dir]];
		}
  }
  
  return bundleList;
}

- (void)themeDidActivate:(id)sender
{
  /* we clean the cache of theme-derived images */
  [iconsCache removeAllObjects];
  [self cacheIcons];
}

@end


@implementation FSNodeRep 

- (void)dealloc
{
  RELEASE (extInfoModules);
  RELEASE (lockedPaths);
  RELEASE (volumes);
  RELEASE (diskImageVolumes);
  RELEASE (reservedNames);
  RELEASE (rootPath);
  RELEASE (hiddenPaths);
  RELEASE (iconsCache);
  RELEASE (tumbsCache);
  RELEASE (multipleSelIcon);
  RELEASE (openFolderIcon);
  RELEASE (hardDiskIcon);
  RELEASE (openHardDiskIcon);
  RELEASE (trashIcon);
  RELEASE (trashFullIcon);
        
  [super dealloc];
}

+ (BOOL)isInternalMetadataName:(NSString *)name
{
  /* "Icon\r" holds a folder's custom icon in its resource fork; Finder
   * never lists it, and it must not depend on the hide-system-files
   * setting that governs the invisible flag. ".gwsort" holds the folder's
   * sort order, which the user changes through the View menu, not as a file. */
  return ([name isEqualToString:@".DS_Store"] || [name isEqualToString:@".gwsort"] ||
          [name hasPrefix:@"._"] || [name isEqualToString:@"__MACOSX"] ||
          [name isEqualToString:@"Icon\r"]);
}

+ (FSNodeRep *)sharedInstance
{
  if (shared == nil)
    {
      shared = [[FSNodeRep alloc] initSharedInstance];
    }
  return shared;
}

- (NSArray *)directoryContentsAtPath:(NSString *)path
{
  NSArray *fnames = [fm directoryContentsAtPath: path];
  NSString *hdnFilePath = [path stringByAppendingPathComponent: @".hidden"];
  NSArray *hiddenNames = nil;

  if ([fm fileExistsAtPath: hdnFilePath])
    hiddenNames = [[NSString stringWithContentsOfFile: hdnFilePath] componentsSeparatedByString: @"\n"];

  {
    NSMutableArray *filteredNames = [NSMutableArray array];
    NSUInteger i;

    for (i = 0; i < [fnames count]; i++)
      {
        NSString *fname = [fnames objectAtIndex: i];

        if ([self isVisibleEntryName: fname
                  inDirectoryAtPath: path
                   withHiddenNames: hiddenNames])
          {
            [filteredNames addObject: fname];
          }
      }

    return filteredNames;
  }
}

- (NSArray *)directorySnapshotAtPath:(NSString *)path
{
  CREATE_AUTORELEASE_POOL(arp);
  NSMutableArray *entries = [NSMutableArray array];
  NSString *hdnFilePath = [path stringByAppendingPathComponent: @".hidden"];
  NSArray *hiddenNames = nil;
  const char *cpath = GW_FSREP(path);
  DIR *dir;
  struct dirent *dent;

  if ([fm fileExistsAtPath: hdnFilePath])
    hiddenNames = [[NSString stringWithContentsOfFile: hdnFilePath]
                     componentsSeparatedByString: @"\n"];

  dir = opendir(cpath);
  if (dir == NULL)
    {
      RETAIN (entries);
      RELEASE (arp);

      return [[entries autorelease] makeImmutableCopyOnFail: NO];
    }

  while ((dent = readdir(dir)) != NULL)
    {
      NSString *fname;
      FSNDirEntryKind kind;

      if (dent->d_name[0] == '.'
          && (dent->d_name[1] == '\0'
              || (dent->d_name[1] == '.' && dent->d_name[2] == '\0')))
        {
          continue;
        }

      fname = [[NSString alloc] initWithBytes: dent->d_name
                                       length: strlen(dent->d_name)
                                     encoding: NSUTF8StringEncoding];
      if (fname == nil)
        {
          fname = [NSString stringWithCString: dent->d_name];
        }

      if ([self isVisibleEntryName: fname
                inDirectoryAtPath: path
                 withHiddenNames: hiddenNames])
        {
#ifdef _WIN32
          /* MinGW's struct dirent has no d_type; stat() the entry instead. */
          {
            struct stat est;
            NSString *epath = [path stringByAppendingPathComponent: fname];

            if (stat(GW_FSREP(epath), &est) == 0)
              {
                if (S_ISDIR(est.st_mode))
                  kind = FSNDirEntryKindDirectory;
                else if (S_ISREG(est.st_mode))
                  kind = FSNDirEntryKindPlain;
                else
                  kind = FSNDirEntryKindUnknown;
              }
            else
              {
                kind = FSNDirEntryKindUnknown;
              }
          }
#else
          switch (dent->d_type)
            {
              case DT_DIR:
                kind = FSNDirEntryKindDirectory;
                break;
              case DT_REG:
                kind = FSNDirEntryKindPlain;
                break;
              case DT_LNK:
                kind = FSNDirEntryKindLink;
                break;
              default:
                kind = FSNDirEntryKindUnknown;
                break;
            }
#endif

          FSNDirEntry *dirEntry = [[FSNDirEntry alloc] initWithName: fname
                                                                kind: kind];
          [entries addObject: dirEntry];
          [dirEntry release];
        }

      [fname release];
    }

  closedir(dir);

  [entries sortUsingSelector: @selector(compare:)];

  RETAIN(entries);
  RELEASE(arp);

  return [[entries autorelease] makeImmutableCopyOnFail: NO];
}

/* Shared visibility filter for directory listings: YES if the entry is
 * shown (not filtered by internal-metadata rules, .hidden, hidden paths or
 * the hide-system-files preference). */
- (BOOL)isVisibleEntryName:(NSString *)fname
         inDirectoryAtPath:(NSString *)path
          withHiddenNames:(NSArray *)hiddenNames
{
  NSString *fpath = [path stringByAppendingPathComponent: fname];
  BOOL hidden = NO;

  /* Always hide internal metadata files */
  if ([FSNodeRep isInternalMetadataName: fname])
    hidden = YES;

  if (!hidden && [fname hasPrefix: @"."] && hideSysFiles)
    hidden = YES;

  if (!hidden && hiddenNames && [hiddenNames containsObject: fname])
    hidden = YES;

  if (!hidden && [hiddenPaths containsObject: fpath])
    hidden = YES;

  if (!hidden && hideSysFiles)
    {
      if ([self isFileInvisibleFromMetadataAtPath: fpath])
        hidden = YES;
    }

  return !hidden;
}

- (int)labelMargin
{
  return 4;
}

- (float)labelWFactor
{
  return labelWFactor;  
}

- (void)setLabelWFactor:(float)f
{
  labelWFactor = f;
}

- (float)heightOfFont:(NSFont *)font
{
//  return [font defaultLineHeightForFont];
  return ([font pointSize] * FONT_H_FACT);
}

- (int)defaultIconBaseShift
{
  return 12;
}

- (void)setDefaultSortOrder:(int)order
{
  defSortOrder = order;
}

- (unsigned int)defaultSortOrder
{
  return defSortOrder;
}

- (SEL)defaultCompareSelector
{
  SEL compareSel;

  switch(defSortOrder) {
    case FSNInfoNameType:
      compareSel = @selector(compareAccordingToName:);
      break;
    case FSNInfoKindType:
      compareSel = @selector(compareAccordingToKind:);
      break;
    case FSNInfoDateType:
      compareSel = @selector(compareAccordingToDate:);
      break;
    case FSNInfoSizeType:
      compareSel = @selector(compareAccordingToSize:);
      break;
    case FSNInfoOwnerType:
      compareSel = @selector(compareAccordingToOwner:);
      break;
    default:
      compareSel = @selector(compareAccordingToName:);
      break;
  }

  return compareSel;
}

- (unsigned int)sortOrderForDirectory:(NSString *)dirpath
{
  if ([fm isWritableFileAtPath: dirpath]) {
    NSString *dictPath = [dirpath stringByAppendingPathComponent: @".gwsort"];
    
    if ([fm fileExistsAtPath: dictPath]) {
      NSDictionary *sortDict = [NSDictionary dictionaryWithContentsOfFile: dictPath];
       
      if (sortDict) {
        return [[sortDict objectForKey: @"sort"] intValue];
      }   
    }
  } 
  
  return defSortOrder;
}

- (BOOL)setSortOrder:(FSNInfoType)order forDirectory:(NSString *)dirpath
{
  NSDictionary *sortDict;

  if ([fm isWritableFileAtPath:dirpath] == NO) {
    return NO;
  }

  sortDict = [NSDictionary dictionaryWithObject:[NSString stringWithFormat:@"%d", (int)order]
                                         forKey:@"sort"];
  if ([sortDict writeToFile:[dirpath stringByAppendingPathComponent:@".gwsort"]
                 atomically:YES] == NO) {
    return NO;
  }

  [[NSDistributedNotificationCenter defaultCenter]
      postNotificationName:@"GWSortTypeDidChangeNotification"
                    object:dirpath
                  userInfo:sortDict];
  return YES;
}

- (SEL)compareSelectorForDirectory:(NSString *)dirpath
{
  int order = [self sortOrderForDirectory: dirpath];
  SEL compareSel;

  switch(order) {
    case FSNInfoNameType:
      compareSel = @selector(compareAccordingToName:);
      break;
    case FSNInfoKindType:
      compareSel = @selector(compareAccordingToKind:);
      break;
    case FSNInfoDateType:
      compareSel = @selector(compareAccordingToDate:);
      break;
    case FSNInfoSizeType:
      compareSel = @selector(compareAccordingToSize:);
      break;
    case FSNInfoOwnerType:
      compareSel = @selector(compareAccordingToOwner:);
      break;
    default:
      compareSel = @selector(compareAccordingToName:);
      break;
  }

  return compareSel;
}

- (void)setHideSysFiles:(BOOL)value
{
  hideSysFiles = value;
}

- (BOOL)hideSysFiles
{
  return hideSysFiles;
}

- (void)setHiddenPaths:(NSArray *)paths
{
  ASSIGN (hiddenPaths, paths);
}

- (NSArray *)hiddenPaths
{
  return hiddenPaths;
}

- (void)lockNode:(FSNode *)node
{
  NSString *path = [node path];
    
  if ([lockedPaths containsObject: path] == NO)
    {
      [lockedPaths addObject: path];
    }
}

- (void)lockPath:(NSString *)path
{
  if ([lockedPaths containsObject: path] == NO)
    {
      [lockedPaths addObject: path];
    }
}

- (void)lockNodes:(NSArray *)nodes
{
  NSUInteger i;
	  
  for (i = 0; i < [nodes count]; i++)
    {
      NSString *path = [[nodes objectAtIndex: i] path];
    
      if ([lockedPaths containsObject: path] == NO)
	{
	  [lockedPaths addObject: path];
	}
    }
}

- (void)lockPaths:(NSArray *)paths
{
  NSUInteger i;
	  
  for (i = 0; i < [paths count]; i++)
    {
      NSString *path = [paths objectAtIndex: i];
    
      if ([lockedPaths containsObject: path] == NO)
	{
	  [lockedPaths addObject: path];
	}
    }
}

- (void)unlockNode:(FSNode *)node
{
  NSString *path = [node path];

  if ([lockedPaths containsObject: path])
    {
      [lockedPaths removeObject: path];
    }
}

- (void)unlockPath:(NSString *)path
{
  if ([lockedPaths containsObject: path])
    {
      [lockedPaths removeObject: path];
    }
}

- (void)unlockNodes:(NSArray *)nodes
{
  NSUInteger i;
	  
  for (i = 0; i < [nodes count]; i++)
    {
      NSString *path = [[nodes objectAtIndex: i] path];
	
      if ([lockedPaths containsObject: path])
	{
	  [lockedPaths removeObject: path];
	}
    }
}

- (void)unlockPaths:(NSArray *)paths
{
  NSUInteger i;
	  
  for (i = 0; i < [paths count]; i++)
    {
      NSString *path = [paths objectAtIndex: i];
      
      if ([lockedPaths containsObject: path])
        {
          [lockedPaths removeObject: path];
        } 
    }
}

- (BOOL)isNodeLocked:(FSNode *)node
{
  NSString *path = [node path];
  NSUInteger i;  
  
  if ([lockedPaths containsObject: path])
    return YES;
	
  for (i = 0; i < [lockedPaths count]; i++)
    {
      NSString *lpath = [lockedPaths objectAtIndex: i];
      
      if (isSubpathOfPath(lpath, path)) {
        return YES;
      }
    }
  
  return NO;
}

- (BOOL)isPathLocked:(NSString *)path
{
  NSUInteger i;  
  
  if ([lockedPaths containsObject: path])
    return YES;
  
  for (i = 0; i < [lockedPaths count]; i++)
    {
      NSString *lpath = [lockedPaths objectAtIndex: i];
      
      if (isSubpathOfPath(lpath, path))
        return YES;
    }
  
  return NO;
}

- (void)setVolumes:(NSArray *)vls
{
  [volumes removeAllObjects];
  [volumes addObjectsFromArray: vls];
}

- (void)addVolumeAt:(NSString *)path
{
  [volumes addObject: path];
}

- (void)addVolumeAt:(NSString *)path isDiskImage:(BOOL)isDiskImage
{
  [volumes addObject: path];
  if (isDiskImage) {
    [diskImageVolumes addObject: path];
  }
}

- (void)removeVolumeAt:(NSString *)path
{
  [volumes removeObject: path];
  [diskImageVolumes removeObject: path];
}

- (BOOL)isDiskImageVolume:(NSString *)path
{
  if ([diskImageVolumes containsObject: path]) {
    return YES;
  }

  /* Be robust about path representation: compare resolved and standardized forms */
  NSString *resolved = [path stringByResolvingSymlinksInPath];
  if (resolved && [diskImageVolumes containsObject: resolved]) {
    return YES;
  }

  NSString *standard = [path stringByStandardizingPath];
  if (standard && [diskImageVolumes containsObject: standard]) {
    return YES;
  }

  for (NSString *dv in diskImageVolumes) {
    if ([[dv stringByResolvingSymlinksInPath] isEqualToString: resolved]
        || [[dv stringByStandardizingPath] isEqualToString: standard]) {
      return YES;
    }
  }

  /* Check if this is an optical media filesystem (CD/DVD/Blu-ray)
   * These should use the CD icon even if not mounted through VolumeManager */
  NSWorkspace *ws = [NSWorkspace sharedWorkspace];
  BOOL isRemovable = NO, isWritable = NO, isUnmountable = NO;
  NSString *description = nil;
  NSString *fsType = nil;
  
  if ([ws getFileSystemInfoForPath: path
                       isRemovable: &isRemovable
                        isWritable: &isWritable
                     isUnmountable: &isUnmountable
                       description: &description
                              type: &fsType]) {
    /* Optical media and disk image filesystem types that should show CD icon */
    if ([fsType isEqualToString: @"ISO9660"] ||
        [fsType isEqualToString: @"UDF"] ||
        [fsType isEqualToString: @"CD9660"] ||
        [fsType isEqualToString: @"ISOFS"] ||
        [fsType isEqualToString: @"squashfs"] ||
        [fsType isEqualToString: @"fuse.squashfuse"]) {
      return YES;
    }
  }

  /* Check if the path is under /Volumes — these are always disk image
   * or removable media mounts and should use the CD icon.
   * Exception: network filesystem mounts (fuse.sshfs, fuse.*) which
   * are also placed under /Volumes but are not disk images. */
  if ([path hasPrefix: @"/Volumes/"]) {
    NSString *procMounts = @"/proc/mounts";
    NSString *mountsContent;
    mountsContent = [NSString stringWithContentsOfFile: procMounts
                                             encoding: NSUTF8StringEncoding
                                                error: NULL];
    if (mountsContent) {
      BOOL isNetworkMount = NO;
      NSArray *lines = [mountsContent componentsSeparatedByString: @"\n"];
      for (NSString *line in lines) {
        if ([line length] == 0) continue;
        NSArray *parts = [line componentsSeparatedByString: @" "];
        if ([parts count] < 3) continue;
        NSString *target = [parts objectAtIndex: 1];
        if ([target isEqualToString: path]) {
          NSString *fstype = [parts objectAtIndex: 2];
          if ([fstype hasPrefix: @"fuse."]) {
            isNetworkMount = YES;
            break;
          }
        }
      }
      if (!isNetworkMount) {
        return YES;
      }
    } else {
      return YES;
    }
  }

  return NO;
}

- (NSSet *)volumes
{
  return volumes;
}

- (void)setReservedNames:(NSArray *)names
{
  [reservedNames removeAllObjects];
  [reservedNames addObjectsFromArray: names];
}

- (NSSet *)reservedNames
{
  return reservedNames;
}

- (BOOL)isReservedName:(NSString *)name
{
  return [reservedNames containsObject: name];
}


- (void)setUseThumbnails:(BOOL)value
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];  
    
  usesThumbnails = value;
  
  if (usesThumbnails) {
    [self prepareThumbnailsCache];
  }
  
  [defaults setBool: usesThumbnails forKey: @"use_thumbnails"];
}

- (BOOL)usesThumbnails
{
  return usesThumbnails;
}

- (void)thumbnailsDidChange:(NSDictionary *)info
{
  NSMutableArray *paths = [NSMutableArray array];
  NSUInteger i;

  [paths addObjectsFromArray: [info objectForKey: @"deleted"]];
  [paths addObjectsFromArray: [info objectForKey: @"created"]];
  /* Thumbnails are read from the store again on their next draw, and so
   * are icons kept there (AppImages, applications, custom icons). */
  for (i = 0; i < [paths count]; i++)
    {
      [tumbsCache removeObjectForKey: [paths objectAtIndex: i]];
      [iconsCache removeObjectForKey: [paths objectAtIndex: i]];
    }
}

- (NSString *)validExtendedInfoName:(id)name
{
  if (name && [[self availableExtendedInfoNames] containsObject: name])
    {
      return name;
    }

  return nil;
}

- (void)loadInfoType:(FSNInfoType *)type
    extendedInfoType:(NSString **)extType
        fromDefaults:(NSUserDefaults *)defaults
{
  id entry = [defaults objectForKey: FSNInfoTypeDefaultsKey];

  *type = entry ? [entry intValue] : FSNInfoNameType;
  *extType = nil;

  if (*type == FSNInfoExtendedType)
    {
      *extType = [self validExtendedInfoName:
                         [defaults objectForKey: FSNExtendedInfoTypeDefaultsKey]];

      if (*extType == nil)
        {
          *type = FSNInfoNameType;
        }
    }
}

- (NSArray *)availableExtendedInfoNames
{
  NSMutableArray *names = [NSMutableArray array];
  NSUInteger i;
  
  for (i = 0; i < [extInfoModules count]; i++)
    {
      id module = [extInfoModules objectAtIndex: i];
      [names addObject: [module menuName]];
    }
  
  return names;
}

- (NSDictionary *)extendedInfoOfType:(NSString *)type
                             forNode:(FSNode *)anode
{
  NSUInteger i;

  for (i = 0; i < [extInfoModules count]; i++)
    {
      id module = [extInfoModules objectAtIndex: i];
      NSString *mname = [module menuName];
      
      if ([mname isEqual: type])
        {
          return [module extendedInfoForNode: anode];
        }
    }
  
  return nil;
}

- (BOOL)isFileInvisibleFromMetadataAtPath:(NSString *)filePath
{
  return [_metadataProvider isInvisibleAtPath: filePath];
}

- (void)setMetadataProvider:(id)provider
{
  _metadataProvider = provider;   /* not retained: the app owns its lifetime */
}

- (id)metadataProvider
{
  return _metadataProvider;
}

- (BOOL)isExtensionHiddenForPath:(NSString *)path
{
  if ([_metadataProvider respondsToSelector: @selector(isExtensionHiddenForPath:)] == NO)
    {
      return NO;
    }
  return [(id <FSNMetadataProvider>)_metadataProvider isExtensionHiddenForPath: path];
}

- (BOOL)isNameLockedForPath:(NSString *)path
{
  if ([_metadataProvider respondsToSelector: @selector(isNameLockedForPath:)] == NO)
    {
      return NO;
    }
  return [(id <FSNMetadataProvider>)_metadataProvider isNameLockedForPath: path];
}

- (void)setIconPositionStore:(id)store
{
  _iconPositionStore = store;   /* not retained: the app owns its lifetime */
}

- (id)iconPositionStore
{
  return _iconPositionStore;
}

- (void)setDecorationDelegate:(id<FSNodeRepDecorationDelegate>)delegate
{
  _decorationDelegate = delegate;   /* not retained: the app owns its lifetime */
}

- (id<FSNodeRepDecorationDelegate>)decorationDelegate
{
  return _decorationDelegate;
}

- (void)setVolumeNaming:(id<FSNVolumeNaming>)naming
{
  _volumeNaming = naming; /* not retained: the app owns its lifetime */
}

- (NSString *)nameOfVolumeAtPath:(NSString *)path
{
  return [_volumeNaming nameOfVolumeAtPath:path];
}

@end

