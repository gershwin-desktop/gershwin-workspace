/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Volumes: what is mounted, what kind of disk it is, what it is called,
 * mount watching, unmount, eject and rename (S-PLAT-601 to S-PLAT-612).
 * A pipeline: table reader, classifier, differ (pure), watcher.  Every
 * system tool is run through an injectable runner, so tests never mount
 * or unmount anything. */

#ifndef GW_VOLUMES_H
#define GW_VOLUMES_H

#import <Foundation/Foundation.h>

/* The rules differ per system; tests ask for any system on any host. */
typedef NS_ENUM(NSInteger, GWSystem) {
  GWSystemLinux,
  GWSystemFreeBSD,
  GWSystemOpenBSD,
  GWSystemNetBSD,
  GWSystemWindows,
  GWSystemOther
};

GWSystem GWCurrentSystem(void);

typedef NS_ENUM(NSInteger, GWVolumeKind) {
  GWVolumeKindDisk,    /* a device holding a disk: USB stick, SD card, hard disk */
  GWVolumeKindImage,   /* a disk image, also one a FUSE program mounted (a disc) */
  GWVolumeKindNetwork, /* a network share, also through FUSE */
  GWVolumeKindOther    /* anything else that is a real file system */
};

/* One line of the kernel's mount table. */
@interface GWMountEntry : NSObject
@property (nonatomic, readonly, copy) NSString *mountPoint;
@property (nonatomic, readonly, copy) NSString *device;
@property (nonatomic, readonly, copy) NSString *fileSystemType;
@property (nonatomic, readonly, copy) NSString *options;
- (instancetype)initWithMountPoint:(NSString *)mountPoint
                            device:(NSString *)device
                    fileSystemType:(NSString *)type
                           options:(NSString *)options;
/* S-PLAT-601: the /proc/mounts format, octal escapes undone. */
+ (NSArray *)entriesFromTable:(NSString *)table;
/* S-PLAT-601: the live table (getmntent on /proc/self/mounts, the mount
 * info call on the BSDs).  Never examines a mount point. */
+ (NSArray *)currentEntries;
/* "sshfs" for "fuse.sshfs", "" for a FUSE mount that names no program,
 * nil for no FUSE mount. */
- (NSString *)fuseProgram;
@end

/* S-PLAT-601: pseudo file systems, never volumes. */
BOOL GWIsPseudoFileSystem(NSString *type);

/* S-PLAT-602: YES when mountPoint is a volume folder of another user: a
 * folder two levels under /media or /run/media whose first level is not
 * user.  The mount point is judged, not who owns its files (the old
 * application lists a root-owned mount under the user's own folder). */
BOOL GWMountPointIsOfAnotherUser(NSString *mountPoint, NSString *user);

/* YES when a component of mountPoint starts with a dot. */
BOOL GWMountPointIsHidden(NSString *mountPoint);

/* S-PLAT-603: the entry whose mount point is the deepest directory prefix
 * of path, from one read of the table. */
GWMountEntry *GWMountEntryOwningPath(NSString *path, NSArray *entries);

/* S-PLAT-614: one read of the mount table, prepared for the question the
 * stall guard asks before every file system call.  With no volume that
 * can stop answering in the table, which is the usual case, the answer is
 * nil without looking at the path; else the table is walked once for each
 * folder and the answer kept for the folder's other items.  An index is
 * never changed: a new table gets a new index. */
@interface GWStallingMountIndex : NSObject
- (instancetype)initWithEntries:(NSArray *)entries;
/* The mount point of the volume holding path when it can stall, else nil;
 * the same answer as judging GWMountEntryOwningPath's entry.  Any thread. */
- (NSString *)mountPointOfPath:(NSString *)path;
/* How many times the table was walked; tests count. */
@property (readonly) NSUInteger walks;
@end

/* The mount point of the volume holding path when that volume can stop
 * answering (a FUSE mount, a network file system), else nil; for
 * GWStallGuard.  Judged from the mount table alone, read at most once a
 * second; path is taken as written, never examined. */
NSString *GWStallingMountPointOfPath(NSString *path);

/* S-PLAT-603: the file system type of path as the system names it (a name
 * on the BSDs, from the magic number on Linux); nil when unknown. */
NSString *GWFileSystemTypeOfPath(NSString *path);

/* S-PLAT-602: where removable and user-mounted volumes live, in priority
 * order. */
NSArray *GWVolumeFolders(NSString *user);

/* The whole disk a partition device is on ("/dev/sdb1" -> "/dev/sdb",
 * "/dev/da0s1a" -> "/dev/da0"); the device itself when it is whole. */
NSString *GWWholeDiskOfDevice(NSString *device, GWSystem system);

/* S-PLAT-610: a label directory entry name with its \xNN escapes undone. */
NSString *GWLabelFromEntryName(NSString *entryName);

/* S-PLAT-610: the system's label directories; empty on OpenBSD. */
NSArray *GWLabelDirectories(GWSystem system);

/* S-PLAT-611: name as a label the file system type takes on system:
 * without control characters or a leading hyphen, cut at the file system's
 * limit, and, where its rules ask (GWFileSystemTools.h), in capitals and
 * without accents, with refused characters as underscores.  nil when
 * nothing is left or the file system takes no label there. */
NSString *GWVolumeLabelForName(NSString *name, NSString *fileSystemType, GWSystem system);

@interface GWVolume : NSObject
@property (nonatomic, readonly, copy) NSString *mountPoint;
@property (nonatomic, readonly, copy) NSString *device;
@property (nonatomic, readonly, copy) NSString *wholeDisk;
@property (nonatomic, readonly, copy) NSString *fileSystemType;
@property (nonatomic, readonly, copy) NSString *name;  /* the label, else the folder's name */
@property (nonatomic, readonly, copy) NSString *label; /* nil without one */
@property (nonatomic, readonly) GWVolumeKind kind;
@property (nonatomic, readonly) BOOL removable; /* under a volume folder */
@property (nonatomic, readonly) BOOL ejectable;
@property (nonatomic, readonly) BOOL isFUSE;
@property (nonatomic, readonly) BOOL readOnly; /* mounted read-only */
/* A volume a user mounts: a removable disk, an image or a network share,
 * never the root; the desktop and the sidebar list these (S-DESK-016). */
@property (nonatomic, readonly) BOOL userMounted;
/* Under another user's volume folder (S-PLAT-602). */
@property (nonatomic, readonly) BOOL ofAnotherUser;
/* A component of the mount point starts with a dot ("/media/.hidden",
 * "/run/user/1000/.cache/x"): a mount a program keeps for itself, which
 * neither the desktop nor the sidebar shows (S-DESK-016). */
@property (nonatomic, readonly) BOOL hidden;
/* A volume the sidebar lists (S-VIEW-372): user mounted, of this user,
 * not hidden, and held on a device or a disc image (also one mounted
 * through FUSE).  A share mounted through FUSE is only on the desktop. */
@property (nonatomic, readonly) BOOL listedInSidebar;
/* S-DESK-043: going without an eject raises the removal alert: a disk,
 * image or disc this user's desktop shows, not hidden and not under
 * another user's volume folder.  An image a program mounted outside the
 * volume folders (a test, a build) was never shown and goes quietly. */
@property (nonatomic, readonly) BOOL warnsWhenRemoved;
@end

/* Turns table entries into volumes: classification and names. */
@interface GWVolumeClassifier : NSObject
- (instancetype)initWithSystem:(GWSystem)system
                          user:(NSString *)user
              labelDirectories:(NSArray *)labelDirectories;
/* S-PLAT-601: device number of a path, -1 when unknown.  Default: stat.
 * Used only for disk mounts, never for network ones, which may hang. */
@property (nonatomic, copy) long long (^deviceOfPath)(NSString *path);
/* S-PLAT-601, S-PLAT-602, S-PLAT-610 */
- (NSArray *)volumesFromEntries:(NSArray *)entries;
- (GWVolume *)volumeFromEntry:(GWMountEntry *)entry;
/* S-PLAT-610: labels are read again only after this. */
- (void)forgetLabels;
- (NSString *)labelOfDevice:(NSString *)device;
@end

/* Design note 3: the pure differ, keyed by mount point. */
@interface GWVolumeChanges : NSObject
@property (nonatomic, readonly) NSArray *appeared;
@property (nonatomic, readonly) NSArray *disappeared;
@property (nonatomic, readonly) NSArray *changed;
+ (GWVolumeChanges *)changesFrom:(NSArray *)before to:(NSArray *)after;
- (BOOL)isEmpty;
@end

/* S-PLAT-608: a user-initiated unmount silences exactly one removal alert
 * for thirty seconds; a new mount resets it, a failed unmount drops it. */
@interface GWRemovalRecord : NSObject
- (void)noteUserUnmountOfPath:(NSString *)path at:(NSDate *)when;
- (void)noteUnmountFailedForPath:(NSString *)path;
- (void)noteMountOfPath:(NSString *)path;
/* YES once for a recorded unmount, then NO. */
- (BOOL)takeExpectedRemovalOfPath:(NSString *)path at:(NSDate *)when;
@end

/* S-DESK-043: the file in which the eject and umount command line tools
 * announce an unmount before they run the system's tool: one path per
 * line, a mount point or a device.  Both generations of the tools and of
 * the application use this path, so either copy of the tools serves
 * either application. */
extern NSString *const GWUnmountAnnouncementFile;

/* The mount points of the volumes the announced paths name, by mount point,
 * device or whole disk ("eject /dev/sdb" covers every volume on it). */
NSArray *GWAnnouncedMountPoints(NSArray *announced, NSArray *volumes);

typedef NS_ENUM(NSInteger, GWUnmountStatus) {
  GWUnmountDone = 0,
  GWUnmountFailed = 1,
  GWUnmountRefused = 2,    /* the root file system, or nothing to unmount */
  GWUnmountNotManaged = 3, /* a helper said the volume is not its own */
  GWUnmountBusy = 4        /* in use: ask, then call again with force */
};

/* The sentence an alert shows for a failed unmount or eject, from the
 * status and the message of the call, never the tool's raw output; nil when
 * the user dismissed the password question, which needs no report
 * (S-PLAT-613). */
NSString *GWEjectFailureText(GWUnmountStatus status, NSString *message);

/* Runs tool (an absolute path) with arguments, never through a shell, and
 * answers its exit status (-1 when it could not run) and its output. */
typedef int (^GWCommandRunner)(NSString *tool, NSArray *arguments, NSString **output);

@interface GWVolumes : NSObject

- (instancetype)initWithSystem:(GWSystem)system classifier:(GWVolumeClassifier *)classifier;
/* The running system with the real table, tools and labels. */
+ (GWVolumes *)systemVolumes;

/* Defaults run the tool and wait; tests inject their own. */
@property (nonatomic, copy) GWCommandRunner runner;
/* Answers the absolute path of a system tool or nil; defaults to the
 * system's own directories only (S-PLAT-611). */
@property (nonatomic, copy) NSString * (^toolLocator)(NSString *name);
/* Defaults to +[GWMountEntry currentEntries]. */
@property (nonatomic, copy) NSArray * (^tableReader)(void);
/* The label helper of S-PLAT-611, run through the elevation tool. */
@property (nonatomic, copy) NSString *renameHelperPath;
@property (nonatomic, readonly) GWRemovalRecord *removals;
/* Where the watcher takes announcements from (S-DESK-043); read off the
 * main thread and removed once read.  Defaults to
 * GWUnmountAnnouncementFile; nil reads none. */
@property (nonatomic, copy) NSString *announcementFile;

/* The volumes from a fresh read of the table. */
- (NSArray *)currentVolumes;
- (GWVolume *)volumeAtPath:(NSString *)path;

/* S-PLAT-604, S-PLAT-612: watches the table on a thread of its own and
 * calls handler on the main thread (also while a modal panel runs) with
 * what changed.  -stopWatching waits a bounded time for the thread. */
- (void)startWatching:(void (^)(GWVolumeChanges *changes, NSArray *volumes))handler;
- (void)stopWatching;
/* How the watcher waits: "poll" (Linux), "kqueue", or "timer". */
@property (nonatomic, readonly, copy) NSString *watchMechanism;

/* S-PLAT-606: the least forceful route first; busy is never forced unless
 * force is YES; a lazy unmount is never used. */
- (GWUnmountStatus)unmountVolume:(GWVolume *)volume force:(BOOL)force error:(NSString **)message;
/* S-PLAT-607: unmounts every volume of the whole disk, then ejects it.  A
 * disk that refuses the eject itself afterwards is a success; the reason
 * goes to message. */
- (GWUnmountStatus)ejectVolume:(GWVolume *)volume error:(NSString **)message;
/* The same for a whole disk ("/dev/sdb"), also one with nothing mounted. */
- (GWUnmountStatus)ejectDisk:(NSString *)disk error:(NSString **)message;

/* S-PLAT-611 */
- (BOOL)canRenameVolume:(GWVolume *)volume;
/* Writes label, shaped by GWVolumeLabelForName, as the volume's file system
 * label through the root helper; a file system that must be unmounted for
 * it is mounted again, under a folder named after the new label when its
 * old folder was named after the old one.  Answers the volume's mount point
 * afterwards, nil on failure with the reason in message. */
- (NSString *)renameVolume:(GWVolume *)volume to:(NSString *)label error:(NSString **)message;
/* A rename done through another instance: the name shows at once and the
 * label is read again (S-PLAT-611). */
- (void)noteVolumeAtPath:(NSString *)mountPoint renamedTo:(NSString *)name;

@end

#endif
