/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* WorkspaceVolumes.m - mounting, unmounting, ejecting, formatting and
 * renaming volumes, and telling a deliberate unmount apart from a medium
 * that was pulled. */

#import <AppKit/AppKit.h>
#import "Workspace.h"
#import "FSNode.h"
#import "FSNodeRep.h"
#import "GWDesktopManager.h"
#import "GWDesktopView.h"
#import "GWVolumeNaming.h"
#import "GWUnmountHelper.h"
#import "VolumeManager.h"
#import "ISOWrite/DiskFormatOperation.h"
#import "ISOWrite/BlockDeviceInfo.h"
#import "ISOWrite/DeviceEraseConfirmation.h"
#import "Network/NetworkVolumeManager.h"

/* Paths the user unmounted through Workspace a moment ago; the desktop
 * asks, so it does not report them as removed unexpectedly. */
static NSMutableSet *recentUserUnmounts = nil;
static NSTimeInterval recentUserUnmountTimeout = 2.0;

@implementation Workspace (Volumes)

- (void)noteUserInitiatedUnmountAtPath:(NSString *)path
{
  if (!path) return;
  if (recentUserUnmounts == nil) {
    recentUserUnmounts = [[NSMutableSet alloc] init];
  }
  [recentUserUnmounts addObject: path];
  
  /* Also mark on the desktop view directly, providing redundancy.
   * Use the class method to ensure we always get the valid singleton. */
  id deskMgr = [GWDesktopManager desktopManager];
  id deskView = [deskMgr desktopView];
  if ([deskView respondsToSelector: @selector(workspaceWillUnmountVolumeAtPath:)]) {
    [deskView workspaceWillUnmountVolumeAtPath: path];
  }
  
  /* Schedule cleanup after timeout */
  [self performSelector: @selector(_cleanupRecentUnmount:)
             withObject: path
             afterDelay: recentUserUnmountTimeout];
}

- (void)workspaceWillUnmountFromCLI:(NSNotification *)notif
{
  NSDictionary *userInfo = [notif userInfo];
  if (!userInfo) return;
  
  NSString *path = [userInfo objectForKey: @"GWUnmountPath"];
  if (!path) return;
  
  [self noteUserInitiatedUnmountAtPath: path];
}

- (void)workspaceDidUnmountFromCLI:(NSNotification *)notif
{
  NSDictionary *userInfo = [notif userInfo];
  if (!userInfo) return;

  NSString *path = [userInfo objectForKey: @"GWUnmountPath"];
  if (!path) return;

  [self noteUserInitiatedUnmountAtPath: path];

  /* Remove the desktop icon and update volumes list */
  [[dtopManager desktopView] workspaceDidUnmountVolumeAtPath: path];

  /* Also clear FSNode mount state */
  @try {
    FSNode *vnode = [FSNode nodeWithPath: path];
    if (vnode) {
      [vnode setMountPoint: NO];
    }
    [[FSNodeRep sharedInstance] removeVolumeAt: path];
  } @catch (NSException *e) {
  }
}

- (BOOL)isRecentUserUnmount:(NSString *)path
{
  return [recentUserUnmounts containsObject: path];
}

- (void)_cleanupRecentUnmount:(NSString *)path
{
  [recentUserUnmounts removeObject: path];
}

- (BOOL)canRenameVolumeAtPath:(NSString *)path
{
  return [[GWVolumeNaming sharedNaming] canRenameVolumeAtPath:path];
}

- (BOOL)renameVolumeAtPath:(NSString *)path toName:(NSString *)name error:(NSString **)message
{
  return [[GWVolumeNaming sharedNaming] renameVolumeAtPath:path toName:name error:message];
}

+ (NSArray *)volumeMountRoots
{
  NSString *user = NSUserName();
  NSMutableArray *roots = [NSMutableArray arrayWithObjects:
                           @"/media",
                           @"/Volumes",
                           nil];
  if ([user length] > 0) {
    [roots addObject: [@"/run/media" stringByAppendingPathComponent: user]];
    [roots addObject: [@"/media" stringByAppendingPathComponent: user]];
  }
  return roots;
}

/* The one place a user's eject request is carried out, so every way of
 * asking for it refuses the root file system alike. */
- (void)ejectVolumeAtPath:(NSString *)path
{
  if ([self isRootFilesystem: path]) {
    NSRunAlertPanel(NSLocalizedString(@"Error", @""),
                    NSLocalizedString(@"You cannot eject the root filesystem", @""),
                    NSLocalizedString(@"OK", @""), nil, nil);
    return;
  }
  [self unmountVolumeAtPath: path];
}

- (void)ejectVolumesAmongNodes:(NSArray *)nodes
{
  NSUInteger i;

  for (i = 0; i < [nodes count]; i++) {
    FSNode *node = [nodes objectAtIndex: i];

    if ([node isMountPoint]) {
      [self ejectVolumeAtPath: [node path]];
    }
  }
}

- (NSArray *)pathsLeftAfterEjectingVolumesInPaths:(NSArray *)paths
{
  NSArray *vpaths = [ws mountedLocalVolumePaths];
  NSMutableArray *others = [NSMutableArray arrayWithCapacity: [paths count]];
  NSUInteger i;

  for (i = 0; i < [paths count]; i++) {
    NSString *path = [paths objectAtIndex: i];

    if ([vpaths containsObject: path]) {
      [self ejectVolumeAtPath: path];
    } else {
      [others addObject: path];
    }
  }
  return others;
}

- (BOOL)unmountVolumeAtPath:(NSString *)path
{
  if (!path) {
    return NO;
  }
  

  /* Record this as a user-initiated unmount BEFORE doing anything else.
   * This is the authoritative record that showMountedVolumes checks to
   * suppress the "Volume Removed Unexpectedly" dialog.
   * Multiple covering mechanisms (expectedUnmountPaths in GWDesktopView,
   * NSWorkspaceWillUnmountNotification) also exist, but this direct
   * tracking is the guaranteed fallback that works on all platforms. */
  [self noteUserInitiatedUnmountAtPath: path];
  {
    id deskMgr = [GWDesktopManager desktopManager];
    id deskView = [deskMgr desktopView];
    if ([deskView respondsToSelector: @selector(workspaceWillUnmountVolumeAtPath:)]) {
      [deskView workspaceWillUnmountVolumeAtPath: path];
    }
  }
  
  // Check if this is a disk image mount managed by VolumeManager
  BOOL isDiskImageVolume = NO;
  id volumeManager = nil;
  
  Class VolumeManagerClass = NSClassFromString(@"VolumeManager");
  if (VolumeManagerClass) {
    if ([VolumeManagerClass respondsToSelector:@selector(isDiskImageMount:)]) {
      isDiskImageVolume = [VolumeManagerClass isDiskImageMount:path];
      if (isDiskImageVolume) {
        volumeManager = [VolumeManagerClass sharedManager];
      }
    }
  }
  
  if (isDiskImageVolume && volumeManager) {
    return [volumeManager unmountPath: path];
  }
  
  // Check if this is a network volume managed by NetworkVolumeManager
  id networkVolumeManager = nil;
  
  Class NetworkVolumeManagerClass = NSClassFromString(@"NetworkVolumeManager");
  if (NetworkVolumeManagerClass) {
    networkVolumeManager = [NetworkVolumeManagerClass sharedManager];
    if (networkVolumeManager && [networkVolumeManager respondsToSelector:@selector(unmountPath:)]) {
      NSSet *netPaths = [networkVolumeManager allMountedPaths];
      if ([netPaths containsObject: path]) {
        return [networkVolumeManager unmountPath: path];
      }
    }
  }
  
  // Use standard system unmount+eject for regular volumes (drag to trash)
  NSString *error = nil;
  BOOL result = [GWUnmountHelper unmountPath:path devicePath:nil eject:YES error:&error];

  /* A volume in use is forced only once the person agreed: what the open
     files still hold is lost. */
  if (!result) {
    NSString *title = NSLocalizedString(@"The volume could not be ejected.", @"");
    NSString *name = [[NSFileManager defaultManager] displayNameAtPath:path];

    if (NSRunAlertPanel(title,
                        NSLocalizedString(@"\"%@\" may be in use: %@\n\nForce Eject closes what is "
                                          @"still open on it, and unsaved changes are lost.", @""),
                        NSLocalizedString(@"Cancel", @""),
                        NSLocalizedString(@"Force Eject", @""),
                        nil,
                        name,
                        error)
        == NSAlertAlternateReturn) {
      result = [GWUnmountHelper unmountPath:path devicePath:nil eject:YES force:YES error:&error];
      if (!result) {
        NSRunAlertPanel(title, @"%@", NSLocalizedString(@"OK", @""), nil, nil, error);
      }
    }
  }
  
  [dtopManager unlockVolumeAtPath: path];
  return result;
}

- (void)formatSelectedMountPoints:(id)sender
{
  id representedObject = nil;
  NSArray *mountPoints = nil;

  if (sender && [sender respondsToSelector:@selector(representedObject)]) {
    representedObject = [sender representedObject];
  }

  if ([representedObject isKindOfClass:[NSArray class]]) {
    mountPoints = representedObject;
  } else if ([selectedPaths count] > 0) {
    mountPoints = selectedPaths;
  }

  if (!mountPoints || [mountPoints count] == 0) {
    return;
  }

  for (NSString *mountPoint in mountPoints) {
    if ([self isRootFilesystem:mountPoint]) {
      NSRunAlertPanel(NSLocalizedString(@"Error", @""),
                      NSLocalizedString(@"You cannot format the root filesystem.", @""),
                      NSLocalizedString(@"OK", @""),
                      nil,
                      nil);
      continue;
    }

    NSString *resolveError = nil;
    BlockDeviceInfo *info = [DiskFormatOperation deviceInfoForMountPoint:mountPoint error:&resolveError];
    if (!info || !info.isValid) {
      NSString *errText = resolveError;
      if (!errText || [errText length] == 0) {
        errText = NSLocalizedString(@"Cannot determine device information for the selected mount point.", @"");
      }
      NSRunAlertPanel(NSLocalizedString(@"Format Failed", @""),
                      @"%@",
                      NSLocalizedString(@"OK", @""),
                      nil,
                      nil,
                      errText);
      continue;
    }

    NSString *safetyError = [info safetyCheckForWriting];
    if (safetyError) {
      NSRunAlertPanel(NSLocalizedString(@"Format Failed", @""),
                      @"%@",
                      NSLocalizedString(@"OK", @""),
                      nil,
                      nil,
                      safetyError);
      continue;
    }

    DeviceEraseConfirmation *confirmation = [DeviceEraseConfirmation confirmationForDiskFormatWithMountPoint:mountPoint
                                                                                                   deviceInfo:info];
    NSInteger result = [confirmation runModal];
    if (result != NSModalResponseOK) {
      continue;
    }

    [DiskFormatOperation formatMountPoint:mountPoint];
  }
}

@end
