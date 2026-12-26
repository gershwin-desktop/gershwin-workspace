/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-PLAT-611: which program writes a file system's label on which system,
 * with which command, and how a name is shaped to what the file system
 * takes.  Pure: nothing is run. */

#import "GWFileSystemTools.h"
#import "Testing.h"
#import <Foundation/Foundation.h>
#import <GWPlatform/GWVolumes.h>

static unsigned On(GWSystem system)
{
  return 1u << system;
}

static NSString *Command(const char *type, GWSystem system)
{
  const GWFileSystemTool *tool = GWFileSystemToolFor(type, On(system));
  const char *argv[8];
  int count;
  NSMutableArray *words = [NSMutableArray array];

  if (tool == NULL) {
    return @"(none)";
  }
  count = GWLabelCommand(tool, tool->labelProgram, "/dev/X", "My Disk", argv, 8);
  if (count == 0) {
    return @"(kernel)";
  }
  for (int i = 0; i < count; i++) {
    [words addObject:[NSString stringWithUTF8String:argv[i]]];
  }
  return [words componentsJoinedByString:@"|"];
}

static NSString *Label(NSString *name, NSString *type, GWSystem system)
{
  return GWVolumeLabelForName(name, type, system);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-PLAT-611 one program per file system and system")
  PASS([Command("ext4", GWSystemLinux) isEqual:@"e2label|/dev/X|My Disk"] &&
           [Command("ext2", GWSystemLinux) isEqual:@"e2label|/dev/X|My Disk"],
       "ext2, 3 and 4 through e2label on Linux");
  PASS([Command("vfat", GWSystemLinux) isEqual:@"fatlabel|/dev/X|My Disk"],
       "FAT through fatlabel, which also writes the root directory's label entry");
  PASS([Command("exfat", GWSystemLinux) isEqual:@"exfatlabel|/dev/X|My Disk"] &&
           [Command("ntfs3", GWSystemLinux) isEqual:@"ntfslabel|/dev/X|My Disk"] &&
           [Command("f2fs", GWSystemLinux) isEqual:@"f2fslabel|/dev/X|My Disk"],
       "exFAT, NTFS and F2FS through their own programs");
  PASS([Command("btrfs", GWSystemLinux) isEqual:@"(kernel)"] &&
           [Command("xfs", GWSystemLinux) isEqual:@"(kernel)"],
       "btrfs and XFS are renamed by the kernel while mounted, since xfs_admin splits at spaces");
  PASS([Command("ufs", GWSystemFreeBSD) isEqual:@"tunefs|-L|My Disk|/dev/X"] &&
           [Command("msdosfs", GWSystemFreeBSD) isEqual:@"fatlabel|/dev/X|My Disk"] &&
           [Command("ext2fs", GWSystemFreeBSD) isEqual:@"e2label|/dev/X|My Disk"],
       "FreeBSD: UFS through tunefs -L, FAT through fatlabel, ext through e2label");
  PASS([Command("vfat", GWSystemFreeBSD) isEqual:@"(none)"] &&
           [Command("msdosfs", GWSystemLinux) isEqual:@"(none)"] &&
           [Command("ufs", GWSystemLinux) isEqual:@"(none)"],
       "an entry holds only on its own system");
  const char *never[] = { "iso9660", "udf",  "cd9660",     "hfsplus", "zfs", "tmpfs",
                          "nfs4",    "cifs", "fuse.sshfs", "fuseblk", "",    "ffs" };
  GWSystem systems[] = { GWSystemLinux, GWSystemFreeBSD, GWSystemOpenBSD, GWSystemNetBSD };
  BOOL none = YES;
  for (size_t i = 0; i < sizeof(never) / sizeof(never[0]); i++) {
    for (size_t s = 0; s < 4; s++) {
      none = none && GWFileSystemToolFor(never[i], On(systems[s])) == NULL;
    }
  }
  PASS(none, "read-only media, HFS+, ZFS pools, shares and FUSE file systems get no rename");
  PASS(GWFileSystemToolFor("msdos", On(GWSystemOpenBSD)) == NULL &&
           GWFileSystemToolFor("ffs", On(GWSystemOpenBSD)) == NULL &&
           GWFileSystemToolFor("ext4", On(GWSystemOpenBSD)) == NULL,
       "OpenBSD has none: FFS keeps no label and no label can be read back");
  PASS(GWFileSystemToolFor(NULL, On(GWSystemLinux)) == NULL, "no type, no entry");
  END_SET("S-PLAT-611 one program per file system and system")

  START_SET("S-PLAT-611 the helper's last check of a label")
  const GWFileSystemTool *fat = GWFileSystemToolFor("vfat", On(GWSystemLinux));
  const GWFileSystemTool *exfat = GWFileSystemToolFor("exfat", On(GWSystemLinux));
  const GWFileSystemTool *ufs = GWFileSystemToolFor("ufs", On(GWSystemFreeBSD));
  const GWFileSystemTool *ext = GWFileSystemToolFor("ext4", On(GWSystemLinux));
  PASS(GWLabelIsValid(fat, "MY DISK") && !GWLabelIsValid(fat, "My Disk") &&
           !GWLabelIsValid(fat, "A.B") && !GWLabelIsValid(fat, "\xC3\x84") &&
           !GWLabelIsValid(fat, "TWELVE CHARS"),
       "FAT: capitals, no dot, ASCII, 11 bytes");
  PASS(GWLabelIsValid(ufs, "My_Disk-1.0") && !GWLabelIsValid(ufs, "My Disk"),
       "UFS: letters, digits, underscore, hyphen and dot only");
  /* Five characters beyond the BMP are ten units; with one more they are 11. */
  PASS(GWLabelIsValid(exfat, "\xF0\x9F\x98\x80\xF0\x9F\x98\x80\xF0\x9F\x98\x80\xF0\x9F\x98\x80"
                             "\xF0\x9F\x98\x80z") &&
           !GWLabelIsValid(exfat, "\xF0\x9F\x98\x80\xF0\x9F\x98\x80\xF0\x9F\x98\x80"
                                  "\xF0\x9F\x98\x80\xF0\x9F\x98\x80\xF0\x9F\x98\x80"),
       "exFAT counts UTF-16 units: 21 bytes fit, 12 units do not");
  PASS(GWLabelIsValid(ext, "Urlaub 2026 \xC3\x84\xC3\x84") &&
           !GWLabelIsValid(ext, "Urlaub 2026 \xC3\x84\xC3\x84\xC3\x84"),
       "ext counts UTF-8 bytes: 16 fit, 18 do not");
  PASS(!GWLabelIsValid(ext, "") && !GWLabelIsValid(ext, "-L") && !GWLabelIsValid(ext, "a\nb") &&
           !GWLabelIsValid(ext, "a\x7f"),
       "empty, a leading hyphen and control characters are refused everywhere");
  END_SET("S-PLAT-611 the helper's last check of a label")

  START_SET("S-PLAT-611 a name is shaped to what the file system takes")
  PASS([Label(@"Fotos", @"vfat", GWSystemLinux) isEqual:@"FOTOS"],
       "FAT names are capitals, as other systems write them");
  PASS([Label(@"B\u00fccher+Ordner", @"vfat", GWSystemLinux) isEqual:@"BUCHER_ORDN"],
       "FAT loses accents and the characters it forbids, and is cut at 11");
  PASS([Label(@"\u65e5\u672c", @"vfat", GWSystemLinux) isEqual:@"__"],
       "a character with no ASCII form becomes an underscore on FAT");
  PASS([Label(@"Urlaubsfotos 2026 Sommer", @"ext4", GWSystemLinux) isEqual:@"Urlaubsfotos 202"],
       "ext is cut at 16 bytes");
  PASS([Label(@"\u00c4\u00c4\u00c4\u00c4\u00c4\u00c4\u00c4\u00c4\u00c4", @"ext4", GWSystemLinux)
           isEqual:@"\u00c4\u00c4\u00c4\u00c4\u00c4\u00c4\u00c4\u00c4"],
       "never inside a character");
  PASS([Label(@"Mein Laufw Disk", @"exfat", GWSystemLinux) isEqual:@"Mein Laufw"] &&
           [Label(@"Ein ganz langer Name f\u00fcr NTFS-Platten", @"ntfs3", GWSystemLinux)
               isEqual:@"Ein ganz langer Name f\u00fcr NTFS-Pl"],
       "exFAT is cut at 11 and NTFS at 32 units, and a space left at the end goes");
  PASS([Label(@"Datensicherung", @"xfs", GWSystemLinux) isEqual:@"Datensicheru"],
       "XFS is cut at 12 bytes");
  PASS([Label(@"Meine B\u00fccher", @"ufs", GWSystemFreeBSD) isEqual:@"Meine_Bucher"],
       "UFS turns what tunefs refuses into underscores");
  PASS([Label(@"-rf", @"ext4", GWSystemLinux) isEqual:@"_rf"] &&
           [Label(@"a\tb", @"ext4", GWSystemLinux) isEqual:@"ab"],
       "a leading hyphen and control characters are never written");
  PASS([Label(@"Disk", @"ext4", GWSystemLinux) isEqual:@"Disk"] &&
           [Label(@"  Disk  ", @"ext4", GWSystemLinux) isEqual:@"Disk"],
       "a name that fits is kept, without spaces around it");
  PASS(Label(@"   ", @"ext4", GWSystemLinux) == nil &&
           Label(@"X", @"iso9660", GWSystemLinux) == nil &&
           Label(@"X", @"ext4", GWSystemOpenBSD) == nil,
       "no label for an empty name or a file system that takes none");
  NSArray *names = @[
    @"Fotos", @"-x", @"a.b,c;d", @"\U0001F600\U0001F600\U0001F600\U0001F600\U0001F600\U0001F600",
    @"\u00c4rger mit \u00dcmlauten und \u00df", @"   x   ", @"a/b\\c", @"\u65e5\u672c\u8a9e"
  ];
  NSArray *types = @[ @"ext4", @"vfat", @"exfat", @"ntfs3", @"f2fs", @"btrfs", @"xfs" ];
  BOOL valid = YES;
  for (NSString *type in types) {
    const GWFileSystemTool *tool = GWFileSystemToolFor([type UTF8String], On(GWSystemLinux));
    for (NSString *name in names) {
      NSString *label = Label(name, type, GWSystemLinux);
      valid = valid && label != nil && GWLabelIsValid(tool, [label UTF8String]);
    }
  }
  for (NSString *name in names) {
    NSString *label = Label(name, @"ufs", GWSystemFreeBSD);
    valid = valid &&
            GWLabelIsValid(GWFileSystemToolFor("ufs", On(GWSystemFreeBSD)), [label UTF8String]);
  }
  PASS(valid, "whatever the name, its shaped label passes the helper's check");
  END_SET("S-PLAT-611 a name is shaped to what the file system takes")

  [pool release];
  return 0;
}
