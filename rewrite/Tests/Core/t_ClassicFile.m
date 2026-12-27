/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Classic files: type and creator in each form they are kept in, what Blue
 * is given to open, disk images and the icon an application carries. */

#import "CoreTestSupport.h"
#import "GSFileMetadata.h"
#import "GWAlias.h"
#import "GWArchiving.h"
#import "GWClassicFile.h"
#import "GWHiddenPolicy.h"
#import "Testing.h"
#include <string.h>

static NSData *Info(const char *type, unsigned flags)
{
  unsigned char bytes[32] = { 0 };
  memcpy(bytes, type, 4);
  memcpy(bytes + 4, "ttxt", 4);
  bytes[8] = (unsigned char)(flags >> 8);
  bytes[9] = (unsigned char)flags;
  return [NSData dataWithBytes:bytes length:32];
}

static NSString *File(NSString *folder, NSString *name, NSString *content)
{
  NSString *path = [folder stringByAppendingPathComponent:name];
  [content writeToFile:path atomically:NO encoding:NSISOLatin1StringEncoding error:NULL];
  return path;
}

static void Helper(NSString *path, NSString *kind, NSData *data)
{
  NSString *helper = GWClassicHelperPath(path, kind);
  [[NSFileManager defaultManager] createDirectoryAtPath:[helper stringByDeletingLastPathComponent]
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  [data writeToFile:helper atomically:NO];
}

static NSString *Image(NSString *folder, NSString *name, NSUInteger size,
                       NSDictionary *bytesAtOffsets)
{
  NSMutableData *data = [NSMutableData dataWithLength:size];
  for (NSNumber *offset in bytesAtOffsets) {
    NSData *bytes = [bytesAtOffsets objectForKey:offset];
    [data replaceBytesInRange:NSMakeRange([offset unsignedIntegerValue], [bytes length])
                    withBytes:[bytes bytes]];
  }
  NSString *path = [folder stringByAppendingPathComponent:name];
  [data writeToFile:path atomically:NO];
  return path;
}

static NSData *Bytes(const char *text, NSUInteger length)
{
  return [NSData dataWithBytes:text length:length];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *dir = MakeTempFolder();

  START_SET("type and creator")
  NSString *helper = File(dir, @"Helper App", @"data");
  Helper(helper, @".finf", Info("APPL", 0));
  PASS(GWClassicRoleOfFile(helper) == GWClassicRoleApplication, "APPL in .finf is an application");

  NSString *sidecar = File(dir, @"Read Me", @"text");
  NSData *ad = [GWAlias appleDoubleWithFinderInfo:Info("TEXT", 0) resourceFork:nil];
  [ad writeToFile:[dir stringByAppendingPathComponent:@"._Read Me"] atomically:NO];
  PASS(GWClassicRoleOfFile(sidecar) == GWClassicRoleDocument, "TEXT in ._ is a document");

  NSString *plain = File(dir, @"notes", @"hello");
  PASS(GWClassicRoleOfFile(plain) == GWClassicRoleNone, "a file with no metadata is native");
  Helper(plain, @".finf", Info("\0\0\0\0", 0x0100));
  PASS(GWClassicRoleOfFile(plain) == GWClassicRoleNone, "a position without a type is not classic");
  Helper(plain, @".finf", Info("????", 0));
  PASS(GWClassicRoleOfFile(plain) == GWClassicRoleNone, "an unknown type is not classic");
  Helper(plain, @".finf", Info("fdrp", 0x8000));
  PASS(GWClassicRoleOfFile(plain) == GWClassicRoleNone, "an alias is the file manager's");

  NSString *script = File(dir, @"tool", @"#!/bin/sh\n");
  Helper(script, @".finf", Info("TEXT", 0));
  PASS(GWClassicRoleOfFile(script) == GWClassicRoleNone, "a script is never hijacked");
  NSString *program = File(dir, @"program", @"\177ELF....");
  Helper(program, @".finf", Info("APPL", 0));
  PASS(GWClassicRoleOfFile(program) == GWClassicRoleNone, "a program is never hijacked");
  PASS(GWClassicRoleOfFile(dir) == GWClassicRoleNone, "a folder is no classic file");
  PASS([GWHiddenPolicy isAlwaysHiddenName:@".rsrc"] && [GWHiddenPolicy isAlwaysHiddenName:@".finf"],
       "the helper folders are always hidden");
  END_SET("type and creator")

  START_SET("disk images")
  NSDictionary *hfs = @{@1024 : Bytes("BD", 2)};
  PASS(GWIsClassicDiskImage(Image(dir, @"a.dsk", 4096, hfs)), "a plain HFS volume");
  PASS(GWIsClassicDiskImage(Image(dir, @"a.img", 4096, hfs)), "HFS in a .img");
  PASS(!GWIsClassicDiskImage(Image(dir, @"a.bin", 4096, hfs)), "other names are left alone");
  PASS(!GWIsClassicDiskImage(Image(dir, @"b.img", 4096, @{})), "no HFS volume");
  NSDictionary *hybrid = @{@1024 : Bytes("BD", 2), @32769 : Bytes("CD001", 5)};
  PASS(!GWIsClassicDiskImage(Image(dir, @"h.iso", 40000, hybrid)), "a hybrid .iso stays native");
  PASS(GWIsClassicDiskImage(Image(dir, @"h.toast", 40000, hybrid)), "a hybrid .toast is classic");
  NSDictionary *partitioned =
      @{@0 : Bytes("ER", 2),
        @512 : Bytes("PM\0\0\0\0\0\1", 8),
        @560 : Bytes("Apple_HFS", 9)};
  PASS(GWIsClassicDiskImage(Image(dir, @"p.toast", 4096, partitioned)), "a partitioned volume");
  NSDictionary *diskCopy =
      @{@0 : Bytes("\4Disk", 5),
        @82 : Bytes("\1\0", 2),
        @(84 + 1024) : Bytes("BD", 2)};
  PASS(GWIsClassicDiskImage(Image(dir, @"c.img", 4096, diskCopy)), "a DiskCopy 4.2 image");
  END_SET("disk images")

  START_SET("archives")
  PASS(GWIsClassicArchive(File(dir, @"a.sit", @"x")) &&
           GWIsClassicArchive(File(dir, @"a.hqx", @"x")) &&
           GWIsClassicArchive(File(dir, @"a.cpt", @"x")),
       "StuffIt, BinHex and Compact Pro by name");
  NSMutableData *mac = [NSMutableData dataWithLength:128];
  [mac replaceBytesInRange:NSMakeRange(1, 1) withBytes:"\1"];
  [mac replaceBytesInRange:NSMakeRange(2, 1) withBytes:"a"];
  [mac replaceBytesInRange:NSMakeRange(86, 1) withBytes:"\1"];
  NSString *binary = [dir stringByAppendingPathComponent:@"m.bin"];
  [mac writeToFile:binary atomically:NO];
  PASS(GWIsClassicArchive(binary), "a MacBinary .bin");
  PASS(!GWIsClassicArchive(File(dir, @"firmware.bin", @"some bytes")), "any other .bin is left");
  PASS(GWIsClassicArchive(File(dir, @"s.sea", @"SIT!rest")), "a .sea with its archive inside");
  PASS(!GWIsClassicArchive(File(dir, @"t.sea", @"nothing")), "a .sea that is only a program");
  NSString *typed = File(dir, @"Untitled", @"x");
  Helper(typed, @".finf", Info("SITD", 0));
  PASS(GWIsClassicArchive(typed), "a StuffIt file told by its type");
  PASS(GWArchiveKindOfPath(typed) == GWArchiveKindClassic, "Extract is offered for it");
  PASS_EQUAL(GWArchiveFolderName(@"/x/Game.sit.hqx"), @"Game", "both suffixes go");

  const char json[] = "{\"lsarContents\":[{\"XADFileName\":\"D\",\"XADIsDirectory\":1},"
                      "{\"XADFileName\":\"D/a\",\"XADFileType\":1413830740,"
                      "\"XADFileCreator\":1953790068},{\"XADFileName\":\"D/b\"}]}";
  BOOL encrypted = NO;
  NSString *unsafe = nil;
  NSDictionary *members =
      GWClassicArchiveMembers(Bytes(json, sizeof(json) - 1), &encrypted, &unsafe);
  PASS([members count] == 2 && memcmp([[members objectForKey:@"D/a"] bytes], "TEXTttxt", 8) == 0 &&
           [[members objectForKey:@"D/b"] length] == 0,
       "the listing gives each file its type");
  const char out[] = "{\"lsarContents\":[{\"XADFileName\":\"../a\"}]}";
  PASS(GWClassicArchiveMembers(Bytes(out, sizeof(out) - 1), &encrypted, &unsafe) == nil &&
           [unsafe isEqualToString:@"../a"],
       "a member that leaves the folder is refused");
  const char locked[] = "{\"lsarContents\":[{\"XADFileName\":\"a\",\"XADIsEncrypted\":1}]}";
  PASS(GWClassicArchiveMembers(Bytes(locked, sizeof(locked) - 1), &encrypted, &unsafe) == nil &&
           encrypted,
       "a password is told");
  END_SET("archives")

  START_SET("resource fork files")
  NSData * (^fork)(NSArray *) = ^(NSArray *resources) {
    return [GSFileMetadata resourceForkWithResources:resources];
  };
  NSData * (^code)(int, NSUInteger) = ^(int ident, NSUInteger size) {
    return (NSData *)[GSFileMetadata resourceEntryWithType:'CODE'
                                                resourceID:ident
                                                      data:[NSMutableData dataWithLength:size]];
  };
  NSData *classic68 = fork(@[ code(0, 16), code(1, 8000) ]);
  unsigned char list[76] = { 0 };
  list[31] = 1;
  memcpy(list + 32, "pwpc", 4);
  list[73] = 44;
  id fragments = [GSFileMetadata resourceEntryWithType:'cfrg'
                                            resourceID:0
                                                  data:[NSData dataWithBytes:list length:76]];
  NSData *powerpc = fork(@[ code(0, 16), code(1, 200), fragments ]);
  NSData *fat = fork(@[ code(0, 16), code(1, 9000), fragments ]);
  NSData *pictures = fork(@[ [GSFileMetadata resourceEntryWithType:'PICT'
                                                        resourceID:128
                                                              data:Bytes("p", 1)] ]);
  NSData *got = nil;
  NSData *info = nil;
  PASS(GWClassicForkFile(classic68, &got, &info) && info == nil, "a plain fork dump");
  NSData *pair = [GWAlias appleDoubleWithFinderInfo:Info("APPL", 0) resourceFork:classic68];
  PASS(GWClassicForkFile(pair, &got, &info) && [got isEqual:classic68] && [info length] == 32,
       "an AppleDouble file");
  PASS(!GWClassicForkFile(Bytes("not a fork at all, just some words in a file here", 48), &got,
                          &info),
       "a text file is no fork");
  PASS(GWClassicForkIsApplication(classic68, nil) && !GWClassicForkIsApplication(pictures, nil),
       "code makes an application");
  PASS_EQUAL(GWClassicResourceTypes(pictures), (@{@"PICT" : @1}), "its contents are counted");
  NSString *owner = File(dir, @"Owner", @"data");
  PASS_EQUAL(GWClassicForkOwner(File(dir, @"Owner.rsrc", @"")), owner, "the file beside it");
  PASS(GWClassicForkOwner(File(dir, @"Alone.rsrc", @"")) == nil, "no file beside it");

  BOOL (^needs)(NSString *, NSData *) = ^(NSString *name, NSData *resources) {
    NSString *program = File(dir, name, @"code");
    Helper(program, @".rsrc", resources);
    return GWClassicNeedsPowerPC(program);
  };
  PASS(needs(@"ppc", powerpc), "a PowerPC program with a 68k stub");
  PASS(!needs(@"m68k", classic68), "a 68k program");
  PASS(!needs(@"fat", fat), "a fat program");
  END_SET("resource fork files")

  START_SET("environment")
  NSArray *all = @[ @"BasiliskII", @"MiniVMac", @"Previous", @"SheepRazor" ];
  PASS_EQUAL(GWClassicBackendOverride(YES, @"BasiliskII", all), @"SheepRazor",
             "a PowerPC program leaves a 68k system");
  PASS(GWClassicBackendOverride(NO, @"BasiliskII", all) == nil, "a 68k program stays");
  PASS(GWClassicBackendOverride(YES, @"SheepRazor", all) == nil, "PowerPC runs it");
  PASS(GWClassicBackendOverride(YES, nil, all) == nil, "Blue's default is PowerPC");
  PASS_EQUAL(GWClassicBackendOverride(NO, @"Previous", all), @"SheepRazor", "a NeXT runs neither");
  END_SET("environment")

  START_SET("icon")
  /* A bundle that gives APPL the icon 200: a black square. */
  unsigned char icon[256];
  memset(icon, 0xff, sizeof(icon));
  const char bundle[] = "ttxt\0\0\0\1"
                        "FREF\0\0\0\0\0\x80"
                        "ICN#\0\0\0\0\0\xc8";
  const char fref[] = "APPL\0\0\0";
  NSArray *resources = @[
    [GSFileMetadata resourceEntryWithType:'BNDL'
                               resourceID:128
                                     data:Bytes(bundle, sizeof(bundle) - 1)],
    [GSFileMetadata resourceEntryWithType:'FREF' resourceID:128 data:Bytes(fref, sizeof(fref) - 1)],
    [GSFileMetadata resourceEntryWithType:'ICN#'
                               resourceID:200
                                     data:[NSData dataWithBytes:icon length:256]]
  ];
  NSString *app = File(dir, @"Iconic", @"data");
  Helper(app, @".finf", Info("APPL", 0));
  Helper(app, @".rsrc", [GSFileMetadata resourceForkWithResources:resources]);
  NSData *pixels = GWClassicIconPixels(app);
  const unsigned char *p = [pixels bytes];
  PASS([pixels length] == 32 * 32 * 4 && p[0] == 0 && p[3] == 255,
       "the icon the bundle names is found");
  PASS(GWClassicIconPixels(File(dir, @"plain2", @"x")) == nil, "no icon without metadata");
  END_SET("icon")

  RemoveFolder(dir);
  [pool release];
  return 0;
}
