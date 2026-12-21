/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWVolumePictures.h"

NSString *const GWPictureDisc = @"CD";
NSString *const GWPictureNetwork = @"Network";
NSString *const GWPictureEject = @"Eject";

/* The names the kernels give optical drives: Linux sr and scd, the BSDs cd
 * and acd.  A digit must follow, so "/dev/cdrom-backup" is no drive. */
static BOOL IsOpticalDevice(NSString *device)
{
  for (NSString *prefix in @[ @"/dev/sr", @"/dev/scd", @"/dev/cd", @"/dev/acd" ]) {
    if ([device hasPrefix:prefix] && [device length] > [prefix length]) {
      unichar next = [device characterAtIndex:[prefix length]];
      if (next >= '0' && next <= '9') {
        return YES;
      }
    }
  }
  return NO;
}

NSString *GWVolumePictureName(GWVolumeKind kind, NSString *fileSystemType, NSString *device)
{
  if (kind == GWVolumeKindNetwork) {
    return GWPictureNetwork;
  }
  /* An image of a disc mounted through a FUSE program is a disc as well. */
  NSSet *discTypes = [NSSet setWithObjects:@"iso9660", @"cd9660", @"udf", @"fuse.fuseiso", nil];
  if ([discTypes containsObject:fileSystemType] || IsOpticalDevice(device)) {
    return GWPictureDisc;
  }
  return nil;
}

NSString *GWDockTrashPictureName(BOOL trashIsEmpty, BOOL carryingOnlyDisks)
{
  if (carryingOnlyDisks) {
    return GWPictureEject;
  }
  return trashIsEmpty ? @"common_RecyclerEmpty" : @"common_RecyclerFull";
}

NSImage *GWPictureInDirectory(NSString *name, NSString *directory)
{
  NSString *file =
      [[directory stringByAppendingPathComponent:name] stringByAppendingPathExtension:@"icns"];
  return [[NSFileManager defaultManager] fileExistsAtPath:file]
             ? [[NSImage alloc] initWithContentsOfFile:file]
             : nil;
}

NSImage *GWOwnPicture(NSString *name)
{
  /* Loaded once: the bundle does not change while the application runs. */
  static NSMutableDictionary *loaded;
  @synchronized(GWPictureEject) {
    if (loaded == nil) {
      loaded = [NSMutableDictionary dictionary];
    }
    NSImage *image = [loaded objectForKey:name];
    if (image == nil) {
      image = GWPictureInDirectory(name, [[NSBundle mainBundle] resourcePath]);
      if (image != nil) {
        [loaded setObject:image forKey:name];
      }
    }
    return image;
  }
}

BOOL GWPathIsNetworkPlace(NSString *path)
{
  return [path isEqualToString:[GWNetworkFolder defaultPath]];
}

NSImage *GWVolumePictureForPath(NSString *path)
{
  if (GWPathIsNetworkPlace(path)) {
    return [GWOwnPicture(GWPictureNetwork) copy];
  }
  static NSArray *volumes;
  static NSDate *read;
  static GWVolumes *source;
  NSImage *image = nil;
  @synchronized(GWPictureEject) {
    if (volumes == nil || [read timeIntervalSinceNow] < -1.0) {
      source = source ?: [GWVolumes systemVolumes];
      volumes = [source currentVolumes];
      read = [NSDate date];
    }
    for (GWVolume *volume in volumes) {
      if ([[volume mountPoint] isEqualToString:path]) {
        NSString *name =
            GWVolumePictureName([volume kind], [volume fileSystemType], [volume device]);
        image = name != nil ? GWOwnPicture(name) : nil;
        break;
      }
    }
  }
  /* A copy: a caller sets the size, and the picture is shared. */
  return [image copy];
}
