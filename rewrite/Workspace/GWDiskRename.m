/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDiskRename.h"
#import "GWLocalization.h"
#import <AppKit/AppKit.h>
#import <GWPlatform/GWPlatform.h>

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
@property (nonatomic) BOOL renamed;
@property (nonatomic, copy) void (^done)(NSString *error);
@end

@implementation GWDiskRenameJob

- (void)run
{
  @autoreleasepool {
    NSString *error = nil;
    GWVolumes *volumes = SharedVolumes();
    BOOL renamed;
    @synchronized(volumes) {
      renamed = [volumes renameVolume:self.volume to:self.name error:&error];
    }
    self.renamed = renamed;
    self.error =
        renamed ? nil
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
  if (self.renamed) {
    [[NSNotificationCenter defaultCenter]
        postNotificationName:GWDiskDidRenameNotification
                      object:nil
                    userInfo:@{ @"path" : [self.volume mountPoint], @"name" : self.name }];
  }
  if (self.done != nil) {
    self.done(self.error);
  }
}

@end

void GWRenameDiskAtPath(NSString *path, NSString *name, void (^done)(NSString *error))
{
  GWVolume *volume = DiskAtPath(path);
  if (volume == nil) {
    if (done != nil) {
      done(GWLocalized(@"The disk could not be found.", @"alert"));
    }
    return;
  }
  GWDiskRenameJob *job = [[GWDiskRenameJob alloc] init];
  job.volume = volume;
  job.name = name;
  job.done = done;
  [NSThread detachNewThreadSelector:@selector(run) toTarget:job withObject:nil];
}
