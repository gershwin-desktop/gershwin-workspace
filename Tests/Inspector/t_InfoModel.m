/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#include "../../Inspector/InfoModel.m"
#import "FSNAlias.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gwinfo-%d", (int)getpid()]];
  NSString *file = [root stringByAppendingPathComponent:@"a.txt"];
  NSString *dir = [root stringByAppendingPathComponent:@"folder"];
  NSString *link = [root stringByAppendingPathComponent:@"link"];
  unsigned long long capacity = 0, available = 0;
  InfoModel *m;

  [fm removeItemAtPath:root error:NULL];
  [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];
  [[NSMutableData dataWithLength:42] writeToFile:file atomically:NO];
  [fm createSymbolicLinkAtPath:link withDestinationPath:@"a.txt" error:NULL];

  /* Access from the mode bits of each class. */
  PASS([InfoModel accessInPermissions:0644 forClass:InfoClassOwner] == InfoAccessReadWrite,
       "rw- is Read & Write");
  PASS([InfoModel accessInPermissions:0644 forClass:InfoClassGroup] == InfoAccessReadOnly,
       "r-- is Read only");
  PASS([InfoModel accessInPermissions:0602 forClass:InfoClassOthers] == InfoAccessWriteOnly,
       "-w- is Write only");
  PASS([InfoModel accessInPermissions:0640 forClass:InfoClassOthers] == InfoAccessNone,
       "--- is No Access");

  /* Changing one class leaves the others and the special bits alone. */
  PASS([InfoModel permissions:04644
                   withAccess:InfoAccessNone
                     forClass:InfoClassGroup
                  isDirectory:NO] == 04604,
       "a file's group loses read only");
  PASS([InfoModel permissions:0755
                   withAccess:InfoAccessReadWrite
                     forClass:InfoClassOthers
                  isDirectory:NO] == 0757,
       "a program keeps its execute bit");
  PASS([InfoModel permissions:0700
                   withAccess:InfoAccessReadOnly
                     forClass:InfoClassGroup
                  isDirectory:YES] == 0750,
       "a readable folder can be opened");
  PASS([InfoModel permissions:0755
                   withAccess:InfoAccessNone
                     forClass:InfoClassOthers
                  isDirectory:YES] == 0750,
       "a folder without access cannot be opened");
  PASS([InfoModel permissions:0700
                   withAccess:InfoAccessWriteOnly
                     forClass:InfoClassOthers
                  isDirectory:YES] == 0703,
       "a drop box takes files");

  PASS([InfoModel modelForPath:[root stringByAppendingPathComponent:@"missing"]] == nil,
       "nothing is described where nothing is");

  m = [InfoModel modelForPath:file];
  PASS(m != nil && ![m isDirectory] && [m fileSize] == 42, "a file and its size");
  PASS([[m owner] isEqualToString:NSUserName()], "the creator owns the file");
  PASS([m userCanChangePermissions], "the owner may change permissions");
  PASS([m modificationDate] != nil, "a file has a modification date");
  PASS([m setAccess:InfoAccessReadOnly forClass:InfoClassOthers error:NULL] &&
           ([m permissions] & 07) == 04,
       "access is written to the file");
  PASS([m userAccess] == InfoAccessReadWrite, "the owner can read and write");

  m = [InfoModel modelForPath:link];
  PASS([m isSymbolicLink] && [[m linkDestination] isEqualToString:@"a.txt"],
       "a link is described, not followed");

  m = [InfoModel modelForPath:dir];
  PASS([m isDirectory] && ![m isVolumeRoot], "a folder is not a volume");
  PASS(![InfoModel getCapacity:&capacity available:&available ofVolumeAtPath:dir],
       "a folder has no capacity of its own");
  PASS([InfoModel getCapacity:&capacity available:&available ofVolumeAtPath:@"/"] && capacity > 0 &&
           available <= capacity,
       "the root is a volume with a capacity");

  PASS_EQUAL([InfoModel formatDescriptionForFileSystemType:@"vfat"], @"MS-DOS (FAT)",
             "a FAT disk is named as people know the format");
  PASS_EQUAL([InfoModel formatDescriptionForFileSystemType:@"msdosfs"], @"MS-DOS (FAT)",
             "whichever system's name for it the mount table uses");
  PASS_EQUAL([InfoModel formatDescriptionForFileSystemType:@"ext4"], @"ext4 (Journaled)",
             "a journaled format says so");
  PASS_EQUAL([InfoModel formatDescriptionForFileSystemType:@"weirdfs"], @"weirdfs",
             "an unknown type stands as it is");
  PASS([InfoModel formatDescriptionForFileSystemType:nil] == nil,
       "nothing mounted has no format");

  /* An application says which version it is: the short version when it
   * gives one, else the release it was built as. */
  {
    NSString *app = [root stringByAppendingPathComponent:@"Writer.app"];
    NSString *old = [root stringByAppendingPathComponent:@"Old.app"];
    NSString *res;

    res = [app stringByAppendingPathComponent:@"Resources"];
    [fm createDirectoryAtPath:res withIntermediateDirectories:YES attributes:nil error:NULL];
    [@"{ CFBundleShortVersionString = \"2.1\"; ApplicationRelease = 20260101; }"
        writeToFile:[res stringByAppendingPathComponent:@"Info-gnustep.plist"]
         atomically:NO];
    res = [old stringByAppendingPathComponent:@"Resources"];
    [fm createDirectoryAtPath:res withIntermediateDirectories:YES attributes:nil error:NULL];
    [@"{ ApplicationRelease = 20260101; }"
        writeToFile:[res stringByAppendingPathComponent:@"Info-gnustep.plist"]
         atomically:NO];

    PASS_EQUAL([[InfoModel modelForPath:app] applicationVersion], @"2.1",
               "an application gives its short version");
    PASS_EQUAL([[InfoModel modelForPath:old] applicationVersion], @"20260101",
               "or else the release it was built as");
    PASS([[InfoModel modelForPath:dir] applicationVersion] == nil, "a folder has no version");
  }

  /* An alias file is an alias, as a link is, and leads to its original. */
  {
    NSString *alias = [FSNAlias writeAliasFileForPath:file inDirectory:root];

    PASS([[InfoModel modelForPath:alias] isAlias], "an alias file is an alias");
    PASS([[InfoModel modelForPath:link] isAlias], "so is a symbolic link");
    PASS([[InfoModel modelForPath:file] isAlias] == NO, "a plain file is not");
    PASS_EQUAL([[InfoModel modelForPath:alias] originalPath], file,
               "an alias file leads to its original");
    PASS_EQUAL([[InfoModel modelForPath:link] originalPath], @"a.txt", "a link to where it points");
    PASS([[InfoModel modelForPath:file] originalPath] == nil, "a plain file has no original");
  }

  [fm removeFileAtPath:file handler:nil];
  m = [InfoModel modelForPath:dir];
  PASS([[InfoModel modelForPath:root] reload], "reload succeeds while the item is there");

  [fm removeItemAtPath:root error:NULL];
  PASS(![m reload], "reload reports an item that is gone");
  [arp release];
  return 0;
}
