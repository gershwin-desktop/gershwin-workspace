/* FSNodeRepIcons.m
 *  
 * Copyright (C) 2005-2018 Free Software Foundation, Inc.
 *
 * Author: Enrico Sersale <enrico@imago.ro>
 *         Riccardo Mottola
 * Date: March 2005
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

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <fcntl.h>
#import <unistd.h>
#import <sys/stat.h>
#import "FSNodeRep.h"
#import "FSNIconRepForSide.h"
#import "GWThumbnailStore.h"
#import "GWThumbnailImage.h"
#import "GWThumbnailPNG.h"
#import "FSNFunctions.h"
#import "FSNMetadataProvider.h"
#import "GSIconFamily.h"
#import "FSNAliasFile.h"
#import "FSNAliasIcon.h"

/*
 *****************************************************************************
 * lighter icons lookup table
 *****************************************************************************
  
  to regenerate it, define the gamma (HLGH) and put this somewere:
  
  {
    #define HLGH 1.5
    unsigned i, line = 1;

    printf("static unsigned char lighterLUT[256] = { \n");
     
    for (i = 1; i <= 256; i++) {
      printf("%d", (unsigned)floor(255 * pow(((float)i / 256.0f), 1 / HLGH)));
      if (i < 256) printf(", ");
      if (!(line % 16)) printf("\n  ");
      line++;
    }
    
    printf("};\n");
    fflush(stdout);       
  }  
*/

/* GNUstep's -fileSystemRepresentation returns UTF-16 on Windows, but the C
   library calls here take narrow strings, so use the UTF-8 form there. On
   the other platforms this is the plain -fileSystemRepresentation call. */
#ifdef _WIN32
#define GW_FSREP(path) [(path) UTF8String]
#else
#define GW_FSREP(path) [(path) fileSystemRepresentation]
#endif

static unsigned char lighterLUT[256] = { 
  6, 10, 13, 15, 18, 20, 23, 25, 27, 29, 31, 33, 34, 36, 38, 40, 
  41, 43, 45, 46, 48, 49, 51, 52, 54, 55, 56, 58, 59, 61, 62, 63, 
  65, 66, 67, 68, 70, 71, 72, 73, 75, 76, 77, 78, 80, 81, 82, 83, 
  84, 85, 86, 88, 89, 90, 91, 92, 93, 94, 95, 96, 98, 99, 100, 101, 
  102, 103, 104, 105, 106, 107, 108, 109, 110, 111, 112, 113, 114, 115, 116, 117, 
  118, 119, 120, 121, 122, 123, 124, 125, 126, 127, 127, 128, 129, 130, 131, 132, 
  133, 134, 135, 136, 137, 138, 138, 139, 140, 141, 142, 143, 144, 145, 146, 146, 
  147, 148, 149, 150, 151, 152, 153, 153, 154, 155, 156, 157, 158, 158, 159, 160, 
  161, 162, 163, 163, 164, 165, 166, 167, 168, 168, 169, 170, 171, 172, 172, 173, 
  174, 175, 176, 176, 177, 178, 179, 180, 180, 181, 182, 183, 184, 184, 185, 186, 
  187, 187, 188, 189, 190, 191, 191, 192, 193, 194, 194, 195, 196, 197, 197, 198, 
  199, 200, 200, 201, 202, 203, 203, 204, 205, 206, 206, 207, 208, 209, 209, 210, 
  211, 211, 212, 213, 214, 214, 215, 216, 217, 217, 218, 219, 219, 220, 221, 222, 
  222, 223, 224, 224, 225, 226, 226, 227, 228, 229, 229, 230, 231, 231, 232, 233, 
  233, 234, 235, 236, 236, 237, 238, 238, 239, 240, 240, 241, 242, 242, 243, 244, 
  244, 245, 246, 246, 247, 248, 248, 249, 250, 250, 251, 252, 253, 253, 254, 255
  };

/*
 *****************************************************************************
 * darker icons lookup table
 *****************************************************************************
  
  to regenerate it, define the gamma (DARK) and put this somewere:
  
  {
    #define DARK 0.5
    unsigned i, line = 1;

    printf("static unsigned char darkerLUT[256] = { \n");

    for (i = 1; i <= 256; i++) {
      printf("%d", (unsigned)floor(255 * pow(((float)i / 256.0f), 1 / DARK)));
      if (i < 256) printf(", ");
      if (!(line % 16)) printf("\n  ");
      line++;
    }
    
    printf("};\n");
    fflush(stdout);       
  }  
*/

static unsigned char darkerLUT[256] = { 
  0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 
  1, 1, 1, 1, 1, 1, 2, 2, 2, 2, 2, 3, 3, 3, 3, 3, 
  4, 4, 4, 5, 5, 5, 5, 6, 6, 6, 7, 7, 7, 8, 8, 8, 
  9, 9, 10, 10, 10, 11, 11, 12, 12, 13, 13, 14, 14, 14, 15, 15, 
  16, 16, 17, 17, 18, 19, 19, 20, 20, 21, 21, 22, 23, 23, 24, 24, 
  25, 26, 26, 27, 28, 28, 29, 30, 30, 31, 32, 32, 33, 34, 35, 35, 
  36, 37, 38, 38, 39, 40, 41, 42, 42, 43, 44, 45, 46, 47, 47, 48, 
  49, 50, 51, 52, 53, 54, 55, 56, 56, 57, 58, 59, 60, 61, 62, 63, 
  64, 65, 66, 67, 68, 69, 70, 71, 73, 74, 75, 76, 77, 78, 79, 80, 
  81, 82, 84, 85, 86, 87, 88, 89, 91, 92, 93, 94, 95, 97, 98, 99, 
  100, 102, 103, 104, 105, 107, 108, 109, 111, 112, 113, 115, 116, 117, 119, 120, 
  121, 123, 124, 126, 127, 128, 130, 131, 133, 134, 136, 137, 138, 140, 141, 143, 
  144, 146, 147, 149, 151, 152, 154, 155, 157, 158, 160, 161, 163, 165, 166, 168, 
  169, 171, 173, 174, 176, 178, 179, 181, 183, 184, 186, 188, 190, 191, 193, 195, 
  196, 198, 200, 202, 204, 205, 207, 209, 211, 213, 214, 216, 218, 220, 222, 224, 
  225, 227, 229, 231, 233, 235, 237, 239, 241, 243, 245, 247, 249, 251, 253, 255
  };


@implementation FSNodeRep (Icons)

static BOOL FSNodeRepHasAppImageMagic(NSString *path)
{
  unsigned char ident[16];
  int fd;
  ssize_t rd;
  struct stat st;

  /* Only regular files can be AppImages.  Opening a device node or FIFO can
   * block indefinitely (e.g. /dev/ptmx, a pipe with no writer), which would
   * hang the Workspace when a directory such as /dev is displayed. */
  if (stat(GW_FSREP(path), &st) != 0)
    return NO;
  if (!S_ISREG(st.st_mode))
    return NO;

  /* O_NONBLOCK so a slow file cannot stall the caller either. */
#ifdef O_NONBLOCK
  fd = open(GW_FSREP(path), O_RDONLY | O_NONBLOCK);
#else
  fd = open(GW_FSREP(path), O_RDONLY);
#endif
  if (fd < 0)
    {
      return NO;
    }

  rd = read(fd, ident, sizeof(ident));
  close(fd);

  if (rd < (ssize_t)sizeof(ident))
    {
      return NO;
    }

  if (ident[0] != 0x7f || ident[1] != 'E' || ident[2] != 'L' || ident[3] != 'F')
    {
      return NO;
    }

  if (ident[8] == 'A' && ident[9] == 'I' && ident[10] == 0x02)
    {
      return YES;
    }

  return NO;
}

/* The file NSWorkspace -iconForFile: takes an application's icon from,
 * found the same way libs-gui does (NSIcon, then CFBundleIconFile, in the
 * resources or the wrapper, then <name>.png and the extensions it tries
 * after that, and a .dir.png or .dir.tiff in the wrapper above all of
 * them), so the stored icon is validated against the file it was made
 * from. nil when the application has no icon file of its own. */
static NSString *
FSNodeRepApplicationIconSource(NSString *appPath)
{
  NSFileManager *mgr = [NSFileManager defaultManager];
  NSBundle *bundle = [NSBundle bundleWithPath: appPath];
  NSString *iconPath = [[bundle infoDictionary] objectForKey: @"NSIcon"];
  NSString *dirIcon;

  if (iconPath == nil)
    {
      iconPath = [[bundle infoDictionary] objectForKey: @"CFBundleIconFile"];
    }
  if (iconPath != nil && [iconPath isAbsolutePath] == NO)
    {
      NSString *file = iconPath;

      iconPath = [bundle pathForImageResource: file];
      if (iconPath == nil)
        {
          iconPath = [appPath stringByAppendingPathComponent: file];
          if ([mgr isReadableFileAtPath: iconPath] == NO)
            {
              iconPath = nil;
            }
        }
    }
  if (iconPath == nil)
    {
      NSString *name = [[appPath lastPathComponent] stringByDeletingPathExtension];

      /* libs-gui appends each extension to the previous candidate. */
      iconPath = [[appPath stringByAppendingPathComponent: name]
                   stringByAppendingPathExtension: @"png"];
      if ([mgr isReadableFileAtPath: iconPath] == NO)
        {
          iconPath = [iconPath stringByAppendingPathExtension: @"tiff"];
          if ([mgr isReadableFileAtPath: iconPath] == NO)
            {
              iconPath = [iconPath stringByAppendingPathExtension: @"icns"];
              if ([mgr isReadableFileAtPath: iconPath] == NO)
                {
                  return nil;
                }
            }
        }
    }

  dirIcon = [appPath stringByAppendingPathComponent: @".dir.png"];
  if ([mgr isReadableFileAtPath: dirIcon])
    {
      return dirIcon;
    }
  dirIcon = [appPath stringByAppendingPathComponent: @".dir.tiff"];
  if ([mgr isReadableFileAtPath: dirIcon])
    {
      return dirIcon;
    }
  return iconPath;
}

/* A custom icon from file metadata. When the provider says which file the
 * icon is read from, the decoded icon is kept in the thumbnail store and
 * a path without a custom icon is answered without decoding anything. */
- (NSImage *)customIconOfSize:(int)size forPath:(NSString *)path
{
  id provider = [self metadataProvider];
  NSString *key = [path stringByAppendingString: @".customicon"];
  NSString *source;
  NSImage *icon;
  BOOL watchCTime = NO;

  if ([provider respondsToSelector: @selector(customIconSourceForPath:watchCTime:)] == NO)
    {
      icon = [provider customIconForPath: path];
      return icon ? [self cachedIconOfSize: size forKey: key addBaseIcon: icon] : nil;
    }
  source = [provider customIconSourceForPath: path watchCTime: &watchCTime];
  if (source == nil)
    {
      return nil;
    }
  icon = [self storedIconOfSize: size forKey: key path: path source: source];
  if (icon != nil)
    {
      return icon;
    }
  icon = [provider customIconForPath: path];
  return icon ? [self storeIcon: icon ofSize: size forKey: key path: path
                         source: source watchCTime: watchCTime] : nil;
}

/* An alias file shows the icon of its original, with the alias arrow; one
 * whose original is gone keeps the arrow on the icon its name gives it. */
- (NSImage *)aliasIconOfSize:(int)size forPath:(NSString *)path
{
  NSString *original = [FSNAlias originalOfItemAtPath:path];
  NSImage *base;

  if (original != nil) {
    base = [self iconOfSize:size forNode:[FSNode nodeWithPath:original]];
  }
  else {
    base = [self resizedIcon:[[NSWorkspace sharedWorkspace] iconForFile:path] ofSize:size];
  }
  return [FSNAliasIcon badgedImage:base];
}

- (NSImage *)iconOfSize:(int)size 
                forNode:(FSNode *)node
{
  NSString *nodepath = [node path];
  NSImage *icon = nil;
  NSImage *baseIcon = nil;
  NSString *key = nil;

  /* Check if this is a NetworkFSNode and handle it specially */
  if ([node respondsToSelector:@selector(iconName)]) {
    NSString *iconName = [node performSelector:@selector(iconName)];
    if (iconName != nil) {
      /* Try to load the icon from the bundle */
      icon = [NSImage imageNamed:iconName];
      if (icon != nil) {
        /* Resize the icon to the requested size if needed */
        NSSize icnsize = [icon size];
        if ((icnsize.width > size) || (icnsize.height > size)) {
          return [self resizedIcon: icon ofSize: size];
        }
        return icon;
      }
    }
  }

  if ([self isTrashPath: nodepath])
    {
      return ([[self directoryContentsAtPath: nodepath] count] == 0)
               ? [self trashIconOfSize: size] : [self trashFullIconOfSize: size];
    }

  if ([node isDirectory])
    {  
      if ([node isApplication])
	{
	  key = nodepath;
	}
      else if ([node isMountPoint] || [volumes containsObject: nodepath])
	{
	  /* Check if the mounted volume has a custom .VolumeIcon.icns */
	  NSString *volumeIconPath = [nodepath stringByAppendingPathComponent: @".VolumeIcon.icns"];
	  if ([fm isReadableFileAtPath: volumeIconPath])
	    {
	      /* Use the custom volume icon from the mounted image */
	      key = volumeIconPath;
	      /* Load the custom volume icon */
	      icon = [GSIconFamily imageWithICNSData:
		[NSData dataWithContentsOfFile: volumeIconPath]];
	      if (icon == nil)
		{
		  /* Fallback to disk image check */
		  key = nil;
		}
	      else
		{
		  /* Cache the custom volume icon so cached lookups return it and we use it as base */
		  NSMutableDictionary *dict = [NSMutableDictionary dictionary];
		  [dict setObject: icon forKey: [NSNumber numberWithInt: 48]];
		  [iconsCache setObject: dict forKey: key];
		  /* Use cached/resized icon with proper sizing for the requested size */
		  baseIcon = icon;
		  icon = [self cachedIconOfSize: size forKey: key addBaseIcon: baseIcon];
		}
	    }
	  
	  if (icon == nil && key == nil)
	    {
	      /* .VolumeIcon.icns not found or failed to load, check for disk image */
	      if ([[FSNodeRep sharedInstance] isDiskImageVolume: nodepath])
		{
		  /* Use CD icon for disk image mounts (DMG, ISO, etc.) */
		  NSString *cdIconPath = [[NSBundle mainBundle] pathForImageResource: @"CD"];
		  if (cdIconPath != nil)
		    {
		      key = cdIconPath;
		      /* Load the CD icon */
		      icon = [[[NSImage alloc] initWithContentsOfFile: cdIconPath] autorelease];
		      if (icon == nil)
			{
			  /* Fallback to generic disk icon */
			  key = @"disk";
			  baseIcon = hardDiskIcon;
			  icon = nil;  /* Reset icon so cache lookup happens below */
			}
		      else
			{
			  /* Cache the base CD icon so cached lookups return it and we use it as base */
			  NSMutableDictionary *dict = [NSMutableDictionary dictionary];
			  [dict setObject: icon forKey: [NSNumber numberWithInt: 48]];
			  [iconsCache setObject: dict forKey: key];
			  /* Use cached/resized icon immediately for the requested size */
			  icon = [self cachedIconOfSize: size forKey: key];
			}
		    }
		  else
		    {
		      /* No CD.icns found, use generic disk icon */
		      key = @"disk";
		      baseIcon = hardDiskIcon;
		    }
		}
	      else
		{
		  /* Regular disk mount (physical disk, SSHFS, etc.) - use disk icon */

		  /* Check if this is a network (FUSE) filesystem mount; use Network icon */
		  NSImage *netIcon = [self networkIconForPath: nodepath];
		  if (netIcon) {
		    baseIcon = netIcon;
		    key = nil;  /* Use per-path caching via the path itself */
		    icon = [self cachedIconOfSize: size forKey: nodepath addBaseIcon: baseIcon];
		  } else {
		    key = @"disk";
		    baseIcon = hardDiskIcon;
		  }
		}
	    }
	}
      else if ([node isPackage] == NO)
	{
	  NSString *iconPath = [nodepath stringByAppendingPathComponent: @".dir.tiff"];

	  if ([fm isReadableFileAtPath: iconPath])
	    {
	      key = iconPath;
	    }
	  else
	    {
	      /* we may have more than one folder icon */
	      key = nodepath;
	    }
	}
      else
        {
          /* a bundle */
          key = nodepath;
        }

      // Check for a custom icon from Finder metadata (directories/packages/bundles)
      {
        NSString *realDirPath = ([node isLink]
                                   ? [nodepath stringByResolvingSymlinksInPath]
                                   : nodepath);
        NSImage *customIcon = [self customIconOfSize: size forPath: realDirPath];
        if (customIcon)
          {
            icon = customIcon;
            key = nil;  // prevent overwriting with default icon below
          }
      }

      if (key != nil)
	{
          /* An application's icon comes from the store while its icon
           * file is unchanged, without decoding that file again. */
          NSString *appIconSource = nil;

          if ([node isApplication] && [node isLink] == NO)
            {
              appIconSource = FSNodeRepApplicationIconSource(nodepath);
            }
          if (appIconSource != nil)
            {
              icon = [self storedIconOfSize: size forKey: key path: nodepath
                                     source: appIconSource];
            }
          if (icon == nil)
            {
	      icon = [self cachedIconOfSize: size forKey: key];
            }
    
	  if (icon == nil)
	    {
              if (baseIcon == nil)
                {
                  /* For .app directories that aren't valid applications
                   * (missing Resources/Info.plist or
                   * Resources/Info-gnustep.plist, or containing a
                   * GNUmakefile), use a folder icon instead of the
                   * application icon that NSWorkspace would return. */
                  if ([[nodepath pathExtension] isEqualToString: @"app"] && ![node isApplication])
                    {
                      NSString *parentPath = [nodepath stringByDeletingLastPathComponent];
                      baseIcon = [[NSWorkspace sharedWorkspace] iconForFile: parentPath];
                    }
                  else
                    {
                      baseIcon = [[NSWorkspace sharedWorkspace] iconForFile: nodepath];
                    }
                }

              if (baseIcon == nil)
                {
                }

              if (baseIcon != nil)
                {
                  if ([node isLink])
                    {
                      NSImage *linkIcon;

                      linkIcon = [NSImage imageNamed:@"common_linkCursor"];
                      baseIcon = [baseIcon copy];
                      [baseIcon lockFocus];
                      [linkIcon compositeToPoint:NSMakePoint(0,0) operation:NSCompositeSourceOver];
                      [baseIcon unlockFocus];
                      [baseIcon autorelease];
                    }

                  if (appIconSource != nil)
                    {
                      icon = [self storeIcon: baseIcon ofSize: size forKey: key
                                        path: nodepath source: appIconSource
                                  watchCTime: NO];
                    }
                  else
                    {
                      icon = [self cachedIconOfSize: size forKey: key addBaseIcon: baseIcon];
                    }
                }
	    }
	}
    }  
  else
    { // NOT DIRECTORY
    /* Only an empty file can be an alias file (see -[FSNode
     * typeDescription]), so other files never have their metadata read
     * here. */
    if ([node isLink] == NO && [node fileSize] == 0 && [FSNAlias isAliasFileAtPath:nodepath]) {
      return [self aliasIconOfSize:size forPath:nodepath];
    }

      /* Resolving symlinks costs a realpath() syscall per file; only pay
       * it for links, where the target path is what thumbnails and custom
       * icons are keyed by. */
      NSString *realPath = ([node isLink]
                              ? [nodepath stringByResolvingSymlinksInPath]
                              : nodepath);

      if (usesThumbnails)
	{
	  icon = [self thumbnailForPath: realPath];

	  if (icon) {
	    NSSize icnsize = [icon size];

	    if ([node isLink])
	      {
		NSImage *linkIcon;

		linkIcon = [NSImage imageNamed:@"common_linkCursor"];
		icon = [icon copy];
		[icon lockFocus];
		[linkIcon compositeToPoint:NSMakePoint(0,0) operation:NSCompositeSourceOver];
		[icon unlockFocus];
		[icon autorelease];
	      }

	    if ((icnsize.width > size) || (icnsize.height > size))
	      {
		return [self resizedIcon: icon ofSize: size];
	      }
	  }
	}
      // no thumbnail found

      // Check for a custom icon from Finder metadata (non-directory files)
      if (icon == nil)
        {
          icon = [self customIconOfSize: size forPath: realPath];
        }

      if (icon == nil)
	{
          NSString *linkKey;
          NSString *ext = [[realPath pathExtension] lowercaseString];

	  /* The AppImage magic probe opens and reads the file; restrict it
	   * to extension-less files and .appimage names so ordinary files
	   * are keyed by extension without a per-file open(). */
	  if (ext && [ext length])
	    {
	      if ([ext isEqualToString: @"appimage"])
	        {
	          key = realPath;
	        }
	      else
	        {
	          key = ext;
	        }
	    }
	  else
	    {
	      if (FSNodeRepHasAppImageMagic(realPath))
	        {
	          key = realPath;
	        }
	      else
	        {
	          key = @"unknown";
	        }
	    }
          linkKey = nil;
          if ([node isLink])
            {
              linkKey = [key stringByAppendingString:@"_linked"];
              icon = [self cachedIconOfSize: size forKey: linkKey];
            }
          else
            {
              icon = [self cachedIconOfSize: size forKey: key];
            }
          
	  if (icon == nil)
	    {
              // we look up the cache, but only in the full size to composite later
              baseIcon = [self cachedIconOfSize: 48 forKey: key];
              if (baseIcon == nil)
                baseIcon = [[NSWorkspace sharedWorkspace] iconForFile: nodepath];

	      if (baseIcon != nil)
		{
		  if ([node isLink])
		    {
		      NSImage *linkIcon;

		      linkIcon = [NSImage imageNamed:@"common_linkCursor"];
		      baseIcon = [baseIcon copy];
		      [baseIcon lockFocus];
		      [linkIcon compositeToPoint:NSMakePoint(0,0) operation:NSCompositeSourceOver];
		      [baseIcon unlockFocus];
		      [baseIcon autorelease];
		      icon = [self cachedIconOfSize: size forKey: linkKey addBaseIcon: baseIcon];
		    }
		  else
		    {
		      icon = [self cachedIconOfSize: size forKey: key addBaseIcon: baseIcon];
		    }
		}
	    }
	}      
    }      

  if (icon == nil)
    {
    }

  /* Overlay a git-repository badge (the git logo) when the decoration
   * delegate supplies one.  This covers every icon size and every view
   * (icon, list, browser, desktop) because they all obtain their icons
   * through this cache-backed method, and the logo image itself is cached by
   * the extension.  Only directories can be git repositories, so the delegate
   * lookup (a disk stat for .git) is skipped for plain files. */
  if (icon != nil && [node isDirectory])
    {
      id dd = [[FSNodeRep sharedInstance] decorationDelegate];
      if (dd != nil && [dd respondsToSelector: @selector (badgeImageForNode:)])
        {
          NSImage *logo = [dd badgeImageForNode: node];
          if (logo != nil)
            {
              icon = FSNGitBadgedImage (icon, logo);
            }
        }
    }

  return icon;
}

- (NSImage *)selectedIconOfSize:(int)size 
                        forNode:(FSNode *)node
{
  return [self darkerIcon: [self iconOfSize: size forNode: node]];
}

- (NSImage *)cachedIconOfSize:(int)size 
                       forKey:(NSString *)key
{
  NSMutableDictionary *dict = [iconsCache objectForKey: key];
  
  if (dict != nil) {
    NSNumber *num = [NSNumber numberWithInt: size];
    NSImage *icon = [dict objectForKey: num];
  
    if (icon == nil) {
      NSImage *baseIcon = [dict objectForKey: [NSNumber numberWithInt: 48]];
    
      icon = [self resizedIcon: baseIcon ofSize: size];
      [dict setObject: icon forKey: num];
    }

    return icon;
  }

  return nil;
}

- (NSImage *)cachedIconOfSize:(int)size
                       forKey:(NSString *)key
                  addBaseIcon:(NSImage *)baseIcon
                    
{
  NSMutableDictionary *dict = [NSMutableDictionary dictionary];
  if (baseIcon == nil) return nil;
  NSSize icnsize = [baseIcon size];
  int basesize = 48;
  
  if ((icnsize.width > basesize) || (icnsize.height > basesize)) {
    baseIcon = [self resizedIcon: baseIcon ofSize: basesize];
  }  

  [dict setObject: baseIcon forKey: [NSNumber numberWithInt: basesize]];
  [iconsCache setObject: dict forKey: key];
  
  return [self cachedIconOfSize: size forKey: key];
}

- (void)removeCachedIconsForKey:(NSString *)key
{
  [iconsCache removeObjectForKey: key];
}

- (NSImage *)multipleSelectionIconOfSize:(int)size
{
  NSSize icnsize = [multipleSelIcon size];

  if ((icnsize.width > size) || (icnsize.height > size)) {
    return [self resizedIcon: multipleSelIcon ofSize: size];
  }  
  
  return multipleSelIcon;
}

- (NSImage *)openFolderIconOfSize:(int)size 
                          forNode:(FSNode *)node
{
  NSString *ipath = [[node path] stringByAppendingPathComponent: @".opendir.tiff"];
  NSImage *icon = nil;

  if ([fm isReadableFileAtPath: ipath]) {
    NSImage *img = [[NSImage alloc] initWithContentsOfFile: ipath];

    if (img) {
      icon = AUTORELEASE (img);
    } else {
      icon = [self darkerIcon: [self iconOfSize: size forNode: node]];
    }      
  } else {
    if ([node isMountPoint] || [volumes containsObject: [node path]]) {
      icon = [self darkerIcon: hardDiskIcon];
    } else {
      icon = [self darkerIcon: [self iconOfSize: size forNode: node]];
    }
  }

  if (icon) {
    NSSize icnsize = [icon size];

    if ((icnsize.width > size) || (icnsize.height > size)) {
      return [self resizedIcon: icon ofSize: size];
    }  
  }
  
  return icon;
}


- (NSImage *)trashIconOfSize:(int)size
{
  NSSize icnsize = [trashIcon size];
  if (icnsize.width == 0 || icnsize.height == 0) return trashIcon;
  if ((icnsize.width != size) || (icnsize.height != size)) {
    return [self resizedIcon: trashIcon ofSize: size];
  }
  return trashIcon;
}

- (NSImage *)trashFullIconOfSize:(int)size
{
  NSSize icnsize = [trashFullIcon size];
  if (icnsize.width == 0 || icnsize.height == 0) return trashFullIcon;
  if ((icnsize.width != size) || (icnsize.height != size)) {
    return [self resizedIcon: trashFullIcon ofSize: size];
  }
  return trashFullIcon;
}

- (NSBezierPath *)highlightPathOfSize:(NSSize)size
{
  NSSize intsize = NSMakeSize(ceil(size.width), ceil(size.height));
  NSBezierPath *bpath = [NSBezierPath bezierPath];
  float clenght = intsize.height / 4;
  NSPoint p, cp1, cp2;
  
  p = NSMakePoint(clenght, 0);
  [bpath moveToPoint: p];

  p = NSMakePoint(0, clenght);
  cp1 = NSMakePoint(0, 0);
  cp2 = NSMakePoint(0, 0);
  [bpath curveToPoint: p controlPoint1: cp1 controlPoint2: cp2];

  p = NSMakePoint(0, intsize.height - clenght);
  [bpath lineToPoint: p];

  p = NSMakePoint(clenght, intsize.height);
  cp1 = NSMakePoint(0, intsize.height);
  cp2 = NSMakePoint(0, intsize.height);
  [bpath curveToPoint: p controlPoint1: cp1 controlPoint2: cp2];

  p = NSMakePoint(intsize.width - clenght, intsize.height);
  [bpath lineToPoint: p];

  p = NSMakePoint(intsize.width, intsize.height - clenght);
  cp1 = NSMakePoint(intsize.width, intsize.height);
  cp2 = NSMakePoint(intsize.width, intsize.height);
  [bpath curveToPoint: p controlPoint1: cp1 controlPoint2: cp2];

  p = NSMakePoint(intsize.width, clenght);
  [bpath lineToPoint: p];

  p = NSMakePoint(intsize.width - clenght, 0);
  cp1 = NSMakePoint(intsize.width, 0);
  cp2 = NSMakePoint(intsize.width, 0);
  [bpath curveToPoint: p controlPoint1: cp1 controlPoint2: cp2];

  [bpath closePath];
  
  return bpath;
}

- (float)highlightHeightFactor
{
  return 0.8125;
}

- (NSImage *)resizedIcon:(NSImage *)icon 
                  ofSize:(int)size
{
  CREATE_AUTORELEASE_POOL(arp);
  NSSize icnsize = [icon size];
  float fact = (icnsize.width >= icnsize.height) ? (icnsize.width / size) : (icnsize.height / size);
  NSSize newsize = NSMakeSize(floor(icnsize.width / fact + 0.5), floor(icnsize.height / fact + 0.5));	
  NSRect dstr = NSMakeRect(0, 0, newsize.width, newsize.height);
  NSImage *newIcon = [[NSImage alloc] initWithSize: newsize];
  NSBitmapImageRep *rep = nil;
  
  [newIcon lockFocus];

  [FSNIconRepForSide([icon representations], MAX(newsize.width, newsize.height))
      drawInRect: dstr];

  rep = [[NSBitmapImageRep alloc] initWithFocusedViewRect: dstr];
  [newIcon addRepresentation: rep];
  RELEASE (rep);

  [newIcon unlockFocus];

  RELEASE (arp);

  return AUTORELEASE (newIcon);  
}

/*
// using nearest neighbour algorithm

#define MIX_LIM 16

- (NSImage *)resizedIcon:(NSImage *)icon 
                  ofSize:(int)size
{
  CREATE_AUTORELEASE_POOL(arp);
  NSData *tiffdata = [icon TIFFRepresentation];
  NSBitmapImageRep *rep = [NSBitmapImageRep imageRepWithData: tiffdata];
  int spp = [rep samplesPerPixel];
  int bitsPerPixel = [rep bitsPerPixel];
  int bpp = bitsPerPixel / 8;
  NSImage *newIcon = nil;

	if (((spp == 3) && (bitsPerPixel == 24)) 
        || ((spp == 4) && (bitsPerPixel == 32))
        || ((spp == 1) && (bitsPerPixel == 8))
        || ((spp == 2) && (bitsPerPixel == 16))) {
    NSSize icnsize = [icon size];
    float fact = (icnsize.width >= icnsize.height) ? (icnsize.width / size) : (icnsize.height / size);
    NSSize newsize = NSMakeSize(floor(icnsize.width / fact + 0.5), floor(icnsize.height / fact + 0.5));	
    float xratio = icnsize.width / newsize.width;
    float yratio = icnsize.height / newsize.height;
    BOOL hasAlpha = [rep hasAlpha];
    BOOL isColor = hasAlpha ? (spp > 2) : (spp > 1);
    NSString *colorSpaceName = isColor ? NSCalibratedRGBColorSpace : NSCalibratedWhiteColorSpace;      
    NSBitmapImageRep *newrep;
    unsigned char *srcData;
    unsigned char *dstData;    
    unsigned x, y;

    newIcon = [[NSImage alloc] initWithSize: newsize];

    newrep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                pixelsWide: (int)newsize.width
                                pixelsHigh: (int)newsize.height
                                bitsPerSample: 8
                                samplesPerPixel: (isColor ? 4 : 2)
                                hasAlpha: YES
                                isPlanar: NO
                                colorSpaceName: colorSpaceName
                                bytesPerRow: 0
                                bitsPerPixel: 0];

    [newIcon addRepresentation: newrep];
    RELEASE (newrep); 

    srcData = [rep bitmapData];
    dstData = [newrep bitmapData];

    for (y = 0; y < (int)(newsize.height); y++) {
      int px[2], py[2]; 

      py[0] = floor(y * yratio);
      py[1] = ceil((y + 1) * yratio);
      py[1] = ((py[1] > icnsize.height) ? (int)(icnsize.height) : py[1]);

      for (x = 0; x < (int)(newsize.width); x++) {
        int expos = (int)(bpp * (floor(y * yratio) * icnsize.width + floor(x * xratio)));        
        unsigned expix[4] = { 0, 0, 0, 0 };      
        unsigned pix[4] = { 0, 0, 0, 0 };
        int count = 0;
        unsigned char c;
        int i, j;

        expix[0] = srcData[expos];
        
        if (isColor) {
          expix[1] = srcData[expos + 1];
          expix[2] = srcData[expos + 2];
          expix[3] = (hasAlpha ? srcData[expos + 3] : 255);
        } else {
          expix[1] = (hasAlpha ? srcData[expos + 1] : 255);
        }

        px[0] = floor(x * xratio);
        px[1] = ceil((x + 1) * xratio);
        px[1] = ((px[1] > icnsize.width) ? (int)(icnsize.width) : px[1]);

        for (i = px[0]; i < px[1]; i++) {
          for (j = py[0]; j < py[1]; j++) {
            int pos = (int)(bpp * (j * icnsize.width + i));

            pix[0] += srcData[pos];

            if (isColor) {
              pix[1] += srcData[pos + 1];
              pix[2] += srcData[pos + 2];
              pix[3] += (hasAlpha ? srcData[pos + 3] : 255);
            } else {
              pix[1] += (hasAlpha ? srcData[pos + 1] : 255);
            }
            
            count++;
          }
        }

        c = (unsigned char)(pix[0] / count);
        *dstData++ = ((abs(c - expix[0]) < MIX_LIM) ? (unsigned char)expix[0] : c);
        
        if (isColor) {
          c = (unsigned char)(pix[1] / count);
          *dstData++ = ((abs(c - expix[1]) < MIX_LIM) ? (unsigned char)expix[1] : c);

          c = (unsigned char)(pix[2] / count);
          *dstData++ = ((abs(c - expix[2]) < MIX_LIM) ? (unsigned char)expix[2] : c);

          c = (unsigned char)(pix[3] / count);
          *dstData++ = ((abs(c - expix[3]) < MIX_LIM) ? (unsigned char)expix[3] : c);
        
        } else {
          c = (unsigned char)(pix[1] / count);
          *dstData++ = ((abs(c - expix[1]) < MIX_LIM) ? (unsigned char)expix[1] : c);
        }
      }
    }

  } else {
    NSSize icnsize = [icon size];
    NSRect srcr = NSMakeRect(0, 0, icnsize.width, icnsize.height);
    float fact = (icnsize.width >= icnsize.height) ? (icnsize.width / size) : (icnsize.height / size);
    NSSize newsize = NSMakeSize(floor(icnsize.width / fact + 0.5), floor(icnsize.height / fact + 0.5));	
    NSRect dstr = NSMakeRect(0, 0, newsize.width, newsize.height);
    NSBitmapImageRep *rep = nil;
    
    newIcon = [[NSImage alloc] initWithSize: newsize];
    [newIcon lockFocus];

    [icon drawInRect: dstr 
            fromRect: srcr 
           operation: NSCompositeSourceOver 
            fraction: 1.0];

    rep = [[NSBitmapImageRep alloc] initWithFocusedViewRect: dstr];
    [newIcon addRepresentation: rep];
    RELEASE (rep);
    
    [newIcon unlockFocus];
  }

  RELEASE (arp);

  return AUTORELEASE (newIcon);  
}
*/

- (NSImage *)lighterIcon:(NSImage *)icon
{
  CREATE_AUTORELEASE_POOL(arp);
  NSData *tiffdata = [icon TIFFRepresentation];
  NSBitmapImageRep *rep = [NSBitmapImageRep imageRepWithData: tiffdata];
  int samplesPerPixel = [rep samplesPerPixel];
  int bitsPerPixel = [rep bitsPerPixel];
  NSImage *newIcon;

	if (((samplesPerPixel == 3) && (bitsPerPixel == 24)) 
              || ((samplesPerPixel == 4) && (bitsPerPixel == 32))) {
    int pixelsWide = [rep pixelsWide];
    int pixelsHigh = [rep pixelsHigh];
    int bytesPerRow = [rep bytesPerRow];
    NSBitmapImageRep *newrep;
    unsigned char *srcData;
    unsigned char *dstData;
    unsigned char *psrc;
    unsigned char *pdst;
    unsigned char *limit;

    newIcon = [[NSImage alloc] initWithSize: NSMakeSize(pixelsWide, pixelsHigh)];

    newrep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                pixelsWide: pixelsWide
                                pixelsHigh: pixelsHigh
                                bitsPerSample: 8
                                samplesPerPixel: 4
                                hasAlpha: YES
                                isPlanar: NO
                                colorSpaceName: NSDeviceRGBColorSpace
                                bytesPerRow: 0
                                bitsPerPixel: 0];

    [newIcon addRepresentation: newrep];
    RELEASE (newrep); 

    srcData = [rep bitmapData];
    dstData = [newrep bitmapData];
    psrc = srcData;
    pdst = dstData;

    limit = srcData + pixelsHigh * bytesPerRow;

    while (psrc < limit) {
      *pdst++ = lighterLUT[*(psrc+0)];  
      *pdst++ = lighterLUT[*(psrc+1)];  
      *pdst++ = lighterLUT[*(psrc+2)];  
      *pdst++ = (bitsPerPixel == 32) ? *(psrc+3) : 255;
      psrc += (bitsPerPixel == 32) ? 4 : 3;
    }

  } else {
    newIcon = [icon copy];
  }

  RELEASE (arp);

  return [newIcon autorelease];  
}

- (NSImage *)darkerIcon:(NSImage *)icon
{
  CREATE_AUTORELEASE_POOL(arp);
  NSData *tiffdata = [icon TIFFRepresentation];
  NSBitmapImageRep *rep = [NSBitmapImageRep imageRepWithData: tiffdata];
  int samplesPerPixel = [rep samplesPerPixel];
  int bitsPerPixel = [rep bitsPerPixel];
  NSImage *newIcon;

	if (((samplesPerPixel == 3) && (bitsPerPixel == 24)) 
              || ((samplesPerPixel == 4) && (bitsPerPixel == 32))) {
    int pixelsWide = [rep pixelsWide];
    int pixelsHigh = [rep pixelsHigh];
    int bytesPerRow = [rep bytesPerRow];
    NSBitmapImageRep *newrep;
    unsigned char *srcData;
    unsigned char *dstData;
    unsigned char *psrc;
    unsigned char *pdst;
    unsigned char *limit;

    newIcon = [[NSImage alloc] initWithSize: NSMakeSize(pixelsWide, pixelsHigh)];

    newrep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes: NULL
                                pixelsWide: pixelsWide
                                pixelsHigh: pixelsHigh
                                bitsPerSample: 8
                                samplesPerPixel: 4
                                hasAlpha: YES
                                isPlanar: NO
                                colorSpaceName: NSDeviceRGBColorSpace
                                bytesPerRow: 0
                                bitsPerPixel: 0];

    [newIcon addRepresentation: newrep];
    RELEASE (newrep); 

    srcData = [rep bitmapData];
    dstData = [newrep bitmapData];
    psrc = srcData;
    pdst = dstData;

    limit = srcData + pixelsHigh * bytesPerRow;

    while (psrc < limit) {
      *pdst++ = darkerLUT[*(psrc+0)];  
      *pdst++ = darkerLUT[*(psrc+1)];  
      *pdst++ = darkerLUT[*(psrc+2)];  
      *pdst++ = (bitsPerPixel == 32) ? *(psrc+3) : 255;
      psrc += (bitsPerPixel == 32) ? 4 : 3;
    }

  } else {
    newIcon = [icon copy];
  }

  RELEASE (arp);

  return [newIcon autorelease];  
}

/* Thumbnails are read from the store when first drawn, not all at once
 * when thumbnails are switched on: the store may hold thousands. */
- (void)prepareThumbnailsCache
{
  DESTROY (tumbsCache);
  tumbsCache = [[FSNBoundedCache alloc] initWithCapacity: FSNThumbnailCacheCapacity];
}

- (NSImage *)thumbnailForPath:(NSString *)apath
{
  NSImage *tumb;
  NSString *file;

  if (usesThumbnails == NO || tumbsCache == nil)
    {
      return nil;
    }
  tumb = [tumbsCache objectForKey: apath];
  if (tumb != nil)
    {
      return tumb;
    }
  /* A path without an entry costs one dictionary lookup, no file access. */
  file = [[self thumbnailStore] fileForPath: apath
                                kind: GWThumbnailKindThumbnail
                              source: nil];
  if (file == nil)
    {
      return nil;
    }
  tumb = [[[NSImage alloc] initWithContentsOfFile: file] autorelease];
  if (tumb != nil)
    {
      [tumbsCache setObject: tumb forKey: apath];
    }
  return tumb;
}

/* Looked up when first needed rather than when FSNodeRep starts, so a
 * process that never draws an icon never opens the store. */
- (GWThumbnailStore *)thumbnailStore
{
  return [GWThumbnailStore sharedStore];
}

- (NSImage *)storedIconOfSize:(int)size
                       forKey:(NSString *)key
                         path:(NSString *)path
                       source:(NSString *)source
{
  NSMutableDictionary *dict = [iconsCache objectForKey: key];
  NSNumber *sizeKey = [NSNumber numberWithInt: size];
  NSNumber *baseKey = [NSNumber numberWithInt: 48];
  NSImage *icon = [dict objectForKey: sizeKey];
  NSData *png;

  if (icon != nil)
    {
      return icon;
    }
  png = [[self thumbnailStore] dataForPath: path kind: GWThumbnailKindIcon source: source];
  icon = png ? GWThumbnailImageFromPNG(png, size, [[self thumbnailStore] scaleFactor]) : nil;
  if (icon == nil)
    {
      return nil;
    }
  if (dict == nil)
    {
      dict = [NSMutableDictionary dictionary];
      [iconsCache setObject: dict forKey: key];
    }
  [dict setObject: icon forKey: sizeKey];
  /* cachedIconOfSize:forKey: resizes other sizes from the 48 point one. */
  if ([dict objectForKey: baseKey] == nil)
    {
      NSImage *base = (size == 48) ? icon
        : GWThumbnailImageFromPNG(png, 48, [[self thumbnailStore] scaleFactor]);

      if (base != nil)
        {
          [dict setObject: base forKey: baseKey];
        }
    }
  return icon;
}

- (NSImage *)storeIcon:(NSImage *)icon
                ofSize:(int)size
                forKey:(NSString *)key
                  path:(NSString *)path
                source:(NSString *)source
            watchCTime:(BOOL)watchCTime
{
  NSUInteger w = 0, h = 0;
  /* Read straight from the bitmap's memory, a few milliseconds even for a
   * large icon; encoding and writing happen on the store's workers. Only
   * the process that keeps the store converts anything. */
  NSData *rgba = [[self thumbnailStore] isWritable]
    ? GWThumbnailRGBAFromImage(icon, GW_THUMBNAIL_MAX_DECODE_SIDE, &w, &h) : nil;

  if (rgba != nil)
    {
      [[self thumbnailStore] storeRGBAInBackground: rgba width: w height: h
                                    forPath: path kind: GWThumbnailKindIcon
                                     source: source watchCTime: watchCTime];
    }
  return [self cachedIconOfSize: size forKey: key addBaseIcon: icon];
}

/**
 * Returns a Network icon if the given path is a FUSE network filesystem mount
 * (sshfs, etc.), or nil otherwise. Checks /proc/mounts for the filesystem type.
 */
- (NSImage *)networkIconForPath:(NSString *)path
{
  if (path == nil) return nil;

  NSString *procMounts = @"/proc/mounts";
  NSString *mountsContent;
  mountsContent = [NSString stringWithContentsOfFile: procMounts
                                             encoding: NSUTF8StringEncoding
                                                error: NULL];
  if (mountsContent == nil) return nil;

  NSArray *lines = [mountsContent componentsSeparatedByString: @"\n"];
  for (NSString *line in lines) {
    if ([line length] == 0) continue;
    NSArray *parts = [line componentsSeparatedByString: @" "];
    if ([parts count] < 3) continue;
    NSString *target = [parts objectAtIndex: 1];
    if ([target isEqualToString: path]) {
      NSString *fstype = [parts objectAtIndex: 2];
      if ([fstype hasPrefix: @"fuse."]) {
        NSImage *ic = [NSImage imageNamed: @"Network"];
        if (ic == nil) {
          ic = [NSImage imageNamed: @"Computer"];
        }
        if (ic) {
          [ic setScalesWhenResized: YES];
          [ic setSize: NSMakeSize(48, 48)];
          return ic;
        }
      }
      break;
    }
  }

  return nil;
}

@end


/*
    // original nearest neighbour algorithm
    
    for (y = 0; y < (int)newsize.height; y++) {
      for (x = 0; x < (int)newsize.width; x++) {
        int pos = (int)(bpp * (floor(y * yratio) * icnsize.width + floor(x * xratio)));

        *dstData++ = srcData[pos];
        
        if (isColor) {
          *dstData++ = srcData[pos + 1];
          *dstData++ = srcData[pos + 2];
        }
        
        if (hasAlpha) {
          if (isColor) {
            *dstData++ = srcData[pos + 3];
          } else {
            *dstData++ = srcData[pos + 1];
          }
        } else {
          *dstData++ = 255;
        }
      }
    }    
    
*/    
