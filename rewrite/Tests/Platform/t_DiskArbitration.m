/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Disk Arbitration call shape (S-PLAT-605) over fixture mount tables
 * and a recording runner: nothing is mounted or unmounted. */

#import "DADisk.h"
#import "Testing.h"
#import <AppKit/NSApplication.h>

static NSString *const Table = @"/dev/nvme0n1p2 / ext4 rw 0 0\n"
                                "/dev/sdb1 /media/ada/USB\\040STICK vfat rw,nosuid 0 0\n"
                                "/dev/sdb2 /media/ada/DATA ext4 rw 0 0\n";

static NSMutableArray *commands;
static NSMutableArray *appeared;
static NSMutableArray *finished; /* @[status, string] per completion, status 0 for none */
static BOOL refuse;

static GWVolumes *Fixture(void)
{
  GWVolumeClassifier *classifier = [[[GWVolumeClassifier alloc] initWithSystem:GWSystemLinux
                                                                          user:@"ada"
                                                              labelDirectories:@[]] autorelease];
  GWVolumes *volumes = [[[GWVolumes alloc] initWithSystem:GWSystemLinux
                                               classifier:classifier] autorelease];
  [classifier setDeviceOfPath:^long long(NSString *path) {
    return (long long)[path hash];
  }];
  [volumes setTableReader:^NSArray * {
    return [GWMountEntry entriesFromTable:Table];
  }];
  [volumes setRunner:[[^int(NSString *tool, NSArray *arguments, NSString **output) {
             [commands addObject:[tool lastPathComponent]];
             if (output != NULL) {
               *output = @"";
             }
             return 0;
           } copy] autorelease]];
  [volumes setToolLocator:^NSString *(NSString *name) {
    return [@"/usr/sbin" stringByAppendingPathComponent:name];
  }];
  return volumes;
}

static void Appeared(DADiskRef disk, void *context)
{
  [appeared addObject:[(NSDictionary *)DADiskCopyDescription(disk)
                          objectForKey:kDADiskDescriptionVolumeNameKey]];
}

static DADissenterRef Approval(DADiskRef disk, void *context)
{
  return refuse ? DADissenterCreate(NULL, kDAReturnBusy, @"in use") : NULL;
}

static void Done(DADiskRef disk, DADissenterRef dissenter, void *context)
{
  [finished addObject:dissenter == NULL ? @[ @0, @"" ] : @[
    @(DADissenterGetStatus(dissenter)), DADissenterGetStatusString(dissenter) ?: @""
  ]];
}

static void Spin(void)
{
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
}

static NSDictionary *Description(DASessionRef session, const char *name)
{
  DADiskRef disk = DADiskCreateFromBSDName(NULL, session, name);
  NSDictionary *info =
      disk != NULL ? [[(NSDictionary *)DADiskCopyDescription(disk) retain] autorelease] : nil;
  if (disk != NULL) {
    DARelease(disk);
  }
  return info;
}

int main(void)
{
  @autoreleasepool {
    commands = [[NSMutableArray alloc] init];
    appeared = [[NSMutableArray alloc] init];
    finished = [[NSMutableArray alloc] init];

    START_SET("descriptions (S-PLAT-605)")
    DASessionRef session = DASessionCreateWithVolumes(NULL, Fixture());
    NSDictionary *info = Description(session, "sdb1");
    PASS([[info objectForKey:kDADiskDescriptionVolumeNameKey] isEqual:@"USB STICK"] &&
             [[info objectForKey:kDADiskDescriptionVolumeKindKey] isEqual:@"vfat"] &&
             [[[info objectForKey:kDADiskDescriptionVolumePathKey] path]
                 isEqual:@"/media/ada/USB STICK"] &&
             [[info objectForKey:kDADiskDescriptionMediaBSDNameKey] isEqual:@"sdb1"],
         "a partition is described by name, kind, path and BSD name");
    PASS([[info objectForKey:kDADiskDescriptionMediaRemovableKey] boolValue] &&
             [[info objectForKey:kDADiskDescriptionMediaEjectableKey] boolValue] &&
             ![[info objectForKey:kDADiskDescriptionMediaWholeKey] boolValue] &&
             ![[info objectForKey:kDADiskDescriptionDeviceInternalKey] boolValue],
         "removable, ejectable, not whole, not internal");
    info = Description(session, "sdb");
    PASS([[info objectForKey:kDADiskDescriptionMediaWholeKey] boolValue] &&
             [info objectForKey:kDADiskDescriptionVolumeNameKey] == nil,
         "the whole disk has no volume keys");
    info = Description(session, "nvme0n1p2");
    PASS(![[info objectForKey:kDADiskDescriptionMediaRemovableKey] boolValue] &&
             [[info objectForKey:kDADiskDescriptionDeviceInternalKey] boolValue],
         "the system disk is internal");
    {
      DADiskRef disk = DADiskCreateFromBSDName(NULL, session, "sdb2");
      PASS(strcmp(DADiskGetBSDName(disk), "sdb2") == 0, "the BSD name is read back");
      DARelease(disk);
      disk = DADiskCreateFromVolumePath(NULL, session,
                                        [NSURL fileURLWithPath:@"/media/ada/DATA/sub/dir"]);
      PASS(disk != NULL && strcmp(DADiskGetBSDName(disk), "sdb2") == 0,
           "a path finds the disk that holds it");
      DARelease(disk);
    }
    DARelease(session);
    session = DASessionCreate(NULL);
    {
      /* The volume under the working directory: "/" itself is not always
       * a mount of its own (a container's root). */
      NSString *here = [[NSFileManager defaultManager] currentDirectoryPath];
      DADiskRef disk = DADiskCreateFromVolumePath(NULL, session, [NSURL fileURLWithPath:here]);
      NSDictionary *root = DADiskCopyDescription(disk);
      PASS([here hasPrefix:[[root objectForKey:kDADiskDescriptionVolumePathKey] path]] &&
               [[root objectForKey:kDADiskDescriptionVolumeNameKey] length] > 0 &&
               [[root objectForKey:kDADiskDescriptionVolumeKindKey] length] > 0 &&
               ![[root objectForKey:kDADiskDescriptionMediaRemovableKey] boolValue],
           "the real volume of a path is described");
      DARelease(disk);
    }
    DARelease(session);
    END_SET("descriptions (S-PLAT-605)")

    START_SET("appeared callbacks (S-PLAT-605)")
    DASessionRef session = DASessionCreateWithVolumes(NULL, Fixture());
    NSRunLoop *loop = [NSRunLoop currentRunLoop];
    DARegisterDiskAppearedCallback(session, NULL, Appeared, NULL);
    Spin();
    PASS([appeared count] == 0, "nothing is delivered before scheduling");
    DASessionScheduleWithRunLoop(session, loop, kCFRunLoopDefaultMode);
    PASS([appeared count] == 0, "delivery is on the run loop, not inside the call");
    Spin();
    PASS([appeared count] == 3 && [appeared containsObject:@"USB STICK"],
         "every current mount appears after scheduling");
    [appeared removeAllObjects];
    DARegisterDiskAppearedCallback(
        session, [NSDictionary dictionaryWithObject:@"ext4" forKey:kDADiskDescriptionVolumeKindKey],
        Appeared, (void *)1);
    Spin();
    PASS([appeared count] == 2, "a later registration hears the current disks, filtered by match");
    DAUnregisterCallback(session, (void *)Appeared, NULL);
    DAUnregisterCallback(session, (void *)Appeared, (void *)1);
    DASessionUnscheduleFromRunLoop(session, loop, kCFRunLoopDefaultMode);
    DARelease(session);
    END_SET("appeared callbacks (S-PLAT-605)")

    START_SET("unmount approval and eject (S-PLAT-605)")
    DASessionRef session = DASessionCreateWithVolumes(NULL, Fixture());
    NSRunLoop *loop = [NSRunLoop currentRunLoop];
    DADiskRef disk = DADiskCreateFromBSDName(NULL, session, "sdb1");
    DADiskRef whole = DADiskCreateFromBSDName(NULL, session, "sdb");
    DADissenterRef dissenter = DADissenterCreate(NULL, kDAReturnNotFound, @"gone");

    PASS(DADissenterGetStatus(dissenter) == kDAReturnNotFound &&
             [DADissenterGetStatusString(dissenter) isEqual:@"gone"],
         "a dissenter keeps its status and string");
    DARelease(dissenter);
    DASessionScheduleWithRunLoop(session, loop, kCFRunLoopDefaultMode);
    DARegisterDiskUnmountApprovalCallback(session, NULL, Approval, NULL);
    DARegisterDiskEjectApprovalCallback(session, NULL, Approval, NULL);
    refuse = YES;
    DADiskUnmount(disk, kDADiskUnmountOptionDefault, Done, NULL);
    Spin();
    PASS([finished count] == 1 &&
             [[[finished lastObject] objectAtIndex:0] intValue] == kDAReturnBusy &&
             [[[finished lastObject] objectAtIndex:1] isEqual:@"in use"] && [commands count] == 0,
         "a refusing approval gives a dissenter and unmounts nothing");
    DADiskEject(disk, kDADiskEjectOptionDefault, Done, NULL);
    DADiskUnmount(whole, kDADiskUnmountOptionWholeDisk, Done, NULL);
    Spin();
    PASS([finished count] == 3 && [commands count] == 0,
         "eject and whole-disk unmount are refused too");
    refuse = NO;
    [finished removeAllObjects];
    DADiskUnmount(whole, kDADiskUnmountOptionDefault, Done, NULL);
    Spin();
    PASS([[[finished lastObject] objectAtIndex:0] intValue] == kDAReturnNotMounted &&
             [commands count] == 0,
         "a disk with nothing mounted is not mounted");
    DADiskUnmount(whole, kDADiskUnmountOptionWholeDisk | kDADiskUnmountOptionForce, Done, NULL);
    Spin();
    PASS([[[finished lastObject] objectAtIndex:0] intValue] == 0 && [commands count] == 2,
         "when all approve, the whole disk is unmounted, volume by volume");
    [commands removeAllObjects];
    DADiskUnmount(disk, kDADiskUnmountOptionDefault, Done, NULL);
    DADiskMount(disk, nil, kDADiskMountOptionDefault, Done, NULL);
    Spin();
    PASS([[[finished lastObject] objectAtIndex:0] intValue] == kDAReturnBusy &&
             [commands count] == 1,
         "an approved unmount runs the tool; mounting a mounted disk is busy");
    [finished removeAllObjects];
    DAUnregisterCallback(session, (void *)Approval, NULL);
    [commands removeAllObjects];
    DADiskEject(disk, kDADiskEjectOptionDefault, Done, NULL);
    Spin();
    PASS([finished count] == 1 && [[[finished lastObject] objectAtIndex:0] intValue] == 0 &&
             [commands count] > 0,
         "without approvals the eject goes through");
    DARelease(disk);
    DARelease(whole);
    DASessionUnscheduleFromRunLoop(session, loop, kCFRunLoopDefaultMode);
    DARelease(session);
    END_SET("unmount approval and eject (S-PLAT-605)")

    START_SET("parameter errors (S-PLAT-605)")
    DASessionRef session = DASessionCreateWithVolumes(NULL, Fixture());
    PASS(DADiskCreateFromBSDName(NULL, session, NULL) == NULL &&
             DADiskCreateFromBSDName(NULL, session, "") == NULL &&
             DADiskCreateFromBSDName(NULL, session, "../sdb1") == NULL &&
             DADiskCreateFromBSDName(NULL, session, "nosuchdisk9") == NULL,
         "bad or unknown BSD names give no disk");
    PASS(DADiskCreateFromVolumePath(NULL, session, [NSURL URLWithString:@"http://example.org/"]) ==
             NULL,
         "a URL that is not a file gives no disk");
    PASS(DADiskGetBSDName(NULL) == NULL, "no disk has no name");
    DARelease(session);
    END_SET("parameter errors (S-PLAT-605)")
  }
  return 0;
}
