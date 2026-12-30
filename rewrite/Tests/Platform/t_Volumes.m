/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The volume pipeline from fixture mount tables and label folders, with
 * an injected command runner: nothing is mounted or unmounted. */

#import "GWVolumes.h"
#import "Testing.h"
#import <AppKit/NSApplication.h>
#include <stdio.h>
#include <unistd.h>

static NSString *const LinuxTable = @"sysfs /sys sysfs rw,nosuid 0 0\n"
                                     "proc /proc proc rw 0 0\n"
                                     "/dev/nvme0n1p2 / ext4 rw,relatime 0 0\n"
                                     "tmpfs /run tmpfs rw 0 0\n"
                                     "/dev/sdb1 /media/ada/USB\\040STICK vfat rw,nosuid 0 0\n"
                                     "/dev/sdb2 /media/ada/DATA ext4 rw 0 0\n"
                                     "/dev/loop3 /media/ada/Image ext4 ro 0 0\n"
                                     "server:/export /mnt/nfs nfs4 rw 0 0\n"
                                     "ada@host:/ /home/ada/Remote fuse.sshfs rw 0 0\n"
                                     "fuseiso /home/ada/disc fuse.fuseiso ro 0 0\n"
                                     "/dev/sdc1 /run/media/ada/Win fuseblk rw 0 0\n"
                                     "/dev/sdd1 /media/stub ext4 rw 0 0\n"
                                     "# a comment\n";

/* The watcher's reading, which a change of the table starts. */
@interface GWVolumes (Watcher)
- (void)deliverFromWatcher;
@end

/* What the injected runner was asked, and what it answers. */
static NSMutableArray *commands;
static NSMutableDictionary *answers; /* tool name -> @[status, output] */

static GWCommandRunner Runner(void)
{
  return [[^int(NSString *tool, NSArray *arguments, NSString **output) {
    NSArray *answer = [answers objectForKey:[tool lastPathComponent]];
    [commands addObject:[@[ tool ] arrayByAddingObjectsFromArray:arguments]];
    if (output != NULL) {
      *output = answer != nil ? [answer objectAtIndex:1] : @"";
    }
    return answer != nil ? [[answer objectAtIndex:0] intValue] : 0;
  } copy] autorelease];
}

static NSString *Command(NSUInteger index)
{
  return index < [commands count] ? [[commands objectAtIndex:index] componentsJoinedByString:@" "]
                                  : nil;
}

static void Link(NSString *directory, const char *name, const char *target)
{
  char path[1024];

  snprintf(path, sizeof(path), "%s/%s", [directory fileSystemRepresentation], name);
  symlink(target, path);
}

static GWVolume *Named(NSArray *volumes, NSString *mountPoint)
{
  for (GWVolume *volume in volumes) {
    if ([[volume mountPoint] isEqual:mountPoint]) {
      return volume;
    }
  }
  return nil;
}

static GWVolumes *MakeVolumes(GWSystem system, NSString *table, NSArray *labelDirectories)
{
  GWVolumeClassifier *classifier =
      [[[GWVolumeClassifier alloc] initWithSystem:system
                                             user:@"ada"
                                 labelDirectories:labelDirectories] autorelease];
  GWVolumes *volumes = [[[GWVolumes alloc] initWithSystem:system
                                               classifier:classifier] autorelease];

  [classifier setDeviceOfPath:^long long(NSString *path) {
    /* /media/stub sits on the device of /media: a disk that went away. */
    return [path isEqual:@"/media/stub"] || [path isEqual:@"/media"] ? 7 : (long long)[path hash];
  }];
  [volumes setTableReader:^NSArray * {
    return [GWMountEntry entriesFromTable:table];
  }];
  [volumes setRunner:Runner()];
  [volumes setToolLocator:^NSString *(NSString *name) {
    return [@"/usr/sbin" stringByAppendingPathComponent:name];
  }];
  return volumes;
}

int main(void)
{
  @autoreleasepool {
    NSString *top = [NSTemporaryDirectory()
        stringByAppendingPathComponent:[[NSProcessInfo processInfo] globallyUniqueString]];
    /* Shaped like /dev/disk/by-label, whose links say "../../sdb1". */
    NSString *labels = [top stringByAppendingPathComponent:@"disk/by-label"];
    NSFileManager *manager = [NSFileManager defaultManager];
    GWVolumes *volumes;
    NSArray *list;
    NSString *message;

    commands = [[NSMutableArray alloc] init];
    answers = [[NSMutableDictionary alloc] init];
    [manager createDirectoryAtPath:labels
        withIntermediateDirectories:YES
                         attributes:nil
                              error:NULL];
    /* With the C library: GNUstep's path methods may turn the backslashes
     * of label entries into separators. */
    Link(labels, "USB\\x20STICK", "/dev/sdb1");
    Link(labels, "Relative", "../../sdz1");
    Link(labels, "Caf\\xc3\\xa9", "/dev/sdb2");

    START_SET("the mount table (S-PLAT-601)")
    list = [GWMountEntry entriesFromTable:LinuxTable];
    PASS([list count] == 12, "one entry per line, comments left out");
    PASS([[[list objectAtIndex:4] mountPoint] isEqual:@"/media/ada/USB STICK"] &&
             [[[list objectAtIndex:4] device] isEqual:@"/dev/sdb1"] &&
             [[[list objectAtIndex:4] fileSystemType] isEqual:@"vfat"],
         "octal escapes in paths are undone");
    PASS([[[list objectAtIndex:8] fuseProgram] isEqual:@"sshfs"] &&
             [[[list objectAtIndex:10] fuseProgram] isEqual:@""] &&
             [[list objectAtIndex:2] fuseProgram] == nil,
         "the FUSE program is read from the type");
    PASS(GWIsPseudoFileSystem(@"proc") && GWIsPseudoFileSystem(@"devfs") &&
             !GWIsPseudoFileSystem(@"ext4") && !GWIsPseudoFileSystem(@"msdosfs"),
         "pseudo file systems of Linux and the BSDs are known");
    {
      NSArray *live = [GWMountEntry currentEntries];
      BOOL absolute = YES;
      for (GWMountEntry *entry in live) {
        absolute = absolute && [[entry mountPoint] hasPrefix:@"/"];
      }
      PASS([live count] > 0 && absolute, "the live table is read");
    }
    END_SET("the mount table (S-PLAT-601)")

    START_SET("owning mount (S-PLAT-603)")
    list = [GWMountEntry entriesFromTable:LinuxTable];
    PASS([[GWMountEntryOwningPath(@"/media/ada/USB STICK/a/b", list) device] isEqual:@"/dev/sdb1"],
         "the deepest mount point that is a directory prefix");
    PASS([[GWMountEntryOwningPath(@"/media/ada/USB STICKER", list) mountPoint] isEqual:@"/"],
         "a name that only starts like a mount point is not inside it");
    PASS([[GWMountEntryOwningPath(@"/etc", list) mountPoint] isEqual:@"/"],
         "the root owns the rest");
    END_SET("owning mount (S-PLAT-603)")

    START_SET("classification (S-PLAT-601, S-PLAT-602)")
    /* Retained: each set drains its own pool. */
    volumes = [MakeVolumes(GWSystemLinux, LinuxTable, @[ labels ]) retain];
    list = [volumes currentVolumes];
    PASS(Named(list, @"/sys") == nil && Named(list, @"/run") == nil,
         "pseudo file systems are no volumes");
    PASS(Named(list, @"/media/stub") == nil,
         "a mount point on its parent's device is a stub, not a volume");
    PASS([list count] == 8, "the rest are volumes");
    {
      GWVolume *usb = Named(list, @"/media/ada/USB STICK");
      GWVolume *root = Named(list, @"/");
      PASS([usb kind] == GWVolumeKindDisk && [usb removable] && [usb ejectable] &&
               [[usb wholeDisk] isEqual:@"/dev/sdb"],
           "a USB stick under the volume folder is a removable, ejectable disk");
      PASS([root kind] == GWVolumeKindDisk && ![root removable] &&
               [[root wholeDisk] isEqual:@"/dev/nvme0n1"],
           "the root disk is internal");
    }
    PASS([Named(list, @"/media/ada/Image") kind] == GWVolumeKindImage,
         "a loop device holds an image on Linux");
    PASS([Named(list, @"/mnt/nfs") kind] == GWVolumeKindNetwork &&
             [Named(list, @"/home/ada/Remote") kind] == GWVolumeKindNetwork &&
             ![Named(list, @"/home/ada/Remote") ejectable],
         "network file systems and FUSE shares are network volumes");
    PASS([Named(list, @"/home/ada/disc") kind] == GWVolumeKindImage &&
             [Named(list, @"/home/ada/disc") removable],
         "a FUSE image is a disc wherever it is mounted");
    PASS([Named(list, @"/run/media/ada/Win") kind] == GWVolumeKindDisk &&
             [Named(list, @"/run/media/ada/Win") removable],
         "a FUSE mount that names no program is a disk, under the per-user run media folder");
    {
      /* Only a FUSE program that reaches a server makes a share; any other
       * FUSE mount (a document portal, a union of folders, a phone) is a
       * disk when a device holds it, else nothing a user mounted, so it
       * neither wears the globe nor appears on the desktop. */
      NSArray *fuse = [[[[GWVolumeClassifier alloc] initWithSystem:GWSystemLinux
                                                              user:@"ada"
                                                  labelDirectories:@[]] autorelease]
          volumesFromEntries:[GWMountEntry
                                 entriesFromTable:@"portal /run/user/1000/doc fuse.portal rw 0 0\n"
                                                   "gvfsd-fuse /run/user/1000/gvfs "
                                                   "fuse.gvfsd-fuse rw 0 0\n"
                                                   "lxcfs /var/lib/lxcfs fuse.lxcfs rw 0 0\n"
                                                   "/dev/sde1 /media/ada/Stick fuse.exfat rw 0 0\n"
                                                   "jmtpfs /media/ada/Phone fuse.jmtpfs rw 0 0\n"
                                                   "gdrive: /home/ada/Cloud fuse.rclone rw 0 0\n"
                                                   "bucket /mnt/s3 fuse.s3fs rw 0 0\n"
                                                   "ftp /mnt/ftp fuse.curlftpfs rw 0 0\n"
                                                   "//srv/x /mnt/smb cifs rw 0 0\n"
                                                   "srv:/x /mnt/bsd nfs rw 0 0\n"]];
      PASS([Named(fuse, @"/run/user/1000/doc") kind] == GWVolumeKindOther &&
               ![Named(fuse, @"/run/user/1000/doc") userMounted] &&
               [Named(fuse, @"/run/user/1000/gvfs") kind] == GWVolumeKindOther &&
               ![Named(fuse, @"/run/user/1000/gvfs") userMounted] &&
               ![Named(fuse, @"/var/lib/lxcfs") userMounted],
           "a FUSE mount of the system that reaches no server is no share and not on the desktop");
      PASS([Named(fuse, @"/media/ada/Stick") kind] == GWVolumeKindDisk &&
               [Named(fuse, @"/media/ada/Stick") ejectable],
           "a FUSE file system on a device is a disk");
      PASS([Named(fuse, @"/media/ada/Phone") kind] == GWVolumeKindOther &&
               [Named(fuse, @"/media/ada/Phone") userMounted],
           "a FUSE mount in a volume folder is on the desktop, but no share");
      PASS([Named(fuse, @"/home/ada/Cloud") kind] == GWVolumeKindNetwork &&
               [Named(fuse, @"/mnt/s3") kind] == GWVolumeKindNetwork &&
               [Named(fuse, @"/mnt/ftp") kind] == GWVolumeKindNetwork &&
               [Named(fuse, @"/mnt/smb") kind] == GWVolumeKindNetwork &&
               [Named(fuse, @"/mnt/bsd") kind] == GWVolumeKindNetwork,
           "cloud storage, FTP, SMB and NFS are shares");
    }
    PASS([Named(list, @"/media/ada/USB STICK") userMounted] &&
             [Named(list, @"/media/ada/Image") userMounted] &&
             [Named(list, @"/mnt/nfs") userMounted] && ![Named(list, @"/") userMounted],
         "removable disks, images and network shares are mounted by a user, the root is not");
    {
      GWVolumeClassifier *bsd = [[[GWVolumeClassifier alloc] initWithSystem:GWSystemFreeBSD
                                                                       user:@"ada"
                                                           labelDirectories:@[]] autorelease];
      GWMountEntry *md = [[[GWMountEntry alloc] initWithMountPoint:@"/media/img"
                                                            device:@"/dev/md0"
                                                    fileSystemType:@"cd9660"
                                                           options:@""] autorelease];
      GWMountEntry *vnd = [[[GWMountEntry alloc] initWithMountPoint:@"/Volumes/x"
                                                             device:@"/dev/vnd0a"
                                                     fileSystemType:@"ffs"
                                                            options:@""] autorelease];
      GWMountEntry *raid = [[[GWMountEntry alloc] initWithMountPoint:@"/data"
                                                              device:@"/dev/md0"
                                                      fileSystemType:@"ext4"
                                                             options:@""] autorelease];
      GWVolumeClassifier *linuxRules =
          [[[GWVolumeClassifier alloc] initWithSystem:GWSystemLinux
                                                 user:@"ada"
                                     labelDirectories:@[]] autorelease];
      PASS([[bsd volumeFromEntry:md] kind] == GWVolumeKindImage &&
               [[bsd volumeFromEntry:vnd] kind] == GWVolumeKindImage,
           "md, vnd and svnd hold images on the BSDs");
      PASS([[bsd volumeFromEntry:vnd] removable], "/Volumes is a volume folder");
      PASS([[linuxRules volumeFromEntry:raid] kind] == GWVolumeKindDisk,
           "md is software RAID on Linux, a disk");
    }
    {
      /* The sidebar lists what is on a device under this user's folders,
       * and the disc images this user mounted (S-VIEW-372); the mount
       * point is judged, not the owner of the files, and a share through
       * FUSE is left out. */
      GWVolumeClassifier *rules = [[[GWVolumeClassifier alloc] initWithSystem:GWSystemLinux
                                                                         user:@"ada"
                                                             labelDirectories:@[]] autorelease];
      NSArray *table =
          [GWMountEntry entriesFromTable:@"/dev/loop5 /media/ada/Mine ext4 rw 0 0\n"
                                          "/dev/loop6 /media/bob/His ext4 rw 0 0\n"
                                          "/dev/loop7 /run/media/bob/His2 ext4 rw 0 0\n"
                                          "/dev/sdb1 /media/Shared ext4 rw 0 0\n"
                                          "/dev/sdb2 /mnt/Sys ext4 rw 0 0\n"
                                          "/dev/loop9 /mnt/Loop ext4 rw 0 0\n"
                                          "fuseiso /media/ada/Disc fuse.fuseiso ro 0 0\n"
                                          "fuseiso /run/user/1000/gershwin-images/Img "
                                          "fuse.fuseiso ro 0 0\n"
                                          "fuseiso /media/bob/HisDisc fuse.fuseiso ro 0 0\n"
                                          "archivemount /run/user/1000/gershwin-images/Arc "
                                          "fuse.archivemount ro 0 0\n"
                                          "a@h:/ /media/ada/Share fuse.sshfs rw 0 0\n"];
      NSArray *volumes = [rules volumesFromEntries:table];
      PASS([Named(volumes, @"/media/ada/Mine") listedInSidebar] &&
               [Named(volumes, @"/media/Shared") listedInSidebar],
           "a volume of the user's folder and one in the shared folder are listed");
      PASS(![Named(volumes, @"/media/bob/His") listedInSidebar] &&
               [Named(volumes, @"/media/bob/His") ofAnotherUser] &&
               ![Named(volumes, @"/run/media/bob/His2") listedInSidebar],
           "another user's volume is not");
      PASS(![Named(volumes, @"/mnt/Loop") userMounted] &&
               [Named(volumes, @"/mnt/Loop") kind] == GWVolumeKindImage,
           "an image mounted outside the volume folders is a system mount, not on the desktop");
      PASS(![Named(volumes, @"/mnt/Sys") listedInSidebar],
           "a mount outside the volume folders is not");
      PASS([Named(volumes, @"/media/ada/Disc") listedInSidebar] &&
               [Named(volumes, @"/media/ada/Disc") ejectable] &&
               [Named(volumes, @"/run/user/1000/gershwin-images/Img") listedInSidebar] &&
               [Named(volumes, @"/run/user/1000/gershwin-images/Img") ejectable],
           "a disc image mounted through FUSE is listed, with an eject button");
      PASS(![Named(volumes, @"/media/bob/HisDisc") listedInSidebar],
           "another user's disc image is not");
      PASS([Named(volumes, @"/run/user/1000/gershwin-images/Arc") listedInSidebar] &&
               [Named(volumes, @"/run/user/1000/gershwin-images/Arc") ejectable] &&
               [Named(volumes, @"/run/user/1000/gershwin-images/Arc") userMounted],
           "S-OPS-707 a mounted archive is a volume on the desktop and in the sidebar, ejectable");
      PASS(![Named(volumes, @"/media/ada/Share") listedInSidebar], "a share through FUSE is not");
      {
        /* A mount a program keeps under a dot folder for itself is shown
         * neither on the desktop nor in the sidebar (S-DESK-016). */
        NSArray *dots = [rules
            volumesFromEntries:[GWMountEntry
                                   entriesFromTable:@"/dev/loop1 /media/.hidden ext4 rw 0 0\n"
                                                     "/dev/sdf1 /media/ada/.x/In ext4 rw 0 0\n"
                                                     "a@h:/ /run/user/1000/.cloud fuse.rclone "
                                                     "rw 0 0\n"
                                                     "/dev/sdg1 /media/ada/My.Disk ext4 rw 0 0\n"]];
        PASS([Named(dots, @"/media/.hidden") hidden] &&
                 ![Named(dots, @"/media/.hidden") listedInSidebar] &&
                 [Named(dots, @"/media/ada/.x/In") hidden] &&
                 ![Named(dots, @"/media/ada/.x/In") listedInSidebar] &&
                 [Named(dots, @"/run/user/1000/.cloud") hidden],
             "a volume with a dot folder in its mount point is hidden");
        PASS(![Named(dots, @"/media/ada/My.Disk") hidden] &&
                 [Named(dots, @"/media/ada/My.Disk") listedInSidebar] &&
                 ![Named(volumes, @"/media/ada/Mine") hidden] && !GWMountPointIsHidden(@"/"),
             "a dot inside a name hides nothing");
      }
      PASS(GWMountPointIsOfAnotherUser(@"/media/bob/x/y", @"ada") &&
               !GWMountPointIsOfAnotherUser(@"/media/bob", @"ada") &&
               !GWMountPointIsOfAnotherUser(@"/media/ada/x", @"ada") &&
               GWMountPointIsOfAnotherUser(@"/media/adam/x", @"ada") &&
               !GWMountPointIsOfAnotherUser(@"/Volumes/bob/x", @"ada"),
           "only a folder two levels under another user's name is theirs");
    }
    PASS([GWVolumeFolders(@"ada")
             isEqual:(@[ @"/media", @"/Volumes", @"/run/media/ada", @"/media/ada" ])],
         "the volume folders in priority order");
    END_SET("classification (S-PLAT-601, S-PLAT-602)")

    START_SET("S-DESK-043 which removals alert")
    {
      GWVolumes *table = MakeVolumes(GWSystemLinux,
                                     @"/dev/nvme0n1p2 / ext4 rw 0 0\n"
                                      "/dev/sdb1 /media/ada/STICK vfat rw 0 0\n"
                                      "/dev/loop3 /media/ada/Image ext4 ro 0 0\n"
                                      "/dev/loop4 /mnt/gdx ext4 rw 0 0\n"
                                      "/dev/loop5 /tmp/test-image ext4 rw 0 0\n"
                                      "/dev/sdc1 /media/bob/STICK vfat rw 0 0\n"
                                      "/dev/loop6 /run/media/bob/Image ext4 rw 0 0\n"
                                      "/dev/sdd1 /media/ada/.cache ext4 rw 0 0\n"
                                      "fuseiso /home/ada/disc fuse.fuseiso ro 0 0\n",
                                     @[]);
      NSArray *all = [table currentVolumes];
      PASS([Named(all, @"/media/ada/STICK") warnsWhenRemoved] &&
               [Named(all, @"/media/ada/Image") warnsWhenRemoved] &&
               [Named(all, @"/home/ada/disc") warnsWhenRemoved],
           "a disk, an image or a disc the user's desktop shows alerts when it goes unejected");
      PASS(![Named(all, @"/mnt/gdx") warnsWhenRemoved] &&
               ![Named(all, @"/tmp/test-image") warnsWhenRemoved],
           "an image some program mounted outside the volume folders, never shown, does not");
      PASS(![Named(all, @"/media/bob/STICK") warnsWhenRemoved] &&
               ![Named(all, @"/run/media/bob/Image") warnsWhenRemoved],
           "nor does a volume of another user");
      PASS(![Named(all, @"/media/ada/.cache") warnsWhenRemoved] &&
               ![Named(all, @"/") warnsWhenRemoved],
           "nor a hidden mount, nor the startup disk");
    }
    END_SET("S-DESK-043 which removals alert")

    START_SET("whole disks")
    PASS([GWWholeDiskOfDevice(@"/dev/sdb1", GWSystemLinux) isEqual:@"/dev/sdb"] &&
             [GWWholeDiskOfDevice(@"/dev/nvme0n1p2", GWSystemLinux) isEqual:@"/dev/nvme0n1"] &&
             [GWWholeDiskOfDevice(@"/dev/mmcblk0p1", GWSystemLinux) isEqual:@"/dev/mmcblk0"] &&
             [GWWholeDiskOfDevice(@"/dev/sr0", GWSystemLinux) isEqual:@"/dev/sr0"] &&
             [GWWholeDiskOfDevice(@"/dev/sdb", GWSystemLinux) isEqual:@"/dev/sdb"],
         "Linux partitions");
    PASS([GWWholeDiskOfDevice(@"/dev/da0s1a", GWSystemFreeBSD) isEqual:@"/dev/da0"] &&
             [GWWholeDiskOfDevice(@"/dev/ada1p2", GWSystemFreeBSD) isEqual:@"/dev/ada1"] &&
             [GWWholeDiskOfDevice(@"/dev/cd0", GWSystemFreeBSD) isEqual:@"/dev/cd0"] &&
             [GWWholeDiskOfDevice(@"/dev/msdosfs/STICK", GWSystemFreeBSD)
                 isEqual:@"/dev/msdosfs/STICK"],
         "FreeBSD slices and GPT partitions");
    PASS([GWWholeDiskOfDevice(@"/dev/sd0i", GWSystemOpenBSD) isEqual:@"/dev/sd0"] &&
             [GWWholeDiskOfDevice(@"/dev/cd0a", GWSystemOpenBSD) isEqual:@"/dev/cd0"],
         "OpenBSD partition letters");
    END_SET("whole disks")

    START_SET("names (S-PLAT-610)")
    PASS([GWLabelFromEntryName(@"USB\\x20STICK") isEqual:@"USB STICK"] &&
             [GWLabelFromEntryName(@"Caf\\xc3\\xa9") isEqual:@"Café"] &&
             [GWLabelFromEntryName(@"plain") isEqual:@"plain"],
         "\\xNN escapes are undone as UTF-8 bytes");
    list = [volumes currentVolumes];
    PASS([[Named(list, @"/media/ada/USB STICK") name] isEqual:@"USB STICK"] &&
             [[Named(list, @"/media/ada/DATA") name] isEqual:@"Café"],
         "a disk is named by its label, found through the link to its device");
    {
      GWVolumeClassifier *classifier =
          [[[GWVolumeClassifier alloc] initWithSystem:GWSystemLinux
                                                 user:@"ada"
                                     labelDirectories:@[ labels ]] autorelease];
      PASS([[classifier labelOfDevice:[top stringByAppendingPathComponent:@"sdz1"]]
               isEqual:@"Relative"],
           "a relative link is resolved against the label folder");
    }
    PASS([[Named(list, @"/media/ada/Image") name] isEqual:@"Image"] &&
             [Named(list, @"/media/ada/Image") label] == nil,
         "without a label, by its folder");
    PASS([GWLabelDirectories(GWSystemOpenBSD) count] == 0 &&
             [GWLabelDirectories(GWSystemLinux) isEqual:@[ @"/dev/disk/by-label" ]],
         "OpenBSD has no label directory");
    Link(labels, "Later", "/dev/loop3");
    PASS([[volumes currentVolumes] count] == 8 &&
             [Named([volumes currentVolumes], @"/media/ada/Image") label] == nil,
         "labels are not read again until the table changes");
    END_SET("names (S-PLAT-610)")

    START_SET("differ")
    {
      GWVolumeClassifier *classifier =
          [[[GWVolumeClassifier alloc] initWithSystem:GWSystemLinux
                                                 user:@"ada"
                                     labelDirectories:@[]] autorelease];
      NSArray *before = [classifier
          volumesFromEntries:[GWMountEntry entriesFromTable:@"/dev/sdb1 /media/a vfat rw\n"
                                                             "/dev/sdc1 /media/b vfat rw\n"]];
      NSArray *after = [classifier
          volumesFromEntries:[GWMountEntry entriesFromTable:@"/dev/sdb1 /media/a exfat rw\n"
                                                             "/dev/sdd1 /media/c vfat rw\n"]];
      GWVolumeChanges *changes = [GWVolumeChanges changesFrom:before to:after];
      PASS([[changes appeared] count] == 1 &&
               [[[[changes appeared] lastObject] mountPoint] isEqual:@"/media/c"],
           "appeared");
      PASS([[changes disappeared] count] == 1 &&
               [[[[changes disappeared] lastObject] mountPoint] isEqual:@"/media/b"],
           "disappeared");
      PASS([[changes changed] count] == 1 &&
               [[[[changes changed] lastObject] fileSystemType] isEqual:@"exfat"],
           "changed");
      PASS([[GWVolumeChanges changesFrom:after to:after] isEmpty], "no change, nothing to tell");
    }
    END_SET("differ")

    START_SET("removal record (S-PLAT-608)")
    {
      GWRemovalRecord *record = [[[GWRemovalRecord alloc] init] autorelease];
      NSDate *now = [NSDate dateWithTimeIntervalSinceReferenceDate:1000];
      [record noteUserUnmountOfPath:@"/media/a" at:now];
      PASS([record takeExpectedRemovalOfPath:@"/media/a" at:[now dateByAddingTimeInterval:5]],
           "a user unmount silences its removal alert");
      PASS(![record takeExpectedRemovalOfPath:@"/media/a" at:[now dateByAddingTimeInterval:6]],
           "exactly once");
      [record noteUserUnmountOfPath:@"/media/a" at:now];
      PASS(![record takeExpectedRemovalOfPath:@"/media/a" at:[now dateByAddingTimeInterval:31]],
           "and only for thirty seconds");
      [record noteUserUnmountOfPath:@"/media/a" at:now];
      [record noteMountOfPath:@"/media/a"];
      PASS(![record takeExpectedRemovalOfPath:@"/media/a" at:now], "a new mount resets it");
      [record noteUserUnmountOfPath:@"/media/a" at:now];
      [record noteUnmountFailedForPath:@"/media/a"];
      PASS(![record takeExpectedRemovalOfPath:@"/media/a" at:now],
           "a failed unmount does not silence a later real removal");
    }
    END_SET("removal record (S-PLAT-608)")

    START_SET("unmount routes (S-PLAT-606)")
    list = [volumes currentVolumes];
    [commands removeAllObjects];
    PASS([volumes unmountVolume:Named(list, @"/media/ada/USB STICK") force:NO
                          error:&message] == GWUnmountDone &&
             [commands count] == 1 && [Command(0) isEqual:@"/usr/sbin/umount /media/ada/USB STICK"],
         "the plain umount comes first, the path as one argument");
    [commands removeAllObjects];
    [answers setObject:@[ @1, @"umount: only root can unmount" ] forKey:@"umount"];
    [answers setObject:@[ @0, @"" ] forKey:@"sudo"];
    PASS([volumes unmountVolume:Named(list, @"/media/ada/DATA") force:NO
                          error:&message] == GWUnmountDone &&
             [Command(1) isEqual:@"/usr/sbin/sudo -A /usr/sbin/umount /media/ada/DATA"],
         "then umount through the elevation tool with its askpass prompt");
    [commands removeAllObjects];
    [answers setObject:@[ @32, @"umount: /media/ada/DATA: target is busy." ] forKey:@"umount"];
    PASS([volumes unmountVolume:Named(list, @"/media/ada/DATA") force:NO
                          error:&message] == GWUnmountBusy &&
             [commands count] == 1 && [message rangeOfString:@"busy"].location != NSNotFound,
         "a busy volume is not forced and not retried as root");
    [commands removeAllObjects];
    [answers removeObjectForKey:@"umount"];
    PASS([volumes unmountVolume:Named(list, @"/media/ada/DATA") force:YES
                          error:&message] == GWUnmountDone &&
             [Command(0) isEqual:@"/usr/sbin/umount -f /media/ada/DATA"],
         "forced only when asked");
    {
      BOOL lazy = NO;
      for (NSArray *command in commands) {
        lazy = lazy || [command containsObject:@"-l"];
      }
      PASS(!lazy, "a lazy unmount is never used");
    }
    [commands removeAllObjects];
    PASS([volumes unmountVolume:Named(list, @"/home/ada/Remote") force:NO
                          error:&message] == GWUnmountDone &&
             [Command(0) isEqual:@"/usr/sbin/fusermount3 -u /home/ada/Remote"] &&
             [commands count] == 1,
         "a FUSE volume is unmounted as its user with the FUSE tool on Linux");
    {
      GWVolumes *bsd =
          MakeVolumes(GWSystemFreeBSD, @"/dev/fuse /home/ada/R fusefs.sshfs rw\n", @[]);
      [commands removeAllObjects];
      [bsd unmountVolume:[[bsd currentVolumes] lastObject] force:NO error:&message];
      PASS([Command(0) isEqual:@"/usr/sbin/umount /home/ada/R"] && [commands count] == 1,
           "and with the plain umount on the BSDs");
    }
    [commands removeAllObjects];
    PASS([volumes unmountVolume:Named(list, @"/") force:NO error:&message] == GWUnmountRefused &&
             [commands count] == 0,
         "the root file system is refused");
    [volumes unmountVolume:Named(list, @"/media/ada/USB STICK") force:NO error:&message];
    PASS([[volumes removals] takeExpectedRemovalOfPath:@"/media/ada/USB STICK" at:[NSDate date]],
         "a user unmount is recorded (S-PLAT-608)");
    END_SET("unmount routes (S-PLAT-606)")

    START_SET("eject (S-PLAT-607)")
    list = [volumes currentVolumes];
    [commands removeAllObjects];
    [answers setObject:@[ @1, @"eject: unable to eject" ] forKey:@"eject"];
    message = nil;
    PASS([volumes ejectVolume:Named(list, @"/media/ada/USB STICK") error:&message] == GWUnmountDone,
         "a disk that refuses the eject after its volumes are unmounted is a success");
    PASS([commands count] == 3 && [Command(0) hasSuffix:@"umount /media/ada/USB STICK"] &&
             [Command(1) hasSuffix:@"umount /media/ada/DATA"] &&
             [Command(2) isEqual:@"/usr/sbin/eject /dev/sdb"],
         "every volume on the whole disk is unmounted first, then the disk is ejected");
    PASS([message rangeOfString:@"unable"].location != NSNotFound, "the reason is noted");
    [commands removeAllObjects];
    PASS([volumes ejectDisk:@"/dev/sde" error:&message] == GWUnmountDone &&
             [Command(0) isEqual:@"/usr/sbin/eject /dev/sde"],
         "a disk with nothing mounted can still be ejected");
    PASS([volumes ejectVolume:Named(list, @"/") error:&message] == GWUnmountRefused,
         "ejecting the root file system is refused");
    [commands removeAllObjects];
    PASS([volumes ejectDisk:@"/dev/nvme0n1" error:&message] == GWUnmountRefused &&
             [commands count] == 0,
         "and so is the disk that holds it");
    {
      GWVolumes *bsd = MakeVolumes(GWSystemFreeBSD, @"/dev/da0s1 /media/S msdosfs rw\n", @[]);
      [commands removeAllObjects];
      [bsd ejectVolume:[[bsd currentVolumes] lastObject] error:&message];
      PASS([Command(1) isEqual:@"/usr/sbin/camcontrol eject da0"],
           "FreeBSD ejects through camcontrol");
    }
    END_SET("eject (S-PLAT-607)")

    START_SET("rename (S-PLAT-611)")
    /* Root runs the helper itself, everyone else through sudo -A. */
    NSArray *elevate = geteuid() == 0 ? @[] : (@[ @"/usr/sbin/sudo", @"-A" ]);
    list = [volumes currentVolumes];
    PASS(![volumes canRenameVolume:Named(list, @"/media/ada/USB STICK")],
         "no rename without the helper");
    [volumes setRenameHelperPath:@"/bin/sh"];
    PASS([volumes canRenameVolume:Named(list, @"/media/ada/USB STICK")],
         "a labelled disk on Linux can be renamed through the helper");
    PASS(![volumes canRenameVolume:Named(list, @"/mnt/nfs")] &&
             ![volumes canRenameVolume:Named(list, @"/media/ada/Image")] &&
             ![volumes canRenameVolume:Named(list, @"/run/media/ada/Win")] &&
             ![volumes canRenameVolume:Named(list, @"/")],
         "a share, a read-only image, a FUSE disk and the startup disk cannot");
    [commands removeAllObjects];
    PASS([volumes renameVolume:Named(list, @"/media/ada/USB STICK")
                            to:@"Twelve chars"
                         error:&message] == nil &&
             [commands count] == 0 && [message length] > 0,
         "a name the file system would not take as it is is refused before anything runs");
    PASS(
        [[volumes renameVolume:Named(list, @"/media/ada/DATA")
                            to:@"\U0001F600 Ab; rm"
                         error:&message] isEqual:@"/media/ada/DATA"] &&
            [[commands lastObject] isEqual:[elevate arrayByAddingObjectsFromArray:(@[
                                                      @"/bin/sh", @"/dev/sdb2", @"\U0001F600 Ab; rm"
                                                    ])]],
        "the helper runs elevated with the name as one argument; ext stays mounted");
    PASS([[Named([volumes currentVolumes], @"/media/ada/DATA") name] isEqual:@"\U0001F600 Ab; rm"],
         "the new name shows at once");
    {
      /* FAT is unmounted for its label and the system mounts it again
       * under its new name; the helper is asked to do the same. */
      __block NSString *table = @"/dev/sdb1 /media/ada/USB\\040STICK vfat rw 0 0\n"
                                @"/dev/loop5 /media/ada/Pics ext4 rw 0 0\n";
      GWVolumes *fat = MakeVolumes(GWSystemLinux, @"", @[ labels ]);
      [fat setTableReader:^NSArray * {
        return [GWMountEntry entriesFromTable:table];
      }];
      [fat setRunner:^int(NSString *tool, NSArray *arguments, NSString **output) {
        [commands addObject:[@[ tool ] arrayByAddingObjectsFromArray:arguments]];
        table = @"/dev/sdb1 /media/ada/PHOTOS vfat rw 0 0\n";
        return 0;
      }];
      [fat setRenameHelperPath:@"/bin/sh"];
      PASS([fat canRenameVolume:Named([fat currentVolumes], @"/media/ada/Pics")],
           "a disk image mounted read-write can be renamed too");
      [commands removeAllObjects];
      PASS([[fat renameVolume:Named([fat currentVolumes], @"/media/ada/USB STICK")
                           to:@"PHOTOS"
                        error:&message] isEqual:@"/media/ada/PHOTOS"] &&
               [[commands lastObject]
                   isEqual:[elevate arrayByAddingObjectsFromArray:(@[
                                      @"/bin/sh", @"/dev/sdb1", @"PHOTOS", @"PHOTOS"
                                    ])]],
           "the folder named after the old label follows the new one");
      PASS([[fat removals] takeExpectedRemovalOfPath:@"/media/ada/USB STICK" at:[NSDate date]],
           "and its disappearance is expected, not a removal to warn about");
      [fat setToolLocator:^NSString *(NSString *name) {
        return [name isEqual:@"fatlabel"] ? nil
                                          : [@"/usr/sbin" stringByAppendingPathComponent:name];
      }];
      PASS(![fat canRenameVolume:Named([fat currentVolumes], @"/media/ada/PHOTOS")],
           "not without the file system's labelling program");
    }
    {
      GWVolumes *open = MakeVolumes(GWSystemOpenBSD, @"/dev/sd1i /media/S msdosfs rw\n", @[]);
      [open setRenameHelperPath:@"/bin/sh"];
      PASS(![open canRenameVolume:[[open currentVolumes] lastObject]],
           "not where the label cannot be read back (OpenBSD)");
    }
    END_SET("rename (S-PLAT-611)")

    START_SET("watching (S-PLAT-604, S-PLAT-612)")
    {
      __block GWVolumeChanges *seen = nil;
      __block NSUInteger calls = 0;
      __block BOOL onMain = NO;
      NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:3];
      NSDate *stopped;
      [volumes startWatching:^(GWVolumeChanges *changes, NSArray *all) {
        calls++;
        onMain = [NSThread isMainThread];
        [seen release];
        seen = [changes retain];
      }];
      /* A modal panel's run loop has its event source; a timer stands in
       * for it, since a mode with no source returns at once. */
      [[NSRunLoop currentRunLoop] addTimer:[NSTimer timerWithTimeInterval:60
                                                                   target:volumes
                                                                 selector:@selector(class)
                                                                 userInfo:nil
                                                                  repeats:NO]
                                   forMode:NSModalPanelRunLoopMode];
      while (seen == nil && [limit timeIntervalSinceNow] > 0) {
        @autoreleasepool {
          [[NSRunLoop currentRunLoop] runMode:NSModalPanelRunLoopMode
                                   beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
        }
      }
      PASS(seen != nil && [[seen appeared] count] == 8 && onMain,
           "the first reading arrives on the main thread, also in the modal mode");
#if defined(__linux__)
      PASS([[volumes watchMechanism] isEqual:@"poll"],
           "Linux waits on the table's poll event, no timer");
#endif
      stopped = [NSDate date];
      [volumes stopWatching];
      PASS([[NSDate date] timeIntervalSinceDate:stopped] < 1.0,
           "the watcher stops at once through its pipe");
      PASS(calls == 1, "nothing is told while the table does not change");
      [seen release];
    }
    END_SET("watching (S-PLAT-604, S-PLAT-612)")

    START_SET("S-DESK-043 an unmount the command line tools announce")
    {
      GWVolumes *watched = MakeVolumes(GWSystemLinux, LinuxTable, @[]);
      NSString *file = [top stringByAppendingPathComponent:@"announced"];
      NSArray *all = [watched currentVolumes];
      __block NSArray *seen = nil;
      NSDate *limit;

      PASS_EQUAL(GWAnnouncedMountPoints(@[ @"/media/ada/DATA" ], all), @[ @"/media/ada/DATA" ],
                 "an announced mount point names its volume");
      PASS_EQUAL(GWAnnouncedMountPoints(@[ @"/dev/loop3" ], all), @[ @"/media/ada/Image" ],
                 "an announced device names the volume on it");
      PASS_EQUAL(GWAnnouncedMountPoints(@[ @"/dev/sdb" ], all),
                 (@[ @"/media/ada/USB STICK", @"/media/ada/DATA" ]),
                 "an announced disk names every volume on it");
      PASS_EQUAL(GWAnnouncedMountPoints(@[ @"/media/ada" ], all), @[],
                 "a folder holding volumes names none of them");
      PASS_EQUAL(GWUnmountAnnouncementFile, @"/tmp/.gw-umount-flag",
                 "the tools and the application meet at the file of both generations");

      [watched setAnnouncementFile:file];
      [watched startWatching:^(GWVolumeChanges *changes, NSArray *volumes) {
        [seen release];
        seen = [volumes retain];
      }];
      for (limit = [NSDate dateWithTimeIntervalSinceNow:3];
           seen == nil && [limit timeIntervalSinceNow] > 0;) {
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
      }
      /* The desktop and the shell services each watch for themselves. */
      GWVolumes *other = MakeVolumes(GWSystemLinux, LinuxTable, @[]);
      __block int told = 0;

      [other setAnnouncementFile:file];
      [other startWatching:^(GWVolumeChanges *changes, NSArray *volumes) {
        told++;
      }];
      for (limit = [NSDate dateWithTimeIntervalSinceNow:3];
           told == 0 && [limit timeIntervalSinceNow] > 0;) {
        [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
      }
      [@"/dev/sdb\n" writeToFile:file atomically:NO encoding:NSUTF8StringEncoding error:NULL];
      /* The watcher wakes for a change of the table. */
      [watched deliverFromWatcher];
      [other deliverFromWatcher];
      [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.3]];
      PASS([[watched removals] takeExpectedRemovalOfPath:@"/media/ada/DATA" at:[NSDate date]] &&
               [[watched removals] takeExpectedRemovalOfPath:@"/media/ada/USB STICK"
                                                          at:[NSDate date]],
           "an eject from the command line raises no removal alert for the disk's volumes");
      PASS(![[watched removals] takeExpectedRemovalOfPath:@"/media/ada/Image" at:[NSDate date]],
           "a volume it did not name still alerts when it goes");

      [watched deliverFromWatcher];
      [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.3]];
      PASS(![[watched removals] takeExpectedRemovalOfPath:@"/media/ada/DATA" at:[NSDate date]],
           "a watcher takes an announcement once");
      PASS([[other removals] takeExpectedRemovalOfPath:@"/media/ada/DATA" at:[NSDate date]],
           "a second watcher learns of the same announcement");
      [other stopWatching];

      [@"/media/ada/Image\n" writeToFile:file
                              atomically:NO
                                encoding:NSUTF8StringEncoding
                                   error:NULL];
      [manager setAttributes:@{ NSFileModificationDate : [NSDate dateWithTimeIntervalSinceNow:-60] }
                ofItemAtPath:file
                       error:NULL];
      [watched deliverFromWatcher];
      [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.3]];
      PASS(
          ![[watched removals] takeExpectedRemovalOfPath:@"/media/ada/Image" at:[NSDate date]],
          "an announcement older than thirty seconds, of an unmount that failed, silences nothing");
      [watched stopWatching];
      [seen release];
    }
    END_SET("S-DESK-043 an unmount the command line tools announce")

    START_SET("what the unmount tools answer (S-PLAT-606)")
    list = [volumes currentVolumes];
    [answers removeAllObjects];
    [answers setObject:@[ @3, @"not a volume it manages" ] forKey:@"umount"];
    [answers setObject:@[ @3, @"not a volume it manages" ] forKey:@"sudo"];
    PASS([volumes unmountVolume:Named(list, @"/media/ada/DATA") force:NO
                          error:&message] == GWUnmountNotManaged,
         "status 3 is a volume the tool does not manage");
    [answers setObject:@[ @1, @"refused" ] forKey:@"umount"];
    [answers setObject:@[ @1, @"refused" ] forKey:@"sudo"];
    PASS([volumes unmountVolume:Named(list, @"/media/ada/DATA") force:NO
                          error:&message] == GWUnmountFailed &&
             [message isEqual:@"refused"],
         "status 1 is a refusal, with its reason");
    [commands removeAllObjects];
    [answers setObject:@[ @4, @"" ] forKey:@"umount"];
    PASS([volumes unmountVolume:Named(list, @"/media/ada/DATA") force:NO
                          error:&message] == GWUnmountBusy &&
             [commands count] == 1,
         "status 4 is a busy volume: the call fails and nothing is forced");
    [answers removeAllObjects];
    END_SET("what the unmount tools answer (S-PLAT-606)")

    START_SET("S-PLAT-613 what a failed eject says")
    PASS(GWEjectFailureText(GWUnmountFailed,
                            @"2026-12-22 04:00:06 SudoAskPass[1:1] noise\nsudo: no password was "
                            @"provided\nsudo: a password is required") == nil,
         "a dismissed password question says nothing");
    PASS([GWEjectFailureText(GWUnmountFailed, @"sudo: 3 incorrect password attempts")
             isEqual:@"The administrator password was not accepted."],
         "a wrong password");
    PASS([GWEjectFailureText(GWUnmountBusy, @"umount: /media/x: target is busy.")
             isEqual:@"It is in use. Close the files and programs that use it, then try again."],
         "a busy volume");
    PASS([GWEjectFailureText(GWUnmountFailed, @"SudoAskPass[2] Eau+Behaviors.m: 27")
             isEqual:@"The system could not unmount it."],
         "never the tool's own output");
    END_SET("S-PLAT-613 what a failed eject says")

    START_SET("the file system type of a path (S-PLAT-603)")
    {
      NSString *type = GWFileSystemTypeOfPath(top);

      PASS(GWFileSystemTypeOfPath([top stringByAppendingPathComponent:@"gone/none"]) == nil,
           "a path that does not exist has no type");
      PASS(type == nil || ([type length] > 0 && [type isEqual:[type lowercaseString]]),
           "a type is the system's own name, in lower case, or unknown");
    }
    END_SET("the file system type of a path (S-PLAT-603)")

    [volumes release];
    [manager removeItemAtPath:top error:NULL];
  }
  return 0;
}
