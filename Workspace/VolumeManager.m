/* VolumeManager.m
 *
 * Implementation of disk image volume mounting
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <signal.h>
#import <unistd.h>
#import "VolumeManager.h"
#import "AVFSMount.h"
#import "Workspace.h"
#import "FSNode.h"
#import "FSNodeRep.h"
#import "FSNFunctions.h"
#import "GWVolumeHolders.h"
#import "Desktop/GWDesktopManager.h"
#import "Desktop/GWDesktopView.h"
#import "GWProcessAlive.h"
#import "GWToolPath.h"
#import "GWUnmountHelper.h"
#import "FileViewer/GWVolumeID.h"

/* How long the process serving a disk image gets to unmount it once asked
 * to end; the eject runs on the main thread. */
static const NSTimeInterval UnmountGrace = 2.0;

#import "GWFileSystemPath.h"

static VolumeManager *sharedInstance = nil;

@implementation VolumeManager

+ (VolumeManager *)sharedManager
{
  if (sharedInstance == nil) {
    sharedInstance = [[VolumeManager alloc] init];
  }
  return sharedInstance;
}

+ (BOOL)isDiskImageMount:(NSString *)path
{
  if (!path) return NO;
  VolumeManager *manager = [VolumeManager sharedManager];
  @synchronized(manager) {
    return [manager->diskImageMountPoints containsObject:path];
  }
}

- (id)init
{
  self = [super init];
  if (self) {
    mountedVolumes = [[NSMutableDictionary alloc] init];
    mountedVolumesPIDs = [[NSMutableDictionary alloc] init];
    diskImageMountPoints = [[NSMutableSet alloc] init];
    avfsVirtualPaths = [[NSMutableSet alloc] init];
    fm = [NSFileManager defaultManager];
  }
  return self;
}

- (void)dealloc
{
  [self unmountAll];
  [mountedVolumes release];
  [mountedVolumesPIDs release];
  [diskImageMountPoints release];
  [avfsVirtualPaths release];
  [super dealloc];
}

/* DMG mounting is provided by darling-dmg (HFS+/HFSX images) with apfs-fuse
 * (APFS images) as a fallback. If neither is present we have no way to mount
 * the file at all, so report both together rather than a tool-specific alert. */
- (void)showNoDmgToolInstalledAlert
{
  if (![NSThread isMainThread]) {
    /* A mount can now run from the async wrappers' background thread
     * (below); NSAlert's modal loop still has to be pumped from the main
     * thread, so hop back instead of assuming a caller already is there. */
    [self performSelectorOnMainThread:@selector(showNoDmgToolInstalledAlert)
                            withObject:nil
                         waitUntilDone:NO];
    return;
  }

  NSAlert *alert = [[NSAlert alloc] init];
  [alert setMessageText:@"DMG Mount Tool Not Installed"];
  [alert setInformativeText:
    @"Mounting DMG files requires darling-dmg (HFS+) or apfs-fuse (APFS),\n"
    @"but neither is installed.\n\n"
    @"To install them, see:\n"
    @"https://github.com/darlinghq/darling-dmg\n"
    @"https://github.com/sgan81/apfs-fuse"];
  [alert setAlertStyle:NSWarningAlertStyle];
  [alert addButtonWithTitle:@"OK"];
  [alert runModal];
  [alert release];
}

- (void)showFuseisoNotInstalledAlert
{
  if (![NSThread isMainThread]) {
    [self performSelectorOnMainThread:@selector(showFuseisoNotInstalledAlert)
                            withObject:nil
                         waitUntilDone:NO];
    return;
  }

  NSAlert *alert = [[NSAlert alloc] init];
  [alert setMessageText:@"fuseiso Not Installed"];
  [alert setInformativeText:
    @"fuseiso is required to mount ISO/BIN/NRG/IMG/MDF files.\n\n"
    @"To install it:\n"
    @"• Debian/Ubuntu: sudo apt-get install fuseiso\n"
    @"• Fedora: sudo dnf install fuseiso\n"
    @"• Arch: sudo pacman -S fuseiso"];
  [alert setAlertStyle:NSWarningAlertStyle];
  [alert addButtonWithTitle:@"OK"];
  [alert runModal];
  [alert release];
}

- (void)showErrorAlert:(NSString *)errorMsg
{
  if (![NSThread isMainThread]) {
    [self performSelectorOnMainThread:@selector(showErrorAlert:)
                            withObject:errorMsg
                         waitUntilDone:NO];
    return;
  }

  NSAlert *alert = [[NSAlert alloc] init];
  [alert setMessageText:@"Mount Error"];
  [alert setInformativeText:errorMsg];
  [alert setAlertStyle:NSWarningAlertStyle];
  [alert addButtonWithTitle:@"OK"];
  [alert runModal];
  [alert release];
}

/* Workspace never offers to end itself: its own holds are dropped from the
 * list, so a volume it keeps open is shown as busy by the usual error. */
- (NSArray *)otherHoldersOfPath:(NSString *)mountPath
{
  NSMutableArray *others = [NSMutableArray array];
  pid_t own = getpid();

  for (NSDictionary *holder in [GWVolumeHolders processesUsingPath:mountPath]) {
    if ([[holder objectForKey:@"pid"] intValue] != (int)own) {
      [others addObject:holder];
    }
  }
  return others;
}

- (BOOL)confirmForceUnmountOfPath:(NSString *)mountPath holders:(NSArray *)holders
{
  if (![NSThread isMainThread]) {
    /* An unmount can run on a background thread; the answer is needed
     * before it goes on, so this waits for the main thread's alert. */
    NSMutableDictionary *box = [NSMutableDictionary dictionaryWithObjectsAndKeys:
      mountPath, @"path", holders, @"holders", nil];
    [self performSelectorOnMainThread:@selector(runForceUnmountAlert:)
                           withObject:box
                        waitUntilDone:YES];
    return [[box objectForKey:@"answer"] boolValue];
  }
  NSMutableDictionary *box = [NSMutableDictionary dictionaryWithObjectsAndKeys:
    mountPath, @"path", holders, @"holders", nil];
  [self runForceUnmountAlert:box];
  return [[box objectForKey:@"answer"] boolValue];
}

- (void)runForceUnmountAlert:(NSMutableDictionary *)box
{
  NSMutableArray *names = [NSMutableArray array];

  for (NSDictionary *holder in [box objectForKey:@"holders"]) {
    NSString *name = [holder objectForKey:@"name"];
    if ([name length] > 0 && ![names containsObject:name]) {
      [names addObject:name];
    }
  }

  NSAlert *alert = [[NSAlert alloc] init];
  [alert setMessageText:[NSString stringWithFormat:
    @"The volume \"%@\" is in use.", [[box objectForKey:@"path"] lastPathComponent]]];
  [alert setInformativeText:[NSString stringWithFormat:
    @"Used by: %@.\n\nForce quit them and unmount the volume? "
    @"Unsaved changes in them are lost.",
    [names componentsJoinedByString:@", "]]];
  [alert setAlertStyle:NSWarningAlertStyle];
  [alert addButtonWithTitle:@"Force Quit and Unmount"];
  [alert addButtonWithTitle:@"Cancel"];
  NSInteger choice = [alert runModal];
  [alert release];
  [box setObject:[NSNumber numberWithBool:(choice == NSAlertFirstButtonReturn)]
          forKey:@"answer"];
}

- (NSString *)mountPointForImageFile:(NSString *)imagePath
{
  /* mountedVolumes can now be written from the async wrappers' background
   * thread while this is read from the main thread (or vice versa). */
  @synchronized(self) {
    return [mountedVolumes objectForKey:imagePath];
  }
}

/* Returns the mount point already tracked for imagePath if it is still
 * genuinely mounted, evicting the entry and returning nil if it exists but
 * is stale - the exact case -isMountPointActive: was fixed to detect.
 * Shared by all three mount methods below instead of each repeating its
 * own check-and-evict. */
- (NSString *)activeExistingMountForImage:(NSString *)imagePath
{
  NSString *existingMount;
  @synchronized(self) {
    existingMount = [[mountedVolumes objectForKey:imagePath] copy];
  }
  if (existingMount && [self isMountPointActive:existingMount]) {
    return [existingMount autorelease];
  }
  if (existingMount) {
    @synchronized(self) {
      [mountedVolumes removeObjectForKey:imagePath];
      [mountedVolumesPIDs removeObjectForKey:imagePath];
    }
    [existingMount release];
  }
  return nil;
}

/* Records a completed mount so every mount type shares one synchronized
 * point of truth instead of repeating unguarded dictionary/set mutations -
 * load-bearing now that a mount can finish on a background thread while
 * another one is still in flight (see the async wrappers below). */
- (void)recordMount:(NSString *)mountPoint pid:(int)taskPid forImage:(NSString *)imagePath
{
  @synchronized(self) {
    [mountedVolumes setObject:mountPoint forKey:imagePath];
    [mountedVolumesPIDs setObject:[NSNumber numberWithInt:taskPid] forKey:imagePath];
    [diskImageMountPoints addObject:mountPoint];
  }
}

- (BOOL)isMountPointActive:(NSString *)mountPoint
{
  return VMPathIsActiveMountPoint(mountPoint);
}

/* Verify that the mount point has at least one entry and that the FUSE PID is running */
- (BOOL)verifyMountPoint:(NSString *)mountPoint pid:(int)pid error:(NSString **)errorOut
{
  /* Retry briefly to allow mounts that populate contents asynchronously to settle */
  const int maxRetries = 20; /* up to ~10 seconds with 500ms sleep */
  const useconds_t sleepUs = 500000; /* 0.5s */
  int attempt = 0;
  NSError *contentsError = nil;

  for (attempt = 0; attempt < maxRetries; attempt++) {
    if (pid > 0 && !GWProcessIsAlive(pid)) {
      if (errorOut) {
        *errorOut = [NSString stringWithFormat:@"FUSE process %d is not running", pid];
      }
      return NO;
    }

    contentsError = nil;
    NSArray *contents = [fm contentsOfDirectoryAtPath:mountPoint error:&contentsError];
    if (!contentsError && contents && [contents count] > 0) {
      /* Success: PID is either valid or not required, and we have contents */
      return YES;
    }

    /* If there is a contents error like EACCES, abort early */
    if (contentsError) {
      if (errorOut) {
        *errorOut = [NSString stringWithFormat:@"Mount point validation failed: %@", [contentsError localizedDescription]];
      }
      return NO;
    }

    /* Sleep a short while before retrying */
    usleep(sleepUs);
  }

  /* If the PID died during wait, prefer that message */
  if (pid > 0 && !GWProcessIsAlive(pid)) {
    if (errorOut) {
      *errorOut = [NSString stringWithFormat:@"FUSE process %d is not running", pid];
    }
    return NO;
  }

  /* Final attempt: read directory one more time to capture state for diagnostics */
  NSError *finalErr = nil;
  NSArray *finalContents = [fm contentsOfDirectoryAtPath:mountPoint error:&finalErr];
  if (finalContents && [finalContents count] > 0) {
    /* Rare race: contents appeared right after retries; consider success */
    return YES;
  }

  /* Otherwise, report no files found after retries, include listing/error when available (do not mention wait duration) */
  if (errorOut) {
    NSString *detail = @"";
    if (finalErr) {
      detail = [NSString stringWithFormat:@" (%@)", [finalErr localizedDescription]];
    }
    *errorOut = [NSString stringWithFormat:@"Mount point validation failed: No files or directories found%@", detail];
  }
  return NO;
}

/* An empty directory in /Volumes named after the image, -2, -3, ... when
 * the name is taken by something that is not an empty directory. */
- (NSString *)createMountPointForImage:(NSString *)imagePath fallbackName:(NSString *)fallback
{
  NSString *mediaDir = @"/Volumes";
  NSString *imageName = [[imagePath lastPathComponent] stringByDeletingPathExtension];
  NSCharacterSet *invalidChars = [NSCharacterSet characterSetWithCharactersInString:@"/\\:*?\"<>|"];
  NSString *sanitizedName = [[imageName componentsSeparatedByCharactersInSet:invalidChars]
                              componentsJoinedByString:@"-"];
  NSString *mountPoint;
  int counter = 2;
  BOOL isDir;

  if ([sanitizedName length] == 0) {
    sanitizedName = fallback;
  }

  mountPoint = [mediaDir stringByAppendingPathComponent:sanitizedName];

  while ([fm fileExistsAtPath:mountPoint]) {
    if ([fm fileExistsAtPath:mountPoint isDirectory:&isDir] && isDir) {
      NSError *contentsError = nil;
      NSArray *contents = [fm contentsOfDirectoryAtPath:mountPoint error:&contentsError];
      if (!contentsError && [contents count] == 0) {
        return mountPoint;
      }
    }

    mountPoint = [mediaDir stringByAppendingPathComponent:
                  [NSString stringWithFormat:@"%@-%d", sanitizedName, counter]];
    counter++;

    if (counter > 100) {
      return nil;
    }
  }

  if (![fm createDirectoryAtPath:mountPoint
     withIntermediateDirectories:YES
                      attributes:nil
                           error:NULL]) {
    return nil;
  }

  return mountPoint;
}

- (void)registerVolumeWithDesktop:(NSString *)mountPoint
{
  [self registerVolumeWithDesktop:mountPoint isDiskImage:NO];
}

- (void)registerVolumeWithDesktop:(NSString *)mountPoint isDiskImage:(BOOL)isDiskImage
{
  if (![NSThread isMainThread]) {
    /* FSNode/FSNodeRep and the desktop view are AppKit-adjacent state that
     * must only be touched from the main thread; a mount can now finish on
     * a background thread (see the async wrappers below), so hop back
     * instead of assuming this call already started out there. */
    NSDictionary *args = [NSDictionary dictionaryWithObjectsAndKeys:
      mountPoint, @"mountPoint",
      [NSNumber numberWithBool:isDiskImage], @"isDiskImage", nil];
    [self performSelectorOnMainThread:@selector(_registerVolumeWithDesktopArgs:)
                            withObject:args
                         waitUntilDone:NO];
    return;
  }

  /* Mark as mount point and register with desktop */
  @try {
    FSNode *vnode = [FSNode nodeWithPath:mountPoint];
    if (vnode) {
      [vnode setMountPoint:YES];
    }
    
    [[FSNodeRep sharedInstance] addVolumeAt:mountPoint isDiskImage:isDiskImage];
    
    /* Notify the desktop view directly (critical for volume to appear on desktop) */
    id desktopView = [[[Workspace gworkspace] desktopManager] desktopView];
    if ([desktopView respondsToSelector:@selector(newVolumeMountedAtPath:)]) {
      [desktopView newVolumeMountedAtPath: mountPoint];
    }
  } @catch (NSException *e) {
  }
}

/* Shows a disk image just mounted and tells the viewers.  Mounts finish on
 * a worker thread, but the notice goes to observers on the main thread:
 * one of them forwards it to another process through a proxy that only
 * the main thread may use. */
- (void)announceDiskImageMountedAt:(NSString *)mountPoint
{
  if (![NSThread isMainThread]) {
    [self performSelectorOnMainThread:@selector(announceDiskImageMountedAt:)
                           withObject:mountPoint
                        waitUntilDone:NO];
    return;
  }

  [self registerVolumeWithDesktop:mountPoint isDiskImage:YES];
  FSNPostVolumeChange(@"GWFileSystemDidChangeNotification", @"MountOperation", mountPoint, NO);
}

/* performSelectorOnMainThread: target for the hop above - performSelector
 * only carries a single object argument, so the two real arguments travel
 * boxed in a dictionary. */
- (void)_registerVolumeWithDesktopArgs:(NSDictionary *)args
{
  [self registerVolumeWithDesktop:[args objectForKey:@"mountPoint"]
                       isDiskImage:[[args objectForKey:@"isDiskImage"] boolValue]];
}

/* Try to mount a DMG with one specific tool. Returns the mount point on
 * success, or nil (leaving *errorOut describing the failure). A per-tool
 * failure is recorded here so the caller can fall back to another tool and
 * only surface an alert once every candidate has failed. */
/* Stops a mount tool that did not attach, or attached something that
 * failed verification, and frees its mount point for the next attempt. */
- (void)abandonMountTask:(NSTask *)task atMountPoint:(NSString *)mountPoint
{
  if ([task isRunning]) {
    [task terminate];
    sleep(1);
    if ([task isRunning]) {
      kill([task processIdentifier], SIGKILL);
    }
  }
  [fm removeItemAtPath:mountPoint error:nil];
}

/* Runs a FUSE mount tool on an image and waits up to three seconds for the
 * mount to appear. darling-dmg may report success on its output before the
 * mount table shows it. Returns the mount point once it is verified and
 * recorded, or nil with the reason in errorOut. */
- (NSString *)mountImage:(NSString *)imagePath
            withToolPath:(NSString *)toolPath
              mountPoint:(NSString *)mountPoint
                   error:(NSString **)errorOut
{
  NSTask *task = [[[NSTask alloc] init] autorelease];
  NSPipe *outPipe = [NSPipe pipe];
  NSPipe *errPipe = [NSPipe pipe];
  NSString *verifyError = nil;
  int waitCount = 0;
  int taskPid;

  [task setLaunchPath:toolPath];
  [task setArguments:@[imagePath, mountPoint]];
  [task setStandardOutput:outPipe];
  [task setStandardError:errPipe];

  @try {
    [task launch];
  }
  @catch (NSException *exception) {
    [fm removeItemAtPath:mountPoint error:nil];
    *errorOut = [exception reason];
    return nil;
  }

  while (waitCount < 30 && ![self isMountPointActive:mountPoint]) {
    usleep(100000);
    waitCount++;
  }

  taskPid = [task processIdentifier];

  if (![self isMountPointActive:mountPoint]) {
    NSData *outData = [[outPipe fileHandleForReading] availableData];
    NSData *errData = [[errPipe fileHandleForReading] availableData];
    NSString *output = [[NSString stringWithFormat:@"%@ %@",
      [[[NSString alloc] initWithData:outData encoding:NSUTF8StringEncoding] autorelease],
      [[[NSString alloc] initWithData:errData encoding:NSUTF8StringEncoding] autorelease]]
      stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];

    if (![output containsString:@"Everything looks OK, disk mounted"]
        && ![self isMountPointActive:mountPoint]) {
      [self abandonMountTask:task atMountPoint:mountPoint];
      *errorOut = output;
      return nil;
    }
  }

  if (![self verifyMountPoint:mountPoint pid:taskPid error:&verifyError]) {
    [self abandonMountTask:task atMountPoint:mountPoint];
    *errorOut = verifyError;
    return nil;
  }

  [self recordMount:mountPoint pid:taskPid forImage:imagePath];
  [self announceDiskImageMountedAt:mountPoint];

  return mountPoint;
}

- (NSString *)mountDMGFile:(NSString *)dmgPath
{
  NSString *existingMount = [self activeExistingMountForImage:dmgPath];
  if (existingMount) {
    return existingMount;
  }

  if (![fm fileExistsAtPath:dmgPath]) {
    [self showErrorAlert:[NSString stringWithFormat:@"DMG file not found: %@", dmgPath]];
    return nil;
  }

  /* Collect every DMG-capable tool that is available. darling-dmg handles
   * HFS+/HFSX; apfs-fuse is the fallback for APFS images. We only give up
   * (with a single combined alert) once both have failed or neither exists. */
  NSMutableArray *toolPaths = [NSMutableArray array];
  NSString *darlingDmgPath = GWPathOfTool(@"darling-dmg");
  if (darlingDmgPath) {
    [toolPaths addObject:darlingDmgPath];
  }
  NSString *apfsFusePath = GWPathOfTool(@"apfs-fuse");
  if (apfsFusePath) {
    [toolPaths addObject:apfsFusePath];
  }

  if ([toolPaths count] == 0) {
    [self showNoDmgToolInstalledAlert];
    return nil;
  }

  NSString *mountPoint = nil;
  NSMutableArray *failures = [NSMutableArray array];

  for (NSString *toolPath in toolPaths) {
    mountPoint = [self createMountPointForImage:dmgPath fallbackName:@"DiskImage"];
    if (!mountPoint) {
      [self showErrorAlert:@"Failed to create mount point"];
      return nil;
    }


    NSString *toolError = nil;
    NSString *result = [self mountImage:dmgPath
                           withToolPath:toolPath
                             mountPoint:mountPoint
                                  error:&toolError];
    if (result) {
      return result;
    }

    NSString *toolName = [toolPath lastPathComponent];
    [failures addObject:[NSString stringWithFormat:@"%@: %@", toolName, (toolError ? toolError : @"unknown error")]];
  }

  [self showErrorAlert:[NSString stringWithFormat:@"Failed to mount DMG with all available tools:\n%@",
                        [failures componentsJoinedByString:@"\n"]]];
  return nil;
}

- (NSString *)mountISOFile:(NSString *)isoPath
{
  return [self mountFuseImage:isoPath withTool:@"fuseiso" failure:@"Failed to mount ISO"];
}

- (NSString *)mountFuseisoImage:(NSString *)imagePath
{
  NSString *extension = [[imagePath pathExtension] lowercaseString];

  if ([extension isEqualToString:@"iso"]) {
    return [self mountISOFile:imagePath];
  }

  if ([extension isEqualToString:@"squashfs"] || [extension isEqualToString:@"sqsh"]
      || [extension isEqualToString:@"sfs"]) {
    return [self mountFuseImage:imagePath withTool:@"squashfuse" failure:@"Failed to mount"];
  }

  return [self mountFuseImage:imagePath withTool:@"fuseiso" failure:@"Failed to mount"];
}

/* Mounts an image with the one tool that reads its format, reporting any
 * failure in an alert that starts with failure. */
- (NSString *)mountFuseImage:(NSString *)imagePath
                    withTool:(NSString *)tool
                     failure:(NSString *)failure
{
  NSString *existingMount = [self activeExistingMountForImage:imagePath];
  NSString *toolPath;
  NSString *mountPoint;
  NSString *error = nil;

  if (existingMount) {
    return existingMount;
  }

  if (![fm fileExistsAtPath:imagePath]) {
    [self showErrorAlert:[NSString stringWithFormat:@"Image file not found: %@", imagePath]];
    return nil;
  }

  toolPath = GWPathOfTool(tool);
  if (toolPath == nil) {
    if ([tool isEqualToString:@"fuseiso"]) {
      [self showFuseisoNotInstalledAlert];
    } else {
      [self showErrorAlert:[NSString stringWithFormat:
        @"%@ is not installed.\n\nInstall it with:\n  apt install %@", tool, tool]];
    }
    return nil;
  }

  mountPoint = [self createMountPointForImage:imagePath fallbackName:@"ISOImage"];
  if (!mountPoint) {
    [self showErrorAlert:@"Failed to create mount point"];
    return nil;
  }

  if (![self mountImage:imagePath withToolPath:toolPath mountPoint:mountPoint error:&error]) {
    [self showErrorAlert:[NSString stringWithFormat:@"%@:\n%@", failure, error]];
    return nil;
  }

  return mountPoint;
}

#pragma mark - Asynchronous mounting

/* The synchronous mount method for the disk image format path's extension
 * names, or NULL for a file that is no disk image. */
static SEL mountSelectorForImageFile(NSString *path)
{
  static NSSet *fuseImages = nil;
  NSString *ext = [[path pathExtension] lowercaseString];

  if (fuseImages == nil) {
    fuseImages = [[NSSet alloc] initWithObjects:@"iso", @"bin", @"nrg", @"img", @"mdf",
                                                @"squashfs", @"sqsh", @"sfs", nil];
  }
  if ([ext isEqualToString:@"dmg"]) {
    return @selector(mountDMGFile:);
  }
  if ([fuseImages containsObject:ext]) {
    return @selector(mountFuseisoImage:);
  }
  return NULL;
}

- (BOOL)isDiskImageFile:(NSString *)path
{
  return mountSelectorForImageFile(path) != NULL;
}

/* Background-thread body of -mountImageFile:onMainThread:selector:: it runs
 * the synchronous mount method unchanged (launching the helper tool and
 * waiting for -verifyMountPoint:pid:error: to confirm it, which alone can
 * take up to ~10s) - only the thread it runs on changes, so a caller on the
 * main thread (typically reacting to a double-click) is never blocked
 * waiting for a disk image or ISO to attach.  The half second after a
 * successful mount is the settle delay the caller used to sleep through
 * itself, now spent here, where it costs nothing.  The result is delivered
 * on the main thread via -_deliverAsyncMountResult:, since that is the
 * thread every AppKit-facing thing a caller does with it (opening a viewer)
 * has to run on. */
- (void)_asyncMountWorker:(NSDictionary *)info
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  SEL mount = mountSelectorForImageFile([info objectForKey:@"path"]);
  NSString *result = [self performSelector:mount withObject:[info objectForKey:@"path"]];

  if (result) {
    usleep(500000);
  }

  NSMutableDictionary *delivery = [NSMutableDictionary dictionaryWithDictionary:info];
  [delivery setObject:(result ? (id)result : (id)[NSNull null]) forKey:@"result"];
  [self performSelectorOnMainThread:@selector(_deliverAsyncMountResult:)
                          withObject:delivery
                       waitUntilDone:NO];
  [arp release];
}

/* performSelector only carries a single object argument, and SEL is not
 * an object, so the target selector travels as its string name. */
- (void)_deliverAsyncMountResult:(NSDictionary *)delivery
{
  id target = [delivery objectForKey:@"target"];
  SEL selector = NSSelectorFromString([delivery objectForKey:@"selector"]);
  id result = [delivery objectForKey:@"result"];

  if ([result isKindOfClass:[NSNull class]]) {
    result = nil;
  }
  if (target && selector && [target respondsToSelector:selector]) {
    [target performSelector:selector withObject:result];
  }
}

- (BOOL)mountImageFile:(NSString *)path onMainThread:(id)target selector:(SEL)selector
{
  NSDictionary *info;

  if ([self isDiskImageFile:path] == NO) {
    return NO;
  }
  info = [NSDictionary dictionaryWithObjectsAndKeys:
    path, @"path",
    target, @"target",
    NSStringFromSelector(selector), @"selector",
    nil];
  [NSThread detachNewThreadSelector:@selector(_asyncMountWorker:)
                            toTarget:self
                          withObject:info];
  return YES;
}

- (BOOL)unmountImageFile:(NSString *)imagePath
{
  NSString *mountPoint = [self mountPointForImageFile:imagePath];
  if (!mountPoint) {
    return NO;
  }
  return [self unmountPath:mountPoint];
}

- (BOOL)unmountPath:(NSString *)mountPath
{
  
  if (!mountPath) {
    return NO;
  }

  /* Find the tracked volume for cleanup - the dictionaries can now also be
   * written by an async mount finishing on a background thread, so take a
   * consistent snapshot instead of iterating live state. */
  NSString *foundKey = nil;
  NSNumber *pidNumber = nil;
  @synchronized(self) {
    for (NSString *key in [mountedVolumes allKeys]) {
      if ([[mountedVolumes objectForKey:key] isEqualToString:mountPath]) {
        foundKey = [[key copy] autorelease];
        break;
      }
    }
    if (foundKey) {
      pidNumber = [[[mountedVolumesPIDs objectForKey:foundKey] retain] autorelease];
    }
  }

  /* The FUSE process serving the image unmounts it when asked to end; it
   * is done once the mount table no longer lists it. Anything else is
   * unmounted with umount, through sudo where needed. */
  BOOL unmountSuccess = NO;
  if (pidNumber && kill([pidNumber intValue], SIGTERM) == 0) {
    unmountSuccess = [GWVolumeID waitUntilUnmounted:mountPath within:UnmountGrace];
  }
  if (!unmountSuccess) {
    unmountSuccess = [GWUnmountHelper unmountPath:mountPath eject:NO];
  }
  /* A busy volume is forced only after the person agreed to end the
   * processes that use it; anything else is left busy as before. */
  if (!unmountSuccess) {
    NSArray *holders = [self otherHoldersOfPath:mountPath];

    if ([holders count] > 0
        && [self confirmForceUnmountOfPath:mountPath holders:holders]) {
      [GWVolumeHolders quitProcesses:holders];
      unmountSuccess = [GWUnmountHelper unmountPath:mountPath
                                         devicePath:nil
                                              eject:NO
                                              force:YES
                                              error:NULL];
    }
  }

  if (unmountSuccess) {
    /* Clean up tracking data */
    @synchronized(self) {
      if (foundKey) {
        [mountedVolumes removeObjectForKey:foundKey];
        [mountedVolumesPIDs removeObjectForKey:foundKey];
      }
      [diskImageMountPoints removeObject:mountPath];
    }
    
    /* Clear FSNode/FSNodeRep state */
    @try {
      FSNode *vnode = [FSNode nodeWithPath:mountPath];
      if (vnode) {
        [vnode setMountPoint:NO];
      }
      [[FSNodeRep sharedInstance] removeVolumeAt:mountPath];
    } @catch (NSException *e) {
    }
    
    /* The mount point goes if it is empty: rmdir refuses anything else,
     * with no listing that a volume still mounted could hang. */
    BOOL directoryRemoved = (rmdir(GW_FSREP(mountPath)) == 0);
    
    /* Only remove desktop icon AFTER directory successfully removed */
    if (directoryRemoved) {
      
      /* Post NSWorkspaceDidUnmountNotification so other components can react */
      NSDictionary *unmountedInfo = @{ @"NSDevicePath": mountPath };
      [[NSNotificationCenter defaultCenter]
        postNotificationName:NSWorkspaceDidUnmountNotification
                      object:[NSWorkspace sharedWorkspace]
                    userInfo:unmountedInfo];
      
      FSNPostVolumeChange(@"GWFileSystemDidChangeNotification", @"UnmountOperation", mountPath, YES);
      
      id gworkspace = [Workspace gworkspace];
      if (gworkspace) {
        id desktopManager = [gworkspace desktopManager];
        if (desktopManager) {
          id desktopView = [desktopManager desktopView];
          if (desktopView && [desktopView respondsToSelector:@selector(workspaceDidUnmountVolumeAtPath:)]) {
            @try {
              [desktopView workspaceDidUnmountVolumeAtPath:mountPath];
            } @catch (NSException *e) {
            }
          }
        }
      }
    }
    
    if (directoryRemoved) {
      return YES;
    } else {
      return NO;
    }
  }
  
  return NO;
}

#pragma mark - AVFS Support

- (BOOL)isAvfsAvailable
{
  return [[AVFSMount sharedInstance] isAvfsAvailable];
}

- (BOOL)isAvfsSupportedFile:(NSString *)path
{
  if (!path || [path length] == 0) {
    return NO;
  }
  return [[AVFSMount sharedInstance] canHandleFile:path];
}

- (NSString *)openAvfsArchive:(NSString *)archivePath
{
  if (!archivePath || [archivePath length] == 0) {
    return nil;
  }
  
  /* Check if file exists */
  if (![fm fileExistsAtPath:archivePath]) {
    [self showErrorAlert:[NSString stringWithFormat:@"File not found: %@", archivePath]];
    return nil;
  }
  
  AVFSMount *avfs = [AVFSMount sharedInstance];
  
  /* Check if AVFS can handle this file type */
  if (![avfs canHandleFile:archivePath]) {
    return nil;
  }
  
  /* Check if AVFS is available */
  if (![avfs isAvfsAvailable]) {
    [avfs showAvfsNotInstalledAlert];
    return nil;
  }
  
  
  /* Get the virtual path for the archive */
  AVFSMountResult *result = [avfs virtualPathForFile:archivePath];
  
  if (!result.success) {
    [self showErrorAlert:[NSString stringWithFormat:@"Failed to open archive:\n%@", result.errorMessage]];
    return nil;
  }
  
  NSString *virtualPath = result.virtualPath;
  
  /* Track this virtual path */
  @synchronized(self) {
    [avfsVirtualPaths addObject:virtualPath];
  }
  
  return virtualPath;
}

- (void)unmountAll
{
  NSArray *imagePaths = [[mountedVolumes allKeys] copy];
  for (NSString *imagePath in imagePaths) {
    [self unmountImageFile:imagePath];
  }
  [imagePaths release];
  
  /* Note: We don't stop AVFS daemon here as it may be used by other applications.
   * The daemon will be stopped when user logs out or explicitly unmounts ~/.avfs */
}

@end
