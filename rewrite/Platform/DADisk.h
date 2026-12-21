/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Disk Arbitration call shape in the documented names (S-PLAT-605), a
 * thin layer over the volume pipeline of GWVolumes.h: disks are the mounted
 * volumes, mounting and unmounting go through its unmount routes.  Callbacks
 * run on the scheduled run loop only (never a dispatch queue); a session
 * is used from the thread that created it.  The types are the classes
 * behind them, so DARelease takes the place of CFRelease. */

#ifndef GW_DADISK_H
#define GW_DADISK_H

#import "GWVolumes.h"
#import <GWCoreServices/GWCFTypes.h>

typedef struct __DASession *DASessionRef;
typedef struct __DADisk *DADiskRef;
typedef struct __DADissenter *DADissenterRef;
typedef int32_t DAReturn;

#define kDAReturnSuccess ((DAReturn)0)
#define kDAReturnError ((DAReturn)0xF8DA0001)
#define kDAReturnBusy ((DAReturn)0xF8DA0002)
#define kDAReturnBadArgument ((DAReturn)0xF8DA0003)
#define kDAReturnExclusiveAccess ((DAReturn)0xF8DA0004)
#define kDAReturnNoResources ((DAReturn)0xF8DA0005)
#define kDAReturnNotFound ((DAReturn)0xF8DA0006)
#define kDAReturnNotMounted ((DAReturn)0xF8DA0007)
#define kDAReturnNotPermitted ((DAReturn)0xF8DA0008)
#define kDAReturnNotPrivileged ((DAReturn)0xF8DA0009)
#define kDAReturnNotReady ((DAReturn)0xF8DA000A)
#define kDAReturnNotWritable ((DAReturn)0xF8DA000B)
#define kDAReturnUnsupported ((DAReturn)0xF8DA000C)

enum { kDADiskMountOptionDefault = 0, kDADiskMountOptionWholeDisk = 1 };
enum {
  kDADiskUnmountOptionDefault = 0,
  kDADiskUnmountOptionForce = 0x80000,
  kDADiskUnmountOptionWholeDisk = 1
};
enum { kDADiskEjectOptionDefault = 0 };

/* Description keys.  The volume path is an NSURL; absent keys are left out
 * (a disk that is not mounted has no name or path, a network volume has no
 * BSD name or model). */
extern CFStringRef const kDADiskDescriptionVolumeNameKey;
extern CFStringRef const kDADiskDescriptionVolumePathKey;
extern CFStringRef const kDADiskDescriptionVolumeKindKey; /* the file system type */
extern CFStringRef const kDADiskDescriptionMediaBSDNameKey;
extern CFStringRef const kDADiskDescriptionMediaRemovableKey;
extern CFStringRef const kDADiskDescriptionMediaEjectableKey;
extern CFStringRef const kDADiskDescriptionMediaWholeKey;
extern CFStringRef const kDADiskDescriptionDeviceModelKey;
extern CFStringRef const kDADiskDescriptionDeviceInternalKey;

typedef void (*DADiskAppearedCallback)(DADiskRef disk, void *context);
typedef void (*DADiskDisappearedCallback)(DADiskRef disk, void *context);
/* keys: the description keys that changed (all of them). */
typedef void (*DADiskDescriptionChangedCallback)(DADiskRef disk, CFArrayRef keys, void *context);
/* Completion of mount, unmount and eject; dissenter is NULL on success. */
typedef void (*DADiskMountCallback)(DADiskRef disk, DADissenterRef dissenter, void *context);
typedef void (*DADiskUnmountCallback)(DADiskRef disk, DADissenterRef dissenter, void *context);
typedef void (*DADiskEjectCallback)(DADiskRef disk, DADissenterRef dissenter, void *context);
/* NULL approves; a dissenter refuses (an application may refuse a disk it
 * still uses).  Asked in every live session, on the calling thread. */
typedef DADissenterRef (*DADiskApprovalCallback)(DADiskRef disk, void *context);

/* The new object has a retain count of one. */
DASessionRef DASessionCreate(CFAllocatorRef allocator);
/* The same over a given volume layer: tests pass one with a fixture table
 * and a recording runner, so nothing real is mounted or unmounted. */
DASessionRef DASessionCreateWithVolumes(CFAllocatorRef allocator, GWVolumes *volumes);
void DARelease(const void *object);

/* Scheduling delivers the current disks as appeared and starts watching
 * the mount table; the last unschedule stops it. */
void DASessionScheduleWithRunLoop(DASessionRef session, CFRunLoopRef runLoop,
                                  CFStringRef runLoopMode);
void DASessionUnscheduleFromRunLoop(DASessionRef session, CFRunLoopRef runLoop,
                                    CFStringRef runLoopMode);

/* NULL when no such disk.  A BSD name is "sdb1" or "da0s1a"; the URL is any
 * path, the disk is the volume that holds it. */
DADiskRef DADiskCreateFromBSDName(CFAllocatorRef allocator, DASessionRef session, const char *name);
DADiskRef DADiskCreateFromVolumePath(CFAllocatorRef allocator, DASessionRef session, CFURLRef path);
/* NULL for a disk without one; valid as long as the disk. */
const char *DADiskGetBSDName(DADiskRef disk);
/* The description as it was when the disk object was made. */
CFDictionaryRef DADiskCopyDescription(DADiskRef disk);

/* match is a dictionary of description keys and values every disk must
 * have, or NULL for all.  Registering on a scheduled session delivers the
 * current disks to an appeared callback. */
void DARegisterDiskAppearedCallback(DASessionRef session, CFDictionaryRef match,
                                    DADiskAppearedCallback callback, void *context);
void DARegisterDiskDisappearedCallback(DASessionRef session, CFDictionaryRef match,
                                       DADiskDisappearedCallback callback, void *context);
void DARegisterDiskDescriptionChangedCallback(DASessionRef session, CFDictionaryRef match,
                                              CFArrayRef watch,
                                              DADiskDescriptionChangedCallback callback,
                                              void *context);
void DARegisterDiskUnmountApprovalCallback(DASessionRef session, CFDictionaryRef match,
                                           DADiskApprovalCallback callback, void *context);
void DARegisterDiskEjectApprovalCallback(DASessionRef session, CFDictionaryRef match,
                                         DADiskApprovalCallback callback, void *context);
/* Removes the registration made with this callback and context. */
void DAUnregisterCallback(DASessionRef session, void *callback, void *context);

/* The completion callback is delivered on the scheduled run loop (not at
 * all on an unscheduled session).  The tools run on the calling thread.  A
 * mount of a disk that is not mounted is not offered: kDAReturnNotPermitted,
 * and kDAReturnBusy when it is mounted already. */
void DADiskMount(DADiskRef disk, CFURLRef path, uint32_t options, DADiskMountCallback callback,
                 void *context);
void DADiskUnmount(DADiskRef disk, uint32_t options, DADiskUnmountCallback callback, void *context);
void DADiskEject(DADiskRef disk, uint32_t options, DADiskEjectCallback callback, void *context);

DADissenterRef DADissenterCreate(CFAllocatorRef allocator, DAReturn status, CFStringRef string);
DAReturn DADissenterGetStatus(DADissenterRef dissenter);
CFStringRef DADissenterGetStatusString(DADissenterRef dissenter);

#endif
