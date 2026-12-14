/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-or-later
 */

/* Octal mode, execute and special bits, the lstat() facts and ACL text of
 * InfoModel, on real temporary files. */
#include "../../Inspector/InfoModel.m"
#import "FSNAlias.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

#ifdef _WIN32
/* No lstat facts, octal mode or special bits on Windows. */
int main(void)
{
  return 0;
}
#else
int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gwinfounix-%d", (int)getpid()]];
  NSString *file = [root stringByAppendingPathComponent:@"script.sh"];
  NSString *sym = [root stringByAppendingPathComponent:@"sym"];
  NSString *dev = @"/dev/null";
  unsigned long mode = 0;
  NSError *error = nil;
  NSDictionary *u;
  InfoModel *m;

  [fm removeItemAtPath:root error:NULL];
  [fm createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:NULL];
  [[NSMutableData dataWithLength:5000] writeToFile:file atomically:NO];
  [fm createSymbolicLinkAtPath:sym withDestinationPath:@"script.sh" error:NULL];
  chmod([file fileSystemRepresentation], 0644);

  /* Octal text. */
  PASS([[InfoModel octalStringForMode:0755] isEqual:@"755"], "755 has three digits");
  PASS([[InfoModel octalStringForMode:0644] isEqual:@"644"], "644 has three digits");
  PASS([[InfoModel octalStringForMode:04755] isEqual:@"4755"], "setuid shows four digits");
  PASS([[InfoModel octalStringForMode:01777] isEqual:@"1777"], "sticky shows four digits");
  PASS([[InfoModel octalStringForMode:007] isEqual:@"007"], "leading zeros stay");
  PASS([[InfoModel octalStringForMode:0100755] isEqual:@"755"], "file type bits are ignored");
  PASS([InfoModel parseOctalMode:@"755" mode:&mode] && mode == 0755, "755 parses");
  PASS([InfoModel parseOctalMode:@"6755" mode:&mode] && mode == 06755, "6755 parses");
  PASS([InfoModel parseOctalMode:@"000" mode:&mode] && mode == 0, "000 parses");
  PASS([InfoModel parseOctalMode:@"75" mode:&mode] == NO, "two digits are refused");
  PASS([InfoModel parseOctalMode:@"77777" mode:&mode] == NO, "five digits are refused");
  PASS([InfoModel parseOctalMode:@"789" mode:&mode] == NO, "8 and 9 are refused");
  PASS([InfoModel parseOctalMode:@"7a5" mode:&mode] == NO, "letters are refused");
  PASS([InfoModel parseOctalMode:@"" mode:&mode] == NO, "empty is refused");
  {
    unsigned long all[] = { 0, 0644, 0755, 04755, 02750, 01777, 07777, 0421 };
    NSUInteger i;
    BOOL ok = YES;

    for (i = 0; i < sizeof(all) / sizeof(all[0]); i++) {
      unsigned long back = 0;

      ok = ok && [InfoModel parseOctalMode:[InfoModel octalStringForMode:all[i]] mode:&back] &&
           back == all[i];
    }
    PASS(ok, "format then parse is the identity, special bits included");
  }

  /* Octal and the access controls say the same thing. */
  PASS([InfoModel accessInPermissions:0640 forClass:InfoClassOwner] == InfoAccessReadWrite &&
           [InfoModel accessInPermissions:0640 forClass:InfoClassGroup] == InfoAccessReadOnly &&
           [InfoModel accessInPermissions:0640 forClass:InfoClassOthers] == InfoAccessNone,
       "640 reads as rw / r / none");
  {
    unsigned long v = 0600;

    v = [InfoModel permissions:v
                    withAccess:InfoAccessReadOnly
                      forClass:InfoClassGroup
                   isDirectory:NO];
    v = [InfoModel permissions:v
                    withAccess:InfoAccessReadOnly
                      forClass:InfoClassOthers
                   isDirectory:NO];
    PASS(v == 0644, "controls rw / r / r give 644");
    PASS([[InfoModel octalStringForMode:v] isEqual:@"644"], "and the field shows 644");
  }

  /* Execute and special bits. */
  PASS([InfoModel mode:0644 withExecute:YES forClass:InfoClassOwner] == 0744, "owner execute on");
  PASS([InfoModel mode:0755 withExecute:NO forClass:InfoClassGroup] == 0745, "group execute off");
  PASS([InfoModel mode:0644 withExecute:YES forClass:InfoClassOthers] == 0645, "others execute on");
  PASS([InfoModel executeInMode:0745 forClass:InfoClassOwner] &&
           [InfoModel executeInMode:0745 forClass:InfoClassOthers] &&
           ![InfoModel executeInMode:0745 forClass:InfoClassGroup],
       "execute is read per class");
  PASS([InfoModel mode:0755 withSpecial:InfoSpecialSetUID enabled:YES] == 04755, "setuid on");
  PASS([InfoModel mode:07755 withSpecial:InfoSpecialSetGID enabled:NO] == 05755, "setgid off");
  PASS([InfoModel mode:0777 withSpecial:InfoSpecialSticky enabled:YES] == 01777, "sticky on");

  /* Applied to a real file. */
  m = [InfoModel modelForPath:file];
  PASS(m != nil && ([m permissions] & 0777) == 0644, "the file starts at 644");
  PASS([m setExecute:YES forClass:InfoClassOwner error:&error] && ([m permissions] & 0777) == 0744,
       "making a script executable for the owner sets 744");
  PASS([m setPermissions:0750 error:&error] && ([m permissions] & 07777) == 0750,
       "the octal path applies 750");
  PASS([m setSpecial:InfoSpecialSetGID enabled:YES error:&error] &&
           ([m permissions] & 07777) == 02750,
       "setgid is applied and read back");
  PASS([m setSpecial:InfoSpecialSticky enabled:YES error:&error] &&
           ([m permissions] & 01000) != 0,
       "sticky is applied and read back");
  PASS([m setPermissions:0644 error:&error] && ([m permissions] & 07777) == 0644,
       "special bits are cleared by 644");

  /* lstat() facts. */
  {
    struct stat st;

    PASS(lstat([file fileSystemRepresentation], &st) == 0, "lstat works");
    u = [InfoModel unixInfoForPath:file error:&error];
    PASS(u != nil, "unix info of a file");
    PASS([[u objectForKey:InfoUnixInode] unsignedLongLongValue] == (unsigned long long)st.st_ino,
         "inode");
    PASS([[u objectForKey:InfoUnixDeviceMajor] unsignedLongLongValue] ==
                 (unsigned long long)major(st.st_dev) &&
             [[u objectForKey:InfoUnixDeviceMinor] unsignedLongLongValue] ==
                 (unsigned long long)minor(st.st_dev),
         "device major and minor");
    PASS([[u objectForKey:InfoUnixLinkCount] unsignedLongLongValue] == 1, "one link");
    PASS([[u objectForKey:InfoUnixSize] unsignedLongLongValue] == 5000, "size in bytes");
    PASS([[u objectForKey:InfoUnixAllocatedBytes] unsignedLongLongValue] ==
             (unsigned long long)st.st_blocks * 512,
         "allocated bytes are blocks times 512");
    PASS([[u objectForKey:InfoUnixBlockSize] unsignedLongLongValue] ==
             (unsigned long long)st.st_blksize,
         "preferred block size");
    PASS([u objectForKey:InfoUnixRdevMajor] == nil, "a plain file has no rdev");
    PASS([u objectForKey:InfoUnixLinkTarget] == nil, "a plain file has no link target");
    PASS(fabs([[u objectForKey:InfoUnixModifyTime] timeIntervalSince1970] - (double)st.st_mtim.tv_sec) < 1.0,
         "modification time");
    PASS([u objectForKey:InfoUnixAccessTime] != nil && [u objectForKey:InfoUnixChangeTime] != nil,
         "access and change time");
    PASS([fm createFileAtPath:[root stringByAppendingPathComponent:@"b"] contents:nil attributes:nil],
         "second file");
    link([file fileSystemRepresentation], [[root stringByAppendingPathComponent:@"hard"]
                                            fileSystemRepresentation]);
    u = [InfoModel unixInfoForPath:file error:&error];
    PASS([[u objectForKey:InfoUnixLinkCount] unsignedLongLongValue] == 2, "a hard link counts");
  }
  u = [InfoModel unixInfoForPath:sym error:&error];
  PASS([[u objectForKey:InfoUnixLinkTarget] isEqual:@"script.sh"], "symlink target is read");
  u = [InfoModel unixInfoForPath:dev error:&error];
  PASS([u objectForKey:InfoUnixRdevMajor] != nil && [u objectForKey:InfoUnixRdevMinor] != nil,
       "a device file has major and minor");
  {
    struct stat st;

    stat("/dev/null", &st);
    PASS([[u objectForKey:InfoUnixRdevMinor] unsignedLongLongValue] == (unsigned long long)minor(st.st_rdev),
         "rdev minor of /dev/null");
  }
  error = nil;
  u = [InfoModel unixInfoForPath:[root stringByAppendingPathComponent:@"nope"] error:&error];
  PASS(u == nil && error != nil, "a missing item is an error");
#if defined(__FreeBSD__) || defined(__NetBSD__)
  PASS([[InfoModel unixInfoForPath:file error:NULL] objectForKey:InfoUnixBirthTime] != nil,
       "birth time on BSD");
#endif

#if defined(__linux__) && defined(STATX_BTIME)
  {
    struct statx sx;

    if (statx(AT_FDCWD, [file fileSystemRepresentation], AT_SYMLINK_NOFOLLOW, STATX_BTIME, &sx) == 0 &&
        (sx.stx_mask & STATX_BTIME) != 0) {
      u = [InfoModel unixInfoForPath:file error:NULL];
      PASS([u objectForKey:InfoUnixBirthTime] != nil, "birth time is shown when statx has one");
    }
    else {
      NSLog(@"statx has no birth time here; skipping");
    }
  }
#endif

  /* A link target that is not UTF-8 is shown, not a crash. */
  {
    NSString *latin = [root stringByAppendingPathComponent:@"latin1"];
    const char *target = "caf\xe9";

    symlink(target, [latin fileSystemRepresentation]);
    error = nil;
    u = [InfoModel unixInfoForPath:latin error:&error];
    PASS(u != nil || error != nil, "a Latin-1 link target does not raise");
  }

#ifdef INFO_HAS_ACL
  {
    NSString *text = nil;
    NSString *text2 = nil;
    NSString *again = nil;
    NSString *extended = @"user::rw-\nuser:1:r--\ngroup::r--\nmask::r--\nother::r--\n";
    BOOL trivial = NO;
    BOOL ok;
    BOOL ok2;

    m = [InfoModel modelForPath:file];
    ok = [m getACLText:&text trivial:&trivial error:&error];
    if (ok == NO) {
      /* A file system mounted without ACLs: nothing to round trip. */
      NSLog(@"ACL unavailable here (%@); skipping ACL round trip", error);
    }
    else {
      PASS(trivial && [text length] > 0, "a fresh file has only base entries");
      ok = [m setACLText:extended error:&error];
      PASS(ok, "an extended ACL is set");
      ok2 = [m getACLText:&text2 trivial:&trivial error:&error];
      PASS(ok2 && trivial == NO, "the ACL is not trivial now");
      ok2 = [m setACLText:text2 error:&error] && [m getACLText:&again trivial:&trivial error:NULL];
      PASS(ok2 && [again isEqual:text2], "text round trip is stable");
      error = nil;
      ok = [m setACLText:@"this is not an acl" error:&error];
      PASS(ok == NO && error != nil, "garbage is refused with an error");
      ok = [m setACLText:text error:&error];
      ok2 = [m getACLText:&again trivial:&trivial error:NULL];
      PASS(ok && ok2 && trivial, "restoring the base entries is trivial again");
    }
    m = [InfoModel modelForPath:sym];
    error = nil;
    ok = [m getACLText:&text trivial:&trivial error:&error];
    PASS(ok == NO && error != nil, "a symbolic link has no ACL to show");
  }
#endif

  [fm removeItemAtPath:root error:NULL];
  [arp release];
  return 0;
}
#endif
