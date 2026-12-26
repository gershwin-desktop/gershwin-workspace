/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Info window's model and writers (Operations.md part 2, S-INSP-102
 * to S-INSP-110, S-INSP-201 to S-INSP-210, S-INSP-401). */

#import "CoreTestSupport.h"
#import "GWDSStore.h"
#import "GWItemInfo.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

#include <errno.h>
#include <string.h>
#include <sys/stat.h>
#include <unistd.h>

static NSString *Row(NSArray *rows, NSString *caption)
{
  for (NSArray *row in rows) {
    if ([[row objectAtIndex:0] isEqualToString:caption]) {
      return [row objectAtIndex:1];
    }
  }
  return nil;
}

static NSArray *Captions(NSArray *rows)
{
  NSMutableArray *captions = [NSMutableArray array];
  for (NSArray *row in rows) {
    [captions addObject:[row objectAtIndex:0]];
  }
  return captions;
}

int main(void)
{
  @autoreleasepool {
    NSString *folder = MakeTempFolder();
    NSString *file = [folder stringByAppendingPathComponent:@"report.txt"];
    WriteFile(folder, @"report.txt", 5000);
    NSString *linkPath = nil;

    START_SET("permission values")
    PASS(GWAccessFromMode(0644, GWAccessClassOwner) == GWAccessReadWrite, "rw- is Read & Write")
    PASS(GWAccessFromMode(0644, GWAccessClassGroup) == GWAccessReadOnly, "r-- is Read only")
    PASS(GWAccessFromMode(0730, GWAccessClassGroup) == GWAccessWriteOnly, "-wx is Write only")
    PASS(GWAccessFromMode(0640, GWAccessClassOthers) == GWAccessNone, "--- is No Access")
    PASS([GWAccessTitle(GWAccessWriteOnly) isEqualToString:@"Write only (Drop Box)"],
         "the drop box title")
    PASS(GWModeSettingAccess(0644, GWAccessClassOthers, GWAccessNone, NO) == 0640,
         "taking access from others clears their bits")
    PASS(GWModeSettingAccess(0755, GWAccessClassGroup, GWAccessReadWrite, NO) == 0775,
         "a file keeps its execute bit")
    PASS(GWModeSettingAccess(0700, GWAccessClassOthers, GWAccessReadOnly, YES) == 0705,
         "a folder is searched by its read access")
    PASS(GWModeSettingAccess(0755, GWAccessClassOthers, GWAccessWriteOnly, YES) == 0753,
         "a write-only folder keeps receiving files (S-INSP-210)")
    PASS(GWModeSettingAccess(04755, GWAccessClassOwner, GWAccessReadOnly, NO) == 04555,
         "special bits survive a pop-up edit")
    unsigned mode = 0;
    PASS(GWParseOctalMode(@"755", &mode) && mode == 0755, "three digits parse")
    PASS(GWParseOctalMode(@"4755", &mode) && mode == 04755, "four digits parse")
    PASS(!GWParseOctalMode(@"75", NULL) && !GWParseOctalMode(@"789", NULL) &&
             !GWParseOctalMode(@"07555", NULL) && !GWParseOctalMode(@"rwx", NULL),
         "anything else is refused")
    PASS([GWOctalModeText(0755) isEqualToString:@"755"] &&
             [GWOctalModeText(04755) isEqualToString:@"4755"],
         "the field shows three digits, four with a special bit")
    END_SET("permission values")

    START_SET("text")
    PASS([GWGroupedNumber(1234567) isEqualToString:@"1,234,567"], "thousands are grouped")
    PASS([GWGroupedNumber(999) isEqualToString:@"999"], "small numbers are not")
    PASS([GWSizeOnDiskText(1200000, 1234567) isEqualToString:@"1.2 MB on disk (1234567 bytes)"],
         "size on disk and exact bytes (S-INSP-104)")
    PASS([GWInfoSizeText(0, NO) isEqualToString:@"Zero bytes"] &&
             [GWInfoSizeText(4096, NO) isEqualToString:@"4 KB"] &&
             [GWInfoSizeText(1500000, NO) isEqualToString:@"1.5 MB"] &&
             [GWInfoSizeText(1000000, NO) isEqualToString:@"1 MB"] &&
             [GWInfoSizeText(270553174016ULL, YES) isEqualToString:@"271 GB"] &&
             [GWInfoSizeText(270553174016ULL, NO) isEqualToString:@"270.6 GB"],
         "sizes read as a short count of units, the header without decimals from 100 (S-INSP-104)")
    PASS([GWVolumeFormatName(@"vfat") isEqualToString:@"MS-DOS (FAT)"] &&
             [GWVolumeFormatName(@"msdosfs") isEqualToString:@"MS-DOS (FAT)"],
         "vfat and msdosfs are one format (S-INSP-103)")
    PASS([GWVolumeFormatName(@"iso9660") isEqualToString:GWVolumeFormatName(@"cd9660")],
         "iso9660 and cd9660 are one format")
    PASS(GWVolumeFormatName(@"weirdfs") == nil, "an unknown format has no name")
    END_SET("text")

    START_SET("kinds of files")
    WriteFile(folder, @"pic.png", 10);
    WriteFile(folder, @"data.unknown", 10);
    WriteFile(folder, @"tool.unknown2", 10);
    chmod([[folder stringByAppendingPathComponent:@"tool.unknown2"] fileSystemRepresentation],
          0755);
    PASS([[GWItemInfo infoForPath:[folder stringByAppendingPathComponent:@"report.txt"]]
                 .kindDescription isEqualToString:@"Plain Text Document"],
         "a text file is a Plain Text Document")
    PASS(
        [[GWItemInfo infoForPath:[folder stringByAppendingPathComponent:@"pic.png"]].kindDescription
            isEqualToString:@"PNG Image"],
        "a PNG is a PNG Image")
    PASS([[GWItemInfo infoForPath:[folder stringByAppendingPathComponent:@"data.unknown"]]
                 .kindDescription isEqualToString:@"Document"],
         "an unknown file is a Document")
    PASS([[GWItemInfo infoForPath:[folder stringByAppendingPathComponent:@"tool.unknown2"]]
                 .kindDescription isEqualToString:@"Executable"],
         "an unknown file with an execute bit is an Executable")
    END_SET("kinds of files")

    START_SET("Q-A-0220 the most specific name pattern names the kind")
    for (NSString *name in @[ @"a.tar.gz", @"b.gz", @"c.TAR.GZ", @"d.tgz", @"e.tar" ]) {
      WriteFile(folder, name, 10);
    }
    NSString * (^kind)(NSString *) = ^(NSString *name) {
      return [GWItemInfo infoForPath:[folder stringByAppendingPathComponent:name]].kindDescription;
    };
    PASS_EQUAL(kind(@"a.tar.gz"), @"Compressed Archive",
               "a.tar.gz is compressed, not taken for a plain tar")
    PASS_EQUAL(kind(@"b.gz"), @"Compressed Archive", "a plain .gz is a Compressed Archive")
    PASS_EQUAL(kind(@"c.TAR.GZ"), @"Compressed Archive", "in either case")
    PASS_EQUAL(kind(@"d.tgz"), @"Compressed Archive", "the short form is the same kind")
    PASS_EQUAL(kind(@"e.tar"), @"Tar Archive", "a plain tar is a Tar Archive")
    END_SET("Q-A-0220 the most specific name pattern names the kind")

    START_SET("S-VIEW-101 kinds named as the old application names them")
    NSString * (^kind)(NSString *) = ^(NSString *name) {
      return [GWItemInfo infoForPath:[folder stringByAppendingPathComponent:name]].kindDescription;
    };
    NSDictionary *files = @{
      @"a.log" : @"Plain Text Document",
      @"a.rtf" : @"Rich Text Document",
      @"a.tiff" : @"TIFF Image",
      @"a.tif" : @"TIFF Image",
      @"a.svg" : @"SVG Image",
      @"a.webp" : @"WebP Image",
      @"a.pdf" : @"PDF Document",
      @"a.eps" : @"PostScript Document",
      @"a.htm" : @"HTML Document",
      @"a.xml" : @"XML Document",
      @"a.m" : @"Objective-C Source",
      @"a.cpp" : @"C++ Source",
      @"a.py" : @"Python Script",
      @"a.sh" : @"Shell Script",
      @"a.md" : @"Markdown Document",
      @"a.csv" : @"Spreadsheet",
      @"a.plist" : @"Property List",
      @"a.docx" : @"Microsoft Word Document",
      @"a.xls" : @"Microsoft Excel Spreadsheet",
      @"a.odt" : @"OpenDocument Text",
      @"a.7z" : @"Compressed Archive",
      @"a.dmg" : @"Disk Image",
      @"a.mkv" : @"Matroska Movie",
      @"a.mp4" : @"MPEG-4 Movie",
      @"a.mp3" : @"MP3 Audio",
      @"a.wav" : @"WAV Audio",
      @"a.ogg" : @"Ogg Audio",
      @"a.java" : @"Document"
    };
    for (NSString *name in files) {
      WriteFile(folder, name, 10);
      PASS_EQUAL(kind(name), [files objectForKey:name], "%s", [name UTF8String])
    }
    NSDictionary *folders = @{
      @"Doc.rtfd" : @"Rich Text Document",
      @"Tool.bundle" : @"Package",
      @"Main.gorm" : @"Package",
      @"Kit.framework" : @"Folder",
      @"Plain" : @"Folder"
    };
    for (NSString *name in folders) {
      [[NSFileManager defaultManager]
                createDirectoryAtPath:[folder stringByAppendingPathComponent:name]
          withIntermediateDirectories:YES
                           attributes:nil
                                error:NULL];
      PASS_EQUAL(kind(name), [folders objectForKey:name], "the folder %s", [name UTF8String])
    }
    END_SET("S-VIEW-101 kinds named as the old application names them")

    START_SET("the Finder flags word")
    unsigned char raw[32] = { 0 };
    raw[8] = 0x84;
    raw[9] = 0x0E;
    NSData *info = [NSData dataWithBytes:raw length:32];
    PASS(GWFinderFlagsOf(info) == 0x840E, "the flags are the big-endian word at byte 8")
    PASS(GWFinderFlagsOf([NSData dataWithBytes:raw length:9]) == 0 && GWFinderFlagsOf(nil) == 0,
         "information too short to hold them has none")
    NSData *changed = GWFinderInfoWithFlags(info, GWFinderFlagStationery, 0x0C00);
    PASS([changed length] == 32 && GWFinderFlagsOf(changed) == 0x880E,
         "only the bits of the mask change")
    NSData *fresh = GWFinderInfoWithFlags(nil, GWFinderFlagInvisible, GWFinderFlagInvisible);
    PASS([fresh length] == 32 && GWFinderFlagsOf(fresh) == GWFinderFlagInvisible,
         "flags set on no information give 32 bytes holding them")
    END_SET("the Finder flags word")

    START_SET("a file")
    GWItemInfo *info = [GWItemInfo infoForPath:file];
    PASS(info != nil, "the model reads an existing file")
    PASS([info.name isEqualToString:@"report.txt"] && !info.isFolder && !info.isAlias,
         "name and nature")
    PASS(info.size == 5000, "the byte size")
    NSArray *rows = [info generalRowsWithFolderSize:nil];
    PASS([[Captions(rows) objectAtIndex:0] isEqualToString:@"Kind:"], "Kind comes first")
    PASS([Row(rows, @"Size:") hasSuffix:@"(5000 bytes)"], "Size names the exact bytes")
    PASS([Row(rows, @"Where:") isEqualToString:folder], "Where is the parent folder")
    PASS(Row(rows, @"Modified:") != nil, "the modification date is shown")
    PASS(Row(rows, @"Version:") == nil && Row(rows, @"Original:") == nil,
         "no Version or Original for a plain file (S-INSP-102)")
    PASS(info.hasHideableExtension, "a file with an extension can hide it")
    PASS(info.canChangePermissions, "the owner may change permissions")
    PASS(info.mode == 0644 || info.mode == 0664 || info.mode == 0600, "the mode is read")
    NSArray *facts = [info unixRows];
    PASS([Row(facts, @"Size:") isEqualToString:@"5000 bytes"], "Unix size in bytes")
    PASS([Row(facts, @"On disk:") rangeOfString:@" blocks"].location != NSNotFound,
         "size on disk in blocks")
    PASS(Row(facts, @"Link target:") == nil && Row(facts, @"Device numbers:") == nil,
         "facts that do not apply are left out (S-INSP-110)")
    PASS([[info headerSizeText] length] > 0, "the header has a size")
    END_SET("a file")

    START_SET("folders and links")
    MakeFolder(folder, @"Stuff");
    NSString *stuff = [folder stringByAppendingPathComponent:@"Stuff"];
    WriteFile(stuff, @"a", 1000);
    WriteFile(stuff, @"b", 2000);
    MakeFolder(stuff, @"inner");
    WriteFile([stuff stringByAppendingPathComponent:@"inner"], @"c", 3000);
    symlink("/", [[stuff stringByAppendingPathComponent:@"root"] fileSystemRepresentation]);
    GWItemInfo *folderInfo = [GWItemInfo infoForPath:stuff];
    PASS([[folderInfo headerSizeText] isEqualToString:@"--"], "a folder's size waits (S-INSP-101)")
    PASS([Row([folderInfo generalRowsWithFolderSize:nil], @"Size:") isEqual:@"Calculating..."],
         "until counted, the Size row calculates")
    PASS(!folderInfo.hasHideableExtension, "a folder hides no extension (S-INSP-105)")

    GWSizeCounter *counter = [[GWSizeCounter alloc] initWithPaths:@[ stuff ]];
    [counter runSynchronously];
    PASS(counter.finished && counter.bytes == 6000,
         "regular files are counted, the link to / is not followed (S-INSP-104)")
    PASS(counter.items == 5, "every entry below counts as an item")

    /* The items as the window lists them (S-INSP-104): the store, the
     * sidecars and the other files that are never shown are no items, but
     * their bytes are on the disk all the same; a dot file is an item. */
    NSFileManager *fm = [NSFileManager defaultManager];
    NSString *meta = [folder stringByAppendingPathComponent:@"meta"];
    [fm createDirectoryAtPath:[meta stringByAppendingPathComponent:@"__MACOSX/sub"]
        withIntermediateDirectories:YES
                         attributes:nil
                              error:NULL];
    [@"hello!" writeToFile:[meta stringByAppendingPathComponent:@"f1.txt"]
                atomically:NO
                  encoding:NSUTF8StringEncoding
                     error:NULL];
    for (NSString *name in
         @[ @".DS_Store", @"._f1.txt", @"Icon\r", @".hidden", @"__MACOSX/sub/._x" ]) {
      [@"1234" writeToFile:[meta stringByAppendingPathComponent:name]
                atomically:NO
                  encoding:NSUTF8StringEncoding
                     error:NULL];
    }
    GWSizeCounter *metaCounter = [[GWSizeCounter alloc] initWithPaths:@[ meta ]];
    [metaCounter runSynchronously];
    PASS(metaCounter.items == 2, "metadata files are no items, a dot file is one (%lu)",
         (unsigned long)metaCounter.items)
    PASS(metaCounter.bytes == 26, "their bytes count (%llu)", metaCounter.bytes)
    [fm removeItemAtPath:meta error:NULL];

    __block BOOL delivered = NO;
    GWSizeCounter *background = [[GWSizeCounter alloc] initWithPaths:@[ stuff ]];
    [background startWithHandler:^(GWSizeCounter *done) {
      delivered = [NSThread isMainThread] && done.bytes == 6000;
    }];
    for (int i = 0; i < 50 && !delivered; i++) {
      SpinRunLoop(0.05);
    }
    PASS(delivered, "a background count is handed over on the main thread")
    __block BOOL called = NO;
    GWSizeCounter *stopped = [[GWSizeCounter alloc] initWithPaths:@[ stuff ]];
    [stopped startWithHandler:^(GWSizeCounter *done) {
      called = YES;
    }];
    [stopped cancel];
    SpinRunLoop(0.3);
    PASS(!called, "a cancelled count tells nobody")

    /* Kept for the writing set: END_SET drains the set's pool. */
    linkPath = [[stuff stringByAppendingPathComponent:@"root"] retain];
    GWItemInfo *linkInfo = [GWItemInfo infoForPath:linkPath];
    PASS(linkInfo.isSymbolicLink && linkInfo.isAlias, "a symbolic link is an alias")
    PASS([linkInfo.kindDescription isEqualToString:@"Alias"], "its kind is Alias")
    NSArray *linkRows = [linkInfo generalRowsWithFolderSize:nil];
    PASS([Row(linkRows, @"Original:") isEqualToString:@"/"], "Original is the target as written")
    PASS([Row([linkInfo unixRows], @"Link target:") isEqualToString:@"/"], "and the Unix row too")
    PASS(!linkInfo.canChangePermissions, "a link's permissions cannot be edited (S-INSP-210)")
    PASS(!linkInfo.isFolder, "the facts are those of the link, not of its target")
    END_SET("folders and links")

    START_SET("disks")
    GWItemInfo *root = [GWItemInfo infoForPath:@"/"];
    PASS(root.isVolumeRoot && [root.displayName isEqualToString:@"System Disk"],
         "the root is a disk named System Disk")
    NSArray *rootRows = [root generalRowsWithFolderSize:nil];
    PASS(Row(rootRows, @"Capacity:") != nil && Row(rootRows, @"Available:") != nil &&
             Row(rootRows, @"Used:") != nil && Row(rootRows, @"Size:") == nil,
         "a disk shows capacity in place of size (S-INSP-103)")
    PASS(root.volumeCapacity >= root.volumeAvailable, "capacity holds what is available")
    END_SET("disks")

    START_SET("writing")
    NSString *error = nil;
    PASS([GWItemInfo setMode:0640 ofPath:file error:&error], "the mode is written")
    PASS([GWItemInfo infoForPath:file].mode == 0640, "and read back (S-INSP-201)")
    PASS(![GWItemInfo setMode:0644 ofPath:linkPath error:&error], "a link's mode is never changed")
    PASS([error isEqualToString:@"The permissions of a symbolic link cannot be changed."],
         "and the reason says why, not a stale system error")
    error = nil;
    PASS(![GWItemInfo setMode:0644
                       ofPath:[folder stringByAppendingPathComponent:@"gone"]
                        error:&error] &&
             [error isEqualToString:[NSString stringWithUTF8String:strerror(ENOENT)]],
         "a missing item fails with the system's reason")
#if defined(__linux__) || defined(__FreeBSD__)
    if (WriteLabel(file, GWLabelNone)) {
      PASS([GWItemInfo setFinderFlag:GWFinderFlagStationery on:YES ofPath:file error:&error],
           "the stationery flag is written")
      GWItemInfo *flagged = [GWItemInfo infoForPath:file];
      PASS(flagged.stationery && !flagged.extensionHidden, "and only that flag is set")
      [GWItemInfo setFinderFlag:GWFinderFlagExtensionHidden on:YES ofPath:file error:NULL];
      [GWItemInfo setFinderFlag:GWFinderFlagStationery on:NO ofPath:file error:NULL];
      flagged = [GWItemInfo infoForPath:file];
      PASS(!flagged.stationery && flagged.extensionHidden, "flags change one at a time")

      PASS([GWItemInfo setComment:@"Quarterly figures" ofPath:file error:&error],
           "a comment is written")
      PASS([[GWItemInfo infoForPath:file].comment isEqualToString:@"Quarterly figures"],
           "and read back from the attribute")
      GWDSStore *store =
          [GWDSStore storeAtPath:[folder stringByAppendingPathComponent:@".DS_Store"]];
      GWDSRecord *record = [store recordForName:@"report.txt" code:@"cmmt"];
      PASS(record != nil && [[record type] isEqualToString:@"ustr"],
           "the folder's store has the comment record (S-INSP-204)")
      PASS([GWItemInfo setComment:@"" ofPath:file error:&error], "an empty comment clears it")
      store = [GWDSStore storeAtPath:[folder stringByAppendingPathComponent:@".DS_Store"]];
      PASS([[GWItemInfo infoForPath:file].comment length] == 0 &&
               [store recordForName:@"report.txt" code:@"cmmt"] == nil,
           "from the attribute and the store")
      /* Root writes into a read-only folder, so only an ordinary user
       * can see the store refuse the record. */
      if (geteuid() != 0) {
        chmod([folder fileSystemRepresentation], 0555);
        PASS(![GWItemInfo setComment:@"Draft" ofPath:file error:NULL],
             "a comment the folder's store refuses fails also when no reason is asked for")
        chmod([folder fileSystemRepresentation], 0755);
        [GWItemInfo setComment:@"" ofPath:file error:NULL];
      }
    }
#endif
    GWItemInfo *plain = [GWItemInfo infoForPath:file];
    if (plain.lockingSupported) {
      BOOL elevated = NO;
      BOOL locked = [GWItemInfo setLocked:YES ofPath:file needsElevation:&elevated error:&error];
      /* Root inside a container may lack the capability the immutable
       * flag needs; elevation could not help there. */
      if (!locked && !elevated && geteuid() == 0) {
        SKIP("root lacks the capability to set the immutable flag here")
      }
      PASS(locked || elevated, "locking works or asks for the privileged helper")
      if (locked) {
        PASS([GWItemInfo infoForPath:file].locked, "the lock is read back")
        PASS([GWItemInfo setMode:0600 ofPath:file error:&error] &&
                 [GWItemInfo infoForPath:file].locked,
             "a write to a locked item unlocks and locks it again (S-INSP-206)")
        [GWItemInfo setLocked:NO ofPath:file needsElevation:NULL error:NULL];
      }
    }
    PASS([GWItemInfo helperSetLocked:YES ofPath:@"relative/path" invokingUser:getuid()] != 0,
         "the helper refuses a relative path")
    PASS([GWItemInfo helperSetLocked:YES ofPath:linkPath invokingUser:getuid()] != 0,
         "the helper refuses a symbolic link")
    PASS([GWItemInfo helperSetLocked:YES ofPath:file invokingUser:getuid() + 1] != 0,
         "the helper refuses an item of another user")
    END_SET("writing")

    [linkPath release];
    RemoveFolder(folder);
  }
  return 0;
}
