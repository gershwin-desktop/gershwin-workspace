/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-PLAT-611 on real file systems: each file system this system can make
 * is made in an image file, attached to a loop device and renamed through
 * GWVolumes and the label helper, the way the application does it; the
 * label is then read back by blkid, which probes the device itself, so
 * other systems reading the disk see the same name.  Only loop devices of
 * the images made here are touched, never a disk of the machine.  Needs
 * root (losetup, mount), so it skips everywhere else; Linux only.  A file
 * system the kernel cannot mount here is labelled unmounted through the
 * helper's own writer. */

#import "Testing.h"
#import <Foundation/Foundation.h>
#import <GWPlatform/GWVolumes.h>
#include <unistd.h>

/* The helper's main gets another name here.  GNUstep itself renames main
 * on systems where it cannot read the arguments any other way (NetBSD),
 * and that name is put back for the main of this test. */
#pragma push_macro("main")
#undef main
#define main gwvolumelabel_main
#include "../../Workspace/GWVolumeLabelHelper.c"
#pragma pop_macro("main")

/* Runs a shell command line built here from fixed words and paths of this
 * test; answers its output, trimmed, and its status. */
static NSString *Sh(NSString *line, int *status)
{
  NSTask *task = [[[NSTask alloc] init] autorelease];
  NSPipe *pipe = [NSPipe pipe];
  NSData *data;

  [task setLaunchPath:@"/bin/sh"];
  [task setArguments:@[ @"-c", line ]];
  [task setStandardOutput:pipe];
  [task setStandardError:[NSFileHandle fileHandleWithNullDevice]];
  [task launch];
  data = [[pipe fileHandleForReading] readDataToEndOfFile];
  [task waitUntilExit];
  if (status != NULL) {
    *status = [task terminationStatus];
  }
  return [[[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease]
      stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

static NSString *Quoted(NSString *path)
{
  return [NSString stringWithFormat:@"'%@'", path];
}

/* Whether this machine really attaches and mounts a loop device: tried once
 * with a small ext4 image in work, since a container run as root may list
 * loop devices (losetup -f answers) and still refuse to attach or mount. */
static BOOL LoopMountWorks(NSString *work)
{
  NSString *image = Quoted([work stringByAppendingPathComponent:@"probe.img"]);
  NSString *point = Quoted([work stringByAppendingPathComponent:@"probe"]);
  int status = 1;

  if (geteuid() != 0) {
    return NO;
  }
  [[NSFileManager defaultManager] createDirectoryAtPath:work
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  Sh([NSString stringWithFormat:@"mkdir -p %@ && truncate -s 8M %@ && mkfs.ext4 -q -F %@ && "
                                @"d=$(losetup -f --show %@) && { mount $d %@; r=$?; "
                                @"umount %@; losetup -d $d; exit $r; }",
                                point, image, image, image, point, point],
     &status);
  rmdir([[work stringByAppendingPathComponent:@"probe"] fileSystemRepresentation]);
  unlink([[work stringByAppendingPathComponent:@"probe.img"] fileSystemRepresentation]);
  return status == 0;
}

/* One file system: how it is made, with which first label, which name the
 * user types, and how its own tool reads the label back. */
typedef struct Case {
  const char *type;
  const char *make; /* mkfs line; %@ is the image */
  unsigned megabytes;
  const char *name;
  const char *readBack; /* the file system's own reader; %@ the device */
} Case;

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  Case cases[] = {
    { "ext4", "mkfs.ext4 -q -F -L GWOLDEXT %@", 32, "Urlaubsfotos 2026 Sommer", "e2label %@" },
    { "ext2", "mkfs.ext2 -q -F -L GWOLDEXT2 %@", 32, "Daten", "e2label %@" },
    { "vfat", "mkfs.vfat -n GWOLDFAT %@", 40, "B\u00fccher+Ordner", "fatlabel %@" },
    { "exfat", "mkfs.exfat -L GWOLDEXF %@", 40, "B\u00fccher \u00c4\u00d6\u00dc 2026",
      "exfatlabel %@" },
    { "ntfs3", "mkfs.ntfs -F -f -q -L GWOLDNTFS %@", 40, "Sicherung f\u00fcr alle",
      "ntfslabel %@" },
    { "f2fs", "mkfs.f2fs -q -f -l GWOLDF2 %@", 300, "Speicherkarte", NULL },
    { "btrfs", "mkfs.btrfs -q -f -L GWOLDBTR %@", 300, "Archiv mit Leerzeichen", NULL },
    { "xfs", "mkfs.xfs -q -f -L GWOLDXFS %@", 300, "Neue Platte 1", "xfs_admin -l %@" },
  };
  NSFileManager *manager = [NSFileManager defaultManager];
  NSString *helper = [[[[NSFileManager defaultManager] currentDirectoryPath]
      stringByAppendingPathComponent:@"../../Workspace/WorkspaceNext.app/Resources/gwvolumelabel"]
      stringByStandardizingPath];
  NSString *work = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gwlabeldisks-%d", (int)getpid()]];
  NSString *media = @"/run/media/root";
  BOOL loops = LoopMountWorks(work);

  START_SET("S-PLAT-611 a renamed disk carries its new label")
#if !defined(__linux__)
  SKIP("loop devices are attached the Linux way only")
#else
  int status = 0;
  if (!loops || ![manager isExecutableFileAtPath:helper]) {
    SKIP("no loop device can be attached and mounted here (it needs root and a kernel that "
         "allows it), or the helper is not built")
  }
  [manager createDirectoryAtPath:work withIntermediateDirectories:YES attributes:nil error:NULL];
  [manager createDirectoryAtPath:media withIntermediateDirectories:YES attributes:nil error:NULL];
  for (size_t i = 0; i < sizeof(cases) / sizeof(cases[0]); i++) {
    Case c = cases[i];
    NSString *type = [NSString stringWithUTF8String:c.type];
    NSString *image = [work stringByAppendingPathComponent:[type stringByAppendingString:@".img"]];
    NSString *maker =
        [[[NSString stringWithUTF8String:c.make] componentsSeparatedByString:@" "] objectAtIndex:0];
    NSString *label =
        GWVolumeLabelForName([NSString stringWithUTF8String:c.name], type, GWSystemLinux);
    NSString *device;
    NSString *oldLabel;
    NSString *folder;
    NSString *message = nil;
    NSString *moved = nil;
    BOOL mounted;

    Sh([NSString stringWithFormat:@"command -v %@", maker], &status);
    if (status != 0) {
      NSLog(@"t_VolumeLabelDisks: %@ is not installed; %@ is not tried", maker, type);
      continue;
    }
    Sh([NSString stringWithFormat:@"truncate -s %uM %@", c.megabytes, Quoted(image)], NULL);
    Sh([NSString stringWithFormat:[NSString stringWithUTF8String:c.make], Quoted(image)], &status);
    device = Sh([NSString stringWithFormat:@"losetup -f --show %@", Quoted(image)], NULL);
    if (status != 0 || ![device hasPrefix:@"/dev/loop"]) {
      PASS(0, "%s: the image is made and attached", c.type);
      continue;
    }
    oldLabel = Sh([NSString stringWithFormat:@"blkid -p -s LABEL -o value %@", device], NULL);
    /* Named after its label, as the system names a volume's folder. */
    folder = [media stringByAppendingPathComponent:oldLabel];
    [manager createDirectoryAtPath:folder
        withIntermediateDirectories:YES
                         attributes:nil
                              error:NULL];
    Sh([NSString stringWithFormat:@"mount -t %@ %@ %@", [type isEqual:@"ntfs3"] ? @"ntfs3" : type,
                                  device, Quoted(folder)],
       &status);
    mounted = status == 0;
    if (mounted) {
      GWVolumes *volumes = [GWVolumes systemVolumes];
      GWVolume *volume = [volumes volumeAtPath:folder];
      [volumes setRenameHelperPath:helper];
      PASS([volumes canRenameVolume:volume], "%s: a mounted disk can be renamed", c.type);
      moved = [volumes renameVolume:volume to:label error:&message];
      PASS(moved != nil, "%s: the rename goes through (%s)", c.type,
           [message length] > 0 ? [message UTF8String] : "no message");
      if (GWFileSystemToolFor(c.type, GWFileSystemOnLinux)->labelOffline) {
        PASS([moved isEqual:[media stringByAppendingPathComponent:label]] &&
                 [[[volumes volumeAtPath:moved] mountPoint] isEqual:moved] &&
                 ![manager fileExistsAtPath:folder],
             "%s: unmounted for the label and mounted again under the new name", c.type);
      }
      else {
        PASS([moved isEqual:folder], "%s: renamed while mounted, where it was", c.type);
      }
    }
    else {
      /* The kernel here has no driver for it: the helper's writer on the
       * unmounted device. */
      PASS(WriteLabel(GWFileSystemToolFor(c.type, GWFileSystemOnLinux), [device UTF8String],
                      [folder fileSystemRepresentation], [label UTF8String]) == 0,
           "%s: the label is written (the kernel cannot mount it here)", c.type);
    }
    PASS([Sh([NSString stringWithFormat:@"blkid -p -s LABEL -o value %@", device], NULL)
             isEqual:label],
         "%s: blkid reads \"%s\" from the device itself", c.type, [label UTF8String]);
    if (c.readBack != NULL) {
      /* exFAT's reader decodes UTF-16 by the locale. */
      NSString *own =
          Sh([@"LC_ALL=C.UTF-8 "
                 stringByAppendingFormat:[NSString stringWithUTF8String:c.readBack], device],
             NULL);
      PASS([own rangeOfString:label].location != NSNotFound, "%s: and so does its own reader",
           c.type);
    }
    Sh([NSString stringWithFormat:@"umount %@ %@", Quoted(moved ?: folder), Quoted(folder)], NULL);
    Sh([NSString stringWithFormat:@"losetup -d %@", device], NULL);
    /* rmdir: a folder still mounted on, or holding anything, stays. */
    rmdir([folder fileSystemRepresentation]);
    if (moved != nil) {
      rmdir([moved fileSystemRepresentation]);
    }
  }
#endif
  END_SET("S-PLAT-611 a renamed disk carries its new label")

  START_SET("S-PLAT-611 a disk unmounted for its label comes back under its new name")
#if !defined(__linux__)
  SKIP("loop devices are attached the Linux way only")
#else
  /* The kernel here may mount no file system that is labelled offline
   * (FAT, exFAT, NTFS), so ext4 is taken through the same steps. */
  GWFileSystemTool offline = *GWFileSystemToolFor("ext4", GWFileSystemOnLinux);
  NSString *image = [work stringByAppendingPathComponent:@"offline.img"];
  NSString *old = [media stringByAppendingPathComponent:@"GWOLDOFF"];
  NSString *now = [media stringByAppendingPathComponent:@"Neu Offline"];
  NSString *device;
  GWMount mount;
  struct stat st;
  int status = 0;
  int busy;

  if (!loops) {
    SKIP("no loop device can be attached and mounted here")
  }
  offline.labelOffline = 1;
  [manager createDirectoryAtPath:old withIntermediateDirectories:YES attributes:nil error:NULL];
  Sh([NSString stringWithFormat:@"truncate -s 32M %@ && mkfs.ext4 -q -F -L GWOLDOFF %@",
                                Quoted(image), Quoted(image)],
     NULL);
  device = Sh([NSString stringWithFormat:@"losetup -f --show %@", Quoted(image)], NULL);
  Sh([NSString stringWithFormat:@"mount -o noatime,nodev %@ %@", device, Quoted(old)], &status);
  PASS(status == 0 && stat([device fileSystemRepresentation], &st) == 0 &&
           FindMount(st.st_rdev, &mount),
       "the image is mounted under its label");
  busy = open([[old stringByAppendingPathComponent:@"open"] fileSystemRepresentation],
              O_CREAT | O_WRONLY, 0600);
  PASS(Relabel(&offline, &mount, "Neu Offline", "Neu Offline") == 1 &&
           FindMount(st.st_rdev, &mount) &&
           strcmp(mount.point, [old fileSystemRepresentation]) == 0,
       "a disk in use is left mounted where it was");
  close(busy);
  PASS(Relabel(&offline, &mount, "Neu Offline", "Neu Offline") == 0,
       "a disk not in use is unmounted, labelled and mounted again");
  PASS(FindMount(st.st_rdev, &mount) && strcmp(mount.point, [now fileSystemRepresentation]) == 0 &&
           ![manager fileExistsAtPath:old] &&
           [manager fileExistsAtPath:[now stringByAppendingPathComponent:@"open"]],
       "under a folder named after the new label, in place of the old one");
  PASS(strstr(mount.options, "noatime") != NULL && strstr(mount.options, "nodev") != NULL,
       "with the options it had (%s)", mount.options);
  PASS([Sh([NSString stringWithFormat:@"blkid -p -s LABEL -o value %@", device], NULL)
           isEqual:@"Neu Offline"],
       "and the new label on the device");
  Sh([NSString stringWithFormat:@"umount %@ %@; losetup -d %@", Quoted(now), Quoted(old), device],
     NULL);
  rmdir([now fileSystemRepresentation]);
  rmdir([old fileSystemRepresentation]);
  [manager removeItemAtPath:work error:NULL];
#endif
  END_SET("S-PLAT-611 a disk unmounted for its label comes back under its new name")
  [manager removeItemAtPath:work error:NULL];

  [pool release];
  return 0;
}
