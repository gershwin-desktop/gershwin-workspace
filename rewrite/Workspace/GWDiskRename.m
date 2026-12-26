/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDiskRename.h"
#import "GWAlert.h"
#import "GWLocalization.h"
#import <AppKit/AppKit.h>
#import <GWPlatform/GWFileSystemTools.h>
#import <GWPlatform/GWPlatform.h>

NSString *const GWDiskWillRenameNotification = @"GWDiskWillRenameNotification";
NSString *const GWDiskDidRenameNotification = @"GWDiskDidRenameNotification";

static GWVolumes *SharedVolumes(void)
{
  static GWVolumes *volumes;
  if (volumes == nil) {
    volumes = [GWVolumes systemVolumes];
    /* The helper ships inside the application bundle, like gwimagewrite. */
    volumes.renameHelperPath = [[NSBundle mainBundle] pathForResource:@"gwvolumelabel" ofType:nil];
  }
  return volumes;
}

static GWVolume *DiskAtPath(NSString *path)
{
  NSString *standard = [path stringByStandardizingPath];
  GWVolume *volume = [SharedVolumes() volumeAtPath:standard];
  return [[volume mountPoint] isEqualToString:standard] ? volume : nil;
}

NSString *GWDiskNameAtPath(NSString *path)
{
  return [DiskAtPath(path) name];
}

BOOL GWCanRenameDiskAtPath(NSString *path)
{
  GWVolume *volume = DiskAtPath(path);
  return volume != nil && [SharedVolumes() canRenameVolume:volume];
}

/* Carries one rename to the worker thread and its answer back. */
@interface GWDiskRenameJob : NSObject
@property (nonatomic, strong) GWVolume *volume;
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *error;
@property (nonatomic, copy) NSString *mountPoint;
@property (nonatomic, copy) void (^done)(NSString *error);
@end

@implementation GWDiskRenameJob

- (void)run
{
  @autoreleasepool {
    NSString *error = nil;
    GWVolumes *volumes = SharedVolumes();
    @synchronized(volumes) {
      self.mountPoint = [volumes renameVolume:self.volume to:self.name error:&error];
    }
    self.error =
        self.mountPoint != nil
            ? nil
            : ([error length] > 0 ? error
                                  : GWLocalized(@"The disk could not be renamed.", @"alert"));
    [self performSelectorOnMainThread:@selector(finish)
                           withObject:nil
                        waitUntilDone:NO
                                modes:@[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode ]];
  }
}

- (void)finish
{
  NSDictionary *info = self.mountPoint != nil
                           ? @{
                               @"path" : [self.volume mountPoint],
                               @"name" : self.name,
                               @"newPath" : self.mountPoint
                             }
                           : @{ @"path" : [self.volume mountPoint], @"error" : self.error };
  [[NSNotificationCenter defaultCenter] postNotificationName:GWDiskDidRenameNotification
                                                      object:nil
                                                    userInfo:info];
  if (self.done != nil) {
    self.done(self.error);
  }
}

@end

/* A name the disk's format does not take as it is: the user sees what it
 * becomes and may keep the old name instead. */
static BOOL AcceptLabel(NSString *name, NSString *label, GWVolume *volume)
{
  const GWFileSystemTool *tool =
      GWFileSystemToolFor([[volume fileSystemType] UTF8String], GWFileSystemThisSystem());
  NSString *rule;

  if ([label
          isEqual:[name stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]]) {
    return YES;
  }
  if (tool != NULL && tool->labelText == GWLabelFATText) {
    rule = GWLocalized(@"Names of disks in this format are in capitals, without accents.",
                       @"disk rename rule");
  }
  else if (tool != NULL && tool->labelText == GWLabelPortableText) {
    rule = GWLocalized(@"Names of disks in this format hold only letters, digits, - _ and dots.",
                       @"disk rename rule");
  }
  else {
    rule = GWLocalized(@"Disks in this format take shorter names.", @"disk rename rule");
  }
  rule = [NSString stringWithFormat:GWLocalized(@"%@ Other computers show the new name too.",
                                                @"disk rename question"),
                                    rule];
  return GWRunAlert([NSString stringWithFormat:GWLocalized(@"Rename the disk to \"%@\"?",
                                                           @"disk rename question"),
                                               label],
                    rule, @[ GWLocalized(@"Rename", @"button"), GWLocalized(@"Cancel", @"button") ],
                    1) == 0;
}

void GWRenameDiskAtPath(NSString *path, NSString *name, void (^done)(NSString *error))
{
  GWVolume *volume = DiskAtPath(path);
  NSString *label = GWVolumeLabelForName(name, [volume fileSystemType], GWCurrentSystem());
  GWDiskRenameJob *job;

  if (volume == nil || label == nil) {
    if (done != nil) {
      done(volume == nil
               ? GWLocalized(@"The disk could not be found.", @"alert")
               : GWLocalized(@"This name cannot be used for this disk.", @"disk rename refusal"));
    }
    return;
  }
  if (!AcceptLabel(name, label, volume)) {
    if (done != nil) {
      done(nil);
    }
    return;
  }
  [[NSNotificationCenter defaultCenter] postNotificationName:GWDiskWillRenameNotification
                                                      object:nil
                                                    userInfo:@{ @"path" : [volume mountPoint] }];
  job = [[GWDiskRenameJob alloc] init];
  job.volume = volume;
  job.name = label;
  job.done = done;
  [NSThread detachNewThreadSelector:@selector(run) toTarget:job withObject:nil];
}
