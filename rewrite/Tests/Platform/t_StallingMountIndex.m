/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The question the stall guard asks before every file system call
 * (S-PLAT-614): answered without looking at the path when no volume can
 * stop answering, and with one walk of the mount table for each folder
 * otherwise; an answer never outlives the table it was read from. */

#import "GWVolumes.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

static NSString *const LocalTable = @"/dev/sda1 / ext4 rw 0 0\n"
                                    @"proc /proc proc rw 0 0\n"
                                    @"/dev/sdb1 /media/stick vfat rw 0 0\n";
static NSString *const ShareTable = @"/dev/sda1 / ext4 rw 0 0\n"
                                    @"/dev/sdb1 /media/stick vfat rw 0 0\n"
                                    @"x:/export /mnt/share fuse.sshfs rw 0 0\n"
                                    @"/dev/sdc1 /mnt/share/local ext4 rw 0 0\n"
                                    @"server:/home /net/home nfs4 rw 0 0\n";

/* The rule as it was: the owning entry, judged for each path. */
static NSString *Plain(NSString *path, NSArray *entries)
{
  GWMountEntry *entry = GWMountEntryOwningPath(path, entries);
  if (entry == nil || [[entry mountPoint] isEqual:@"/"] ||
      ([entry fuseProgram] == nil && ![[entry fileSystemType] hasPrefix:@"nfs"])) {
    return nil;
  }
  return [entry mountPoint];
}

int main(void)
{
  NSAutoreleasePool *pool = [[NSAutoreleasePool alloc] init];
  NSArray *local = [GWMountEntry entriesFromTable:LocalTable];
  NSArray *shares = [GWMountEntry entriesFromTable:ShareTable];
  GWStallingMountIndex *index;
  NSUInteger i;

  START_SET("S-PLAT-614 no volume can stall")
  index = [[[GWStallingMountIndex alloc] initWithEntries:local] autorelease];
  BOOL allNil = YES;
  for (i = 0; i < 1000; i++) {
    NSString *path = [NSString stringWithFormat:@"/home/ada/folder%lu/file", (unsigned long)i];
    allNil = allNil && [index mountPointOfPath:path] == nil;
  }
  PASS(allNil && [index mountPointOfPath:@"/media/stick/a"] == nil, "no path can stall");
  PASS([index walks] == 0, "and the table is not walked for any of them (%lu walks)",
       (unsigned long)[index walks]);
  END_SET("S-PLAT-614 no volume can stall")

  START_SET("S-PLAT-614 the same answers as the plain rule")
  index = [[[GWStallingMountIndex alloc] initWithEntries:shares] autorelease];
  NSArray *paths = @[
    @"/",
    @"/etc",
    @"/mnt",
    @"/mnt/share",
    @"/mnt/share/",
    @"/mnt/share/a",
    @"/mnt/share/a/b",
    @"/mnt/shared",
    @"/mnt/share/local",
    @"/mnt/share/local/x",
    @"/mnt/share/locals",
    @"/mnt/share/local/x/y",
    @"/net/home",
    @"/net/home/ada",
    @"/net/home/ada/file",
    @"/net",
    @"/media/stick/a",
    @"relative",
    @"",
    @"/mnt/share/a",
    @"/mnt/other"
  ];
  BOOL same = YES;
  for (NSString *path in paths) {
    NSString *want = Plain(path, shares), *got = [index mountPointOfPath:path];
    if (!(want == got || [want isEqual:got])) {
      same = NO;
      NSLog(@"%@: %@ instead of %@", path, got, want);
    }
  }
  PASS(same, "every path gets the answer of the owning entry");
  PASS_EQUAL([index mountPointOfPath:@"/mnt/share/a"], @"/mnt/share",
             "a file on a share can stall");
  PASS([index mountPointOfPath:@"/mnt/share/local/x"] == nil,
       "a local volume mounted inside a share cannot");
  END_SET("S-PLAT-614 the same answers as the plain rule")

  START_SET("S-PLAT-614 one walk for a folder")
  index = [[[GWStallingMountIndex alloc] initWithEntries:shares] autorelease];
  BOOL allShare = YES;
  for (i = 0; i < 1000; i++) {
    NSString *path = [NSString stringWithFormat:@"/mnt/share/big/file%lu", (unsigned long)i];
    allShare = allShare && [[index mountPointOfPath:path] isEqual:@"/mnt/share"];
  }
  PASS(allShare, "a thousand files of one folder on a share can stall");
  PASS([index walks] == 1, "after one walk of the table (%lu walks)", (unsigned long)[index walks]);
  for (i = 0; i < 1000; i++) {
    [index mountPointOfPath:[NSString stringWithFormat:@"/home/ada/file%lu", (unsigned long)i]];
  }
  PASS([index walks] == 2, "and one more for a local folder (%lu walks)",
       (unsigned long)[index walks]);
  END_SET("S-PLAT-614 one walk for a folder")

  START_SET("S-PLAT-614 an answer does not outlive its table")
  index = [[[GWStallingMountIndex alloc] initWithEntries:local] autorelease];
  PASS([index mountPointOfPath:@"/mnt/share/a"] == nil, "before the mount the folder is local");
  /* What GWStallingMountPointOfPath does when the system reports a change. */
  index = [[[GWStallingMountIndex alloc] initWithEntries:shares] autorelease];
  PASS_EQUAL([index mountPointOfPath:@"/mnt/share/a"], @"/mnt/share",
             "the index of the new table knows the share");
  index = [[[GWStallingMountIndex alloc] initWithEntries:local] autorelease];
  PASS([index mountPointOfPath:@"/mnt/share/a"] == nil, "and the one after the unmount forgot it");
  END_SET("S-PLAT-614 an answer does not outlive its table")

  [pool release];
  return 0;
}
