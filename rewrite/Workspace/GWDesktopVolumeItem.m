/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDesktopVolumeItem.h"
#import "GWAlert.h"
#import "GWDiskRename.h"
#import "GWLocalization.h"
#import "GWVolumePictures.h"

@implementation GWDesktopVolumeItem {
  NSString *_mountPoint;
  NSString *_volumeName;
}

- (instancetype)initWithMountPoint:(NSString *)path name:(NSString *)name
{
  NSString *key = [@"volume:" stringByAppendingString:path];
  self = [super initWithFolder:[path stringByDeletingLastPathComponent]
                          name:[path lastPathComponent]
                          kind:GWItemKindFolder
                      identity:[GWItemIdentity identityWithName:key]];
  if (self != nil) {
    _mountPoint = [path copy];
    _volumeName = [name copy];
  }
  return self;
}

/* Asked when a rename would start, so a disk mounted read-only since or
 * the startup disk stays as it is, by the rules of the Info window. */
- (BOOL)nameLocked
{
  return !GWCanRenameDiskAtPath(_mountPoint);
}

- (void)renameTo:(NSString *)name
{
  if ([name length] == 0) {
    return;
  }
  /* The desktop shows the new name once the disk reports it. */
  GWRenameDiskAtPath(_mountPoint, name, ^(NSString *error) {
    if (error == nil) {
      return;
    }
    NSString *title = GWLocalized(@"The disk could not be renamed.", @"alert");
    GWShowAlert(title, [error isEqualToString:title] ? nil : error);
  });
}

- (NSString *)name
{
  return _volumeName;
}

- (NSString *)displayName
{
  return _volumeName;
}

- (NSString *)path
{
  return _mountPoint;
}

- (NSString *)kindDescription
{
  return GWLocalized(@"Volume", @"kind of a disk");
}

- (NSImage *)itemPicture
{
  /* (T-039) The system disk is a hard disk, not a computer (S-DESK-016);
   * so is every volume that is no disc and no share. */
  NSImage *picture = [_mountPoint isEqualToString:@"/"] ? GWThemeHardDiskPicture() : nil;
  /* A disc and a share wear the application's own pictures (S-DESK-050). */
  picture = picture ?: GWVolumePictureForPath(_mountPoint);
  return picture ?: [[NSWorkspace sharedWorkspace] iconForFile:_mountPoint];
}

@end
