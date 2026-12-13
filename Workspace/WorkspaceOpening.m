/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* WorkspaceOpening.m - opening files, folders, applications, URLs and
 * smart folders, from the selection or on request. */

#include "config.h"

#include <sys/stat.h>
#include <unistd.h>

#ifdef _WIN32
/* MinGW's sys/stat.h has no group/other execute bits. */
# ifndef S_IXGRP
#  define S_IXGRP 0
# endif
# ifndef S_IXOTH
#  define S_IXOTH 0
# endif
#endif

#import <AppKit/AppKit.h>
#import "Workspace.h"
#import "FSNodeRep.h"
#import "FSNFunctions.h"
#import "FSNAlias.h"
#import "FSNAliasFile.h"
#import "FSNLocationFile.h"
#import "GSFileMetadata.h"
#import "OpenWithController.h"
#import "GWApplicationLauncher.h"
#import "GWStationery.h"
#import "GWURLOpener.h"
#import "GWViewersManager.h"
#import "GWViewer.h"
#import "GWSearchController.h"
#import "GWSmartFolders.h"
#import "VolumeManager.h"
#import "Network/NetworkFSNode.h"
#import "Network/NetworkServiceItem.h"
#import "Network/NetworkServiceManager.h"

/* Where a system provides runappimage (NextBSD does), AppImages are run
   through it: it runs the AppImage with the system's Linux userland, cleans
   up the environment and the payload mount, and explains on stderr what is
   missing when the AppImage cannot run. */
static NSString *const GWRunAppImagePath = @"/usr/bin/runappimage";

/* An AppImage is an ELF executable with the type 2 marker 'A' 'I' 0x02 at
   offset 8 (the AppImage specification). */
static BOOL GWIsAppImageAtPath(NSString *path)
{
  NSFileHandle *fh = [NSFileHandle fileHandleForReadingAtPath: path];
  NSData *hdr;
  const unsigned char *b;

  if (fh == nil)
    return NO;
  hdr = [fh readDataOfLength: 11];
  [fh closeFile];
  if ([hdr length] < 11)
    return NO;
  b = (const unsigned char *)[hdr bytes];
  return b[0] == 0x7f && b[1] == 'E' && b[2] == 'L' && b[3] == 'F'
    && b[8] == 'A' && b[9] == 'I' && b[10] == 0x02;
}


@implementation Workspace (Opening)

- (void)openSelectedPaths:(NSArray *)paths newViewer:(BOOL)newv
{
  NSUInteger count = [paths count];
  NSUInteger i;
  
  [self setSelectedPaths: paths];      

  if (count > MAX_FILES_TO_OPEN_DIALOG) {
    NSString *msg1 = NSLocalizedString(@"Are you sure you want to open", @"");
    NSString *msg2 = NSLocalizedString(@"items?", @"");
  
    if (NSRunAlertPanel(nil,
                        @"%@ %lu %@",
                NSLocalizedString(@"Cancel", @""),
                NSLocalizedString(@"Yes", @""),
                nil, msg1, (unsigned long)count, msg2)) {
      return;
    }
  }
  
  for (i = 0; i < count; i++) {
    NSString *apath = [paths objectAtIndex: i];

    /* Check if this is a network virtual path */
    if ([NetworkFSNode isNetworkPath:apath]) {
      FSNode *node = [FSNode nodeWithPath:apath];

      if ([node isKindOfClass:[NetworkFSNode class]]) {
        NetworkFSNode *networkNode = (NetworkFSNode *)node;

        if ([networkNode isNetworkService]) {
          /* This is a network service item - try to open/mount it */
          NSString *mountPoint = [networkNode openNetworkService];

          if (mountPoint && newv) {
            /* Successfully mounted or opened - show viewer at mount point */
            FSNode *target = [FSNode nodeWithPath: mountPoint];
            if (target) {
              [vwrsManager openNode: target fromViewer: nil];
            }
          }
          /* If mount failed, openNetworkService already showed an error */
          continue;
        } else if ([networkNode isNetworkRoot]) {
          /* This is the /Network root - just open a viewer */
          if (newv) {
            [vwrsManager openNode: node fromViewer: nil];
          }
          continue;
        }
      }
    }

    /* "Open in Workspace" on a selected link hands over a URL string, not
     * a path. */
    if ([apath isAbsolutePath] == NO) {
      NSURL *url = [NSURL URLWithString: apath];

      if ([[url scheme] length] > 0) {
        [self openURL: url];
      }
      continue;
    }

    if ([fm fileExistsAtPath: apath]) {
      FSNode *node = [FSNode nodeWithPath: apath];
      if (node == nil || [node hasValidPath] == NO) {
        continue;
      }

      NS_DURING
        {
          /* The canonical open: folders open a viewer (growing from the
           * focused viewer's icon), everything else launches its app, its
           * icon growing out of its place (in -openNode:fromViewer:, so a
           * double-click plays it as well as Open).  When newv is NO,
           * directories are not opened at all. */
          if (newv || [node isDirectory] == NO) {
            [vwrsManager openNode: node fromViewer: nil];
          }
        }
      NS_HANDLER
        {
          FSNShowCannotOpenAlert([apath lastPathComponent]);
        }
      NS_ENDHANDLER
    }
  }
}

- (BOOL)openFile:(NSString *)fullPath withApplication:(NSString *)appName
{
  /* The user named the application: nothing is left to ask. */
  [vwrsManager armOpenAnimationForNode: [FSNode nodeWithPath: fullPath]
                            fromViewer: nil];
  [vwrsManager fireOpenAnimation];
  return [ws openFile: fullPath withApplication: appName];
}

- (void)openPaths:(NSArray *)paths withApplicationNode:(FSNode *)app
{
  NSUInteger i;

  /* The application is what opens, and its icon is where the user let go. */
  [vwrsManager armOpenAnimationForNode: app fromViewer: nil];
  [vwrsManager fireOpenAnimation];
  for (i = 0; i < [paths count]; i++) {
    NSString *path = [paths objectAtIndex: i];

    NS_DURING
      {
        [ws openFile: path withApplication: [app name]];
      }
    NS_HANDLER
      {
        FSNShowCannotOpenAlert([app name]);
      }
    NS_ENDHANDLER
  }
}

- (void)openSelectedPathsWith
{
  BOOL canopen = YES;
  NSUInteger i;

  for (i = 0; i < [selectedPaths count]; i++) {
    FSNode *node = [FSNode nodeWithPath: [selectedPaths objectAtIndex: i]];

    if (([node isPlain] == NO) 
          && (([node isPackage] == NO) || [node isApplication])) {
      canopen = NO;
      break;
    }
  }
  
  if (canopen) {
    [openWithController activate];
  }
}

- (BOOL)openFile:(NSString *)fullPath
{
  NSString *appName = nil;
  NSString *type = nil;
  BOOL success;
  NSURL *aURL;

  /* Everything below reads the item to tell what it is, which a FIFO
     would block on for good. */
  if ([fm fileExistsAtPath: fullPath] && !FSNOpensContentsAtPath(fullPath)) {
    NSRunAlertPanel(nil,
                    NSLocalizedString(@"\"%@\" is a special file, not a document, and cannot be opened.", @""),
                    NSLocalizedString(@"OK", @""),
                    nil, nil, [fm displayNameAtPath: fullPath]);
    return NO;
  }

#ifdef HAVE_MDKIT
  /* A smart folder opens as a folder window showing what it finds, not
     as a file in an editor. */
  if ([[fullPath pathExtension] isEqualToString: @"savedSearch"]) {
    return [self openSmartFolderAtPath:fullPath];
  }
#endif

/* Alias files (issue #71): opening an alias opens the target the record
   resolves to, not the file itself.  Only a file the Finder Info marks as an
   alias counts, so a text file that merely starts with "book" stays a file. */
  {
    FSNAlias *alias = [FSNAlias aliasWithContentsOfFile: fullPath];

    if (alias != nil) {
      NSString *target = [alias resolvePath];

      if (target == nil) {
        NSAlert *alert = [[[NSAlert alloc] init] autorelease];
        [alert setMessageText: @"Broken Alias"];
        [alert setInformativeText: [NSString stringWithFormat:
          @"The original of \"%@\" could not be found.",
          [fullPath lastPathComponent]]];
        [alert addButtonWithTitle: @"OK"];
        [alert runModal];
        return NO;
      }
      return [self openFile: target];
    }
  }

/* Early ELF detection: catch executables regardless of the reported type
      so we can prompt the user before any external app (like TextEdit)
      opens the file. This mirrors the later ELF handling but runs first.
      Only sniff regular files - opening a directory throws and would
      abort the open. */
   {
     BOOL isDir = NO;
     if ([fm fileExistsAtPath: fullPath isDirectory: &isDir] && isDir == NO) {
     NSFileHandle *fh = [NSFileHandle fileHandleForReadingAtPath: fullPath];
     if (fh) {
      NSData *hdr = [fh readDataOfLength:4];
      [fh closeFile];
      const unsigned char *bytes = (const unsigned char *)[hdr bytes];
      if ([hdr length] >= 4 && bytes[0] == 0x7f && bytes[1] == 'E' && bytes[2] == 'L' && bytes[3] == 'F') {
        NSError *err = nil;
        NSDictionary *attrs = [fm attributesOfItemAtPath: fullPath error: &err];
        if (attrs) {
          NSNumber *permNum = [attrs objectForKey: NSFilePosixPermissions];
          unsigned short perms = [permNum unsignedShortValue];
          if ((perms & S_IXUSR) != 0) {
            /* Already executable - launch directly without prompting */
            [self launchElfAndMonitor: fullPath];
            return YES;
          } else {
            /* Not executable - ask user to trust */
            NSAlert *alert = [[[NSAlert alloc] init] autorelease];
            [alert setMessageText: @"Trust This Application?"];
            [alert setInformativeText: [NSString stringWithFormat: @"Do you want to trust and run the application \"%@\"?", [fullPath lastPathComponent]]];
            [alert addButtonWithTitle: @"Cancel"];
            [alert addButtonWithTitle: @"Trust and Run"];
            NSInteger resp = [alert runModal];
            if (resp == NSAlertSecondButtonReturn) {
              unsigned short newPerms = perms | S_IXUSR | S_IXGRP | S_IXOTH;
              NSDictionary *newAttrs = [NSDictionary dictionaryWithObject: [NSNumber numberWithUnsignedShort: newPerms]
                                                                   forKey: NSFilePosixPermissions];
              NSError *err2 = nil;
              BOOL ok = [fm setAttributes: newAttrs ofItemAtPath: fullPath error: &err2];
              if (!ok) {
                NSAlert *errAlert = [[[NSAlert alloc] init] autorelease];
                [errAlert setMessageText: @"Error"];
                [errAlert setInformativeText: [NSString stringWithFormat: @"Could not set executable permissions on \"%@\": %@", [fullPath lastPathComponent], [err2 localizedDescription]]];
                [errAlert addButtonWithTitle: @"OK"];
                [errAlert runModal];
                return NO;
              }

              [vwrsManager openAnimationFollowsSheet];
              [self launchElfAndMonitor: fullPath];
              return YES;
            } else {
              return NO;
            }
          }
        }
      }
    }
    }
  }

  /* Check if this is a network virtual path first.
   *
   * The network branch should only handle (a) the /Network root itself, or
   * (b) a direct child of /Network that matches a known, unmounted network
   * service.  Deeper paths — i.e. real files and directories on an
   * already-mounted share — must fall through to regular file handling
   * (disk images, AVFS archives, application dispatch, etc.).  Otherwise
   * double-clicking e.g. /Network/host/images/foo.squashfs would dead-end
   * here instead of reaching the squashfs mounter below. */
  BOOL handleAsNetwork = NO;
  if ([NetworkFSNode isNetworkPath:fullPath]) {
    if ([fullPath isEqualToString:NetworkVirtualPath]) {
      handleAsNetwork = YES;
    } else {
      /* Only direct children of /Network are candidates for service dispatch. */
      NSArray *comps = [fullPath pathComponents];
      if ([comps count] == 3) {
        NSString *directChild = [fullPath lastPathComponent];
        NetworkServiceManager *mgr = [NetworkServiceManager sharedManager];
        for (NetworkServiceItem *it in [mgr allServices]) {
          if ([[it displayName] isEqualToString:directChild]) {
            handleAsNetwork = YES;
            break;
          }
        }
      }
    }
  }

  if (handleAsNetwork) {

    /* For network paths, we need to create the appropriate NetworkFSNode */
    NetworkFSNode *networkNode = nil;

    if ([fullPath isEqualToString:NetworkVirtualPath]) {
      /* This is the /Network root */
      networkNode = [NetworkFSNode networkRootNode];
    } else {
      /* This is a service under /Network - need to find the service item */
      NSString *serviceName = [fullPath lastPathComponent];
      
      NetworkServiceManager *manager = [NetworkServiceManager sharedManager];
      NSArray *services = [manager allServices];
      
      for (NetworkServiceItem *item in services) {
        if ([[item displayName] isEqualToString:serviceName]) {
          networkNode = [NetworkFSNode nodeWithServiceItem:item];
          break;
        }
      }
      
      if (!networkNode) {
        return NO;
      }
    }
    
    
    if ([networkNode isNetworkService]) {
      /* This is a network service item - try to open/mount it */
      NSString *mountPoint = nil;
      
      NS_DURING
        {
          mountPoint = [networkNode openNetworkService];
        }
      NS_HANDLER
        {
          NSRunAlertPanel(NSLocalizedString(@"error", @""), 
              @"Error mounting network service: %@",
                                            NSLocalizedString(@"OK", @""), 
                                            nil, 
                                            nil, [localException reason]);
          return NO;
        }
      NS_ENDHANDLER
      
        
        if (mountPoint) {
          /* Successfully mounted - show viewer at mount point */
          [self newViewerAtPath:mountPoint];
          return YES;
        }
        /* If mount failed, openNetworkService already showed an error */
        return NO;
      } else if ([networkNode isNetworkRoot]) {
        /* This is the /Network root - just open a viewer */
        [self newViewerAtPath:fullPath];
        return YES;
      }
  }

  /* Check if this is a disk image file */
  NSString *ext = [[fullPath pathExtension] lowercaseString];
  if ([ext isEqualToString:@"dmg"]) {
    /* Mounting a DMG can block for several seconds (the helper tool
     * launching, then -verifyMountPoint:pid:error: retrying up to ~10s
     * waiting for its contents to appear) - run it on a background thread
     * so this double-click does not freeze the whole desktop while it
     * waits. -diskImageMountCompleted: opens the viewer once it is really
     * there, on the main thread, same as the synchronous call used to. */
    VolumeManager *volMgr = [VolumeManager sharedManager];
    [volMgr mountDMGFile:fullPath
             onMainThread:self
                 selector:@selector(diskImageMountCompleted:)];
    return YES;
  } else if ([ext isEqualToString:@"iso"] || [ext isEqualToString:@"bin"] ||
             [ext isEqualToString:@"nrg"] || [ext isEqualToString:@"img"] ||
             [ext isEqualToString:@"mdf"] ||
             [ext isEqualToString:@"squashfs"] || [ext isEqualToString:@"sqsh"] ||
             [ext isEqualToString:@"sfs"]) {
    /* Same reasoning as the DMG case above. */
    VolumeManager *volMgr = [VolumeManager sharedManager];
    [volMgr mountFuseisoImage:fullPath
                  onMainThread:self
                      selector:@selector(diskImageMountCompleted:)];
    return YES;
  }
  
  /* Check if this is an archive file that AVFS can handle.
   * Note: sshfs is given precedence for SSH/SFTP - those are handled
   * by the Network subsystem above. AVFS handles:
   * - Archives: tar, zip, rar, 7z, ar, cpio, lha, zoo, rpm, deb, jar, etc.
   * - Compressed: gz, bz2, xz, lzma, zstd, lzip
   * - Compressed archives: tar.gz, tar.bz2, tar.xz, tgz, tbz2, etc.
   */
  VolumeManager *volMgr = [VolumeManager sharedManager];
  if ([volMgr isAvfsSupportedFile:fullPath]) {
    NSString *virtualPath = [volMgr openAvfsArchive:fullPath];
    if (virtualPath) {
      /* Wait briefly for AVFS to process the archive */
      usleep(300000);  /* 0.3 second delay */
      [self newViewerAtPath:virtualPath];
      return YES;
    }
    /* If AVFS failed, fall through to try opening with an application */
  }

  aURL = nil;

  /* Stationery first: a pad with a creator code still opens as a new copy
   * in that application, never as the pad itself. */
  {
    GSFileMetadata *md = [GSFileMetadata metadataForFileAtPath: fullPath];

    if ([md isStationery])
      {
        NSError *error = nil;
        NSString *copyPath = [GWStationery makeCopyOfStationeryAtPath: fullPath
                                                                 error: &error];

        if (copyPath == nil)
          {
            NSRunAlertPanel(nil, @"%@", _(@"OK"), nil, nil,
                            [error localizedDescription]);
            return NO;
          }
        return [self openFile: copyPath];
      }
    if ([md creatorCode] != 0)
      {
        NSString *appPath = [self applicationForCreatorCode: [md creatorCode]];

        if (appPath)
          {
            [vwrsManager fireOpenAnimation];
            return [[NSWorkspace sharedWorkspace] openFile: fullPath withApplication: appPath];
          }
      }
  }

  [ws getInfoForFile: fullPath application: &appName type: &type];

  /* A document package (x.pages, x.rtfd, ...) that no application claims
   * would go to NSWorkspace with no application, which hands it back to
   * Workspace itself as the folder handler and lands here again, forever.
   * Finder says there is no application for it; offer Open as Folder. */
  {
    FSNode *node = [FSNode nodeWithPath: fullPath];

    if ([node isDirectory] && [node isPackage] && ([node isApplication] == NO)
        && (appName == nil
            || [[[appName lastPathComponent] stringByDeletingPathExtension]
                 isEqualToString: [[NSProcessInfo processInfo] processName]]))
      {
        NSInteger choice = NSRunAlertPanel(
          [NSString stringWithFormat: _(@"There is no application set to open \"%@\"."),
                    [fullPath lastPathComponent]],
          _(@"Use Open as Folder to look inside it."),
          _(@"Open as Folder"), _(@"Cancel"), nil);

        if (choice == NSAlertDefaultReturn)
          {
            /* asFolder: newViewerAtPath: would route the package through
             * this method again and show the alert once more. */
            [vwrsManager openNode: node fromViewer: nil asFolder: YES];
            return YES;
          }
        return NO;
      }
  }

  /* If file is a plain file, check for ELF magic and handle executable prompting.

   * This mirrors how archives are intercepted earlier: special-case before
   * falling through to the generic "open with application" handler.
   * Only sniff regular files - packages (application bundles etc.) are
   * directories, and opening them as a file throws.
   */
  if (type == NSPlainFileType) {
    BOOL isDir = NO;
    if ([fm fileExistsAtPath: fullPath isDirectory: &isDir] && isDir == NO) {
    NSFileHandle *fh = [NSFileHandle fileHandleForReadingAtPath: fullPath];
    if (fh) {
      NSData *hdr = [fh readDataOfLength:4];
      [fh closeFile];
      const unsigned char *bytes = (const unsigned char *)[hdr bytes];
      if ([hdr length] >= 4 && bytes[0] == 0x7f && bytes[1] == 'E' && bytes[2] == 'L' && bytes[3] == 'F') {
        /* Looks like an ELF binary. Check executable bit. */
        NSError *err = nil;
        NSDictionary *attrs = [fm attributesOfItemAtPath: fullPath error: &err];
        if (attrs) {
          NSNumber *permNum = [attrs objectForKey: NSFilePosixPermissions];
          unsigned short perms = [permNum unsignedShortValue];
          /* If owner execute is set, launch directly without prompting. */
          if ((perms & S_IXUSR) != 0) {
            [self launchElfAndMonitor: fullPath];
            return YES;
          } else {
            /* Owner execute not set, ask the user whether to trust and set it. */
            NSAlert *alert = [[[NSAlert alloc] init] autorelease];
            [alert setMessageText: @"Trust This Application?"];
            [alert setInformativeText: [NSString stringWithFormat: @"Do you want to trust and run the application \"%@\"?", [fullPath lastPathComponent]]];
            [alert addButtonWithTitle: @"Cancel"];
            [alert addButtonWithTitle: @"Trust and Run"];
            NSInteger resp = [alert runModal];
            if (resp == NSAlertSecondButtonReturn) {
              unsigned short newPerms = perms | S_IXUSR | S_IXGRP | S_IXOTH;
              NSDictionary *newAttrs = [NSDictionary dictionaryWithObject: [NSNumber numberWithUnsignedShort: newPerms]
                                                                   forKey: NSFilePosixPermissions];
              NSError *err2 = nil;
              BOOL ok = [fm setAttributes: newAttrs ofItemAtPath: fullPath error: &err2];
              if (!ok) {
                NSAlert *errAlert = [[[NSAlert alloc] init] autorelease];
                [errAlert setMessageText: @"Error"];
                [errAlert setInformativeText: [NSString stringWithFormat: @"Could not set executable permissions on \"%@\": %@", [fullPath lastPathComponent], [err2 localizedDescription]]];
                [errAlert addButtonWithTitle: @"OK"];
                [errAlert runModal];
                return NO;
              }

              /* Launch and monitor the program in background; return YES since we handled it. */
              [vwrsManager openAnimationFollowsSheet];
              [self launchElfAndMonitor: fullPath];
              return YES;
            } else {
              /* User declined - do not open */
              return NO;
            }
          }
        }
      }
    }
    }
  }

  if (type == NSDirectoryFileType)
    {
      [self newViewerAtPath: fullPath];
      return YES;
    }
  else if (type == NSPlainFileType)
    {
      if ([FSNLocationFile isLocationFilePath: fullPath])
	{
	  aURL = [FSNLocationFile URLForLocationFileAtPath: fullPath];
	  if (aURL == nil)
	    {
	      /* Never hand a location file we cannot read to another
	       * application as if it were a document. */
	      FSNShowCannotOpenAlert([fullPath lastPathComponent]);
	      return NO;
	    }
        }
    }
  
  NS_DURING
    {
      if (aURL == nil)
        {
          /* Without an application NSWorkspace only says that there is
           * none: nothing opens, so nothing animates. */
          if (appName != nil)
            {
              [vwrsManager fireOpenAnimation];
            }
          success = [ws openFile: fullPath withApplication: appName];
        }
      else
        {
          /* A link may still end in a question or an error; animate only
           * what did open. */
          success = [self openURL: aURL];
          if (success)
            {
              [vwrsManager fireOpenAnimation];
            }
        }
    }
  NS_HANDLER
    {
      FSNShowCannotOpenAlert([fullPath lastPathComponent]);                                     
      success = NO;
    }
  NS_ENDHANDLER  
  
    return success;
}

/* Main-thread completion for the async disk-image/ISO mounts -openFile:
 * kicks off above: opens the viewer once the mount is really there, or
 * does nothing on failure (mountDMGFile:/mountFuseisoImage: already showed
 * an alert before delivering nil here) - the same two outcomes the old
 * synchronous call produced, just arriving later instead of blocking for
 * them. */
- (void)diskImageMountCompleted:(NSString *)mountPoint
{
  if (mountPoint) {
    [self newViewerAtPath:mountPoint];
  }
}

- (BOOL)openURL:(NSURL *)url
{
  GWURLOpener *opener;
  NSError *error = nil;

  if ([url isFileURL]) {
    return [ws openURL: url];
  }

  opener = AUTORELEASE ([GWURLOpener new]);
  if ([opener openURL: url error: &error]) {
    return YES;
  }
  if (error != nil) {
    NSRunAlertPanel(NSLocalizedString(@"error", @""),
                    @"%@",
                    NSLocalizedString(@"OK", @""), nil, nil,
                    [error localizedDescription]);
    return NO;
  }
  /* Asking is the last resort: a site handing a login result back to an
   * installed application must reach it without the user's help. */
  return [openWithController activateForURL: url];
}

- (BOOL)application:(NSApplication *)theApplication 
           openFile:(NSString *)filename
{
  BOOL isDir;

  if ([filename isAbsolutePath] 
                    && [fm fileExistsAtPath: filename isDirectory: &isDir]) {
    NSString *type = nil;
    NSString *appName;

    [ws getInfoForFile: filename application: &appName type: &type];
    if (isDir && type == NSDirectoryFileType) {
      [self newViewerAtPath: filename];
      return YES;
    }

    // it is a direcotry or a bundle, which is a NSFilePlainType
    [self openFile: filename];
    return YES;
  } 

  return NO;
}

/**
 * Return the full path of the application to use for a given Mac
 * creator code (FourCharCode), or nil if no mapping is known.
 *
 * Uses a hardcoded dictionary of known creator code -> app name
 * mappings, then looks up the app via NSWorkspace. If no app is
 * found, returns nil so the caller falls through to extension-based
 * lookup.
 */
- (NSString *)applicationForCreatorCode:(GSOType)creatorCode
{
  static NSDictionary *creatorMap = nil;
  if (!creatorMap)
    {
      creatorMap = [[NSDictionary alloc] initWithObjectsAndKeys:
        @"TextEdit",                 @"ttxt",       // SimpleText / plain text
        @"LibreOffice",              @"MSWD",       // Microsoft Word
        @"LibreOffice",              @"exel",       // Microsoft Excel
        @"LibreOffice",              @"PPT3",       // Microsoft PowerPoint
        @"Preview",                  @"prvw",       // Preview (images / PDF)
        @"Preview",                  @"pdf ",       // PDF
        @"GV",                       @"xviz",       // GraphicConverter (XV preview)
        @"ImageMagick",              @"PNGf",       // PNG image
        @"ImageMagick",              @"JPEG",       // JPEG image
        @"ImageMagick",              @"GIFf",       // GIF image
        @"Terminal",                 @"trmx",       // Terminal
        @"TextEdit",                 @"R*ch",       // Rich text
        @"GWorkspace",               @"GWSP",       // GWorkspace itself
        nil];
    }

  /* Convert GSOType (32-bit FourCharCode) to a 4-character NSString. */
  char code[5] = {
    (char)((creatorCode >> 24) & 0xFF),
    (char)((creatorCode >> 16) & 0xFF),
    (char)((creatorCode >> 8) & 0xFF),
    (char)(creatorCode) & 0xFF,
    0
  };
  NSString *codeStr = [NSString stringWithCString: code encoding: NSASCIIStringEncoding];
  NSString *appName = [creatorMap objectForKey: codeStr];

  if (appName)
    {
      NSString *fullPath = [[NSWorkspace sharedWorkspace] fullPathForApplication: appName];
      return fullPath;
    }

  return nil;
}

- (void)launchElfAndMonitor:(NSString *)path
{
  /* Every question about the program ("Trust This Application?") has been
   * answered by now: the open is committed. */
  [vwrsManager fireOpenAnimation];
  /* Launch and monitor in background thread to avoid blocking UI. */
  if (GWIsAppImageAtPath(path)
      && [[NSFileManager defaultManager] isExecutableFileAtPath: GWRunAppImagePath])
    {
      [GWApplicationLauncher launchAndMonitor: GWRunAppImagePath
                                withArguments: [NSArray arrayWithObject: path]];
      return;
    }
  [GWApplicationLauncher launchAndMonitor:path withArguments:nil];
}

- (void)openSelection:(id)sender
{
  [self openSelectionInNewViewer: YES];
}

- (void)openSelectionAsFolder:(id)sender
{
  if (selectedPaths && [selectedPaths count] == 1) {
    NSString *path = [selectedPaths objectAtIndex: 0];
    [self openSelectedPaths: [NSArray arrayWithObject: path] newViewer: YES];
  }
}

#ifdef HAVE_MDKIT
/* A smart folder open in a window is brought to the front; otherwise a
 * new window opens on it, over the folder it searches. */
- (BOOL)openSmartFolderAtPath:(NSString *)path
{
  NSString *why = nil;
  GWSearchQuery *query;
  GWViewer *viewer;
  id candidate;

  for (candidate in [vwrsManager allViewers]) {
    if ([candidate isKindOfClass:[GWViewer class]] &&
        [[[candidate searchController] smartFolderPath] isEqual:path]) {
      [candidate activate];
      return YES;
    }
  }
  query = [GWSmartFolders queryOfSmartFolderAtPath:path error:&why];
  if (query == nil) {
    [GWSmartFolders reportSmartFolderAtPath:path cannotBeShown:why];
    return NO;
  }
  viewer = [vwrsManager viewerOfType:BROWSING
                            showType:nil
                             forNode:[FSNode nodeWithPath:[query folderPath]]
                       showSelection:NO
                      closeOldViewer:nil
                            forceNew:YES];
  [viewer showSearchQuery:query];
  [[viewer searchController] setSmartFolderPath:path];
  [viewer activate];
  return YES;
}
#endif

@end
