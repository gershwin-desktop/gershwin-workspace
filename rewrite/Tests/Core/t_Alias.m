/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Alias files (Operations.md part 5): the record, its containers, storage,
 * resolution, Show Original and the make alias operation. */

#import "FSNAlias.h"
#import "GWAlias.h"
#import "GWExtendedAttributes.h"
#import "GWItemInfo.h"
#import "OpsTestSupport.h"
#import "Testing.h"

#include <sys/stat.h>
#include <unistd.h>

static uint16_t BE16(const unsigned char *p)
{
  return (uint16_t)((p[0] << 8) | p[1]);
}

static uint32_t BE32(const unsigned char *p)
{
  return ((uint32_t)p[0] << 24) | ((uint32_t)p[1] << 16) | ((uint32_t)p[2] << 8) | p[3];
}

/* The tags of a record in their order. */
static NSArray *TagsOf(NSData *record)
{
  NSMutableArray *tags = [NSMutableArray array];
  const unsigned char *b = [record bytes];
  NSUInteger pos = 150;
  while (pos + 4 <= [record length]) {
    uint16_t tag = BE16(b + pos);
    uint16_t length = BE16(b + pos + 2);
    [tags addObject:@(tag)];
    if (tag == 0xFFFF) {
      break;
    }
    pos += 4 + length + (length & 1);
  }
  return tags;
}

static NSString *TagString(NSData *record, uint16_t wanted)
{
  const unsigned char *b = [record bytes];
  NSUInteger pos = 150;
  while (pos + 4 <= [record length]) {
    uint16_t tag = BE16(b + pos);
    uint16_t length = BE16(b + pos + 2);
    if (tag == 0xFFFF) {
      break;
    }
    if (tag == wanted) {
      return [[[NSString alloc] initWithBytes:b + pos + 4
                                       length:length
                                     encoding:NSUTF8StringEncoding] autorelease];
    }
    pos += 4 + length + (length & 1);
  }
  return nil;
}

/* The record with a tag renamed to one no reader knows, so it is skipped. */
static NSData *WithoutTag(NSData *record, uint16_t unwanted)
{
  NSMutableData *copy = [[record mutableCopy] autorelease];
  unsigned char *b = [copy mutableBytes];
  NSUInteger pos = 150;
  while (pos + 4 <= [copy length]) {
    uint16_t tag = BE16(b + pos);
    uint16_t length = BE16(b + pos + 2);
    if (tag == 0xFFFF) {
      break;
    }
    if (tag == unwanted) {
      b[pos] = 0x77;
      b[pos + 1] = 0x77;
    }
    pos += 4 + length + (length & 1);
  }
  return copy;
}

static BOOL HasAttributes(NSString *path)
{
#if defined(__linux__)
  return getxattr([path fileSystemRepresentation], "user.com.apple.FinderInfo", NULL, 0) == 32;
#else
  return NO;
#endif
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = MakeTempFolder();
  NSFileManager *fm = [NSFileManager defaultManager];

  START_SET("names (S-ALIAS-008)")
  BOOL (^none)(NSString *) = ^BOOL(NSString *candidate) {
    return NO;
  };
  PASS_EQUAL(GWAliasName(@"report.txt", NO, none), @"report alias.txt",
             "a file's alias name goes before the extension")
  PASS_EQUAL(GWAliasName(@"Projects.v2", YES, none), @"Projects.v2 alias",
             "a folder's alias name follows the whole name")
  PASS_EQUAL(GWAliasName(@".profile", NO, none), @".profile alias",
             "a name starting with a dot has no extension")
  PASS_EQUAL(GWAliasName(@"report.txt", NO,
                         ^BOOL(NSString *candidate) {
                           return [candidate isEqual:@"report alias.txt"] ||
                                  [candidate isEqual:@"report alias 2.txt"];
                         }),
             @"report alias 3.txt", "a taken name is numbered")
  END_SET("names (S-ALIAS-008)")

  NSString *docs = P(root, @"Documents");
  MakeFolder(root, @"Documents");
  NSString *target = P(docs, @"original.txt");
  WriteText(target, @"content");

  START_SET("record (S-ALIAS-005 to S-ALIAS-007)")
  GWAlias *alias = [GWAlias aliasForPath:target];
  PASS(alias != nil, "an existing item has a record")
  PASS([GWAlias aliasForPath:P(docs, @"missing")] == nil, "a missing item has none")
  NSData *record = [alias record];
  const unsigned char *b = [record bytes];
  PASS([record length] > 150 && BE16(b + 4) == [record length], "the record states its length")
  PASS(BE16(b + 6) == 2 && BE16(b + 8) == 0, "version 2, kind file")
  PASS(b[50] == 12 && memcmp(b + 51, "original.txt", 12) == 0, "the short target name")
  PASS(memcmp(b + 42, "H+", 2) == 0 && BE16(b + 130) == 0xFFFF && BE16(b + 132) == 0xFFFF,
       "file system H+ and unknown folder levels")
  PASS(GWFileSystemTypeHasCatalogIDs(@"hfsplus") && GWFileSystemTypeHasCatalogIDs(@"hfs") &&
           GWFileSystemTypeHasCatalogIDs(@"fusefs.hfsfuse") &&
           !GWFileSystemTypeHasCatalogIDs(@"ext4") && !GWFileSystemTypeHasCatalogIDs(@"apfs") &&
           !GWFileSystemTypeHasCatalogIDs(nil),
       "only HFS volumes number their items with catalog ids")
  /* Another system takes the ids for catalog ids, so a volume without
   * them gives none rather than a number that means nothing there. */
  BOOL catalog = GWFileSystemTypeHasCatalogIDs(GWFileSystemTypeAtPath(target));
  struct stat st;
  lstat([target fileSystemRepresentation], &st);
  uint32_t targetID = catalog ? (uint32_t)st.st_ino : 0;
  PASS(BE32(b + 114) == targetID && alias.targetID == targetID,
       "the target id is the inode number on HFS, zero elsewhere")
  lstat([docs fileSystemRepresentation], &st);
  uint32_t parentID = catalog ? (uint32_t)st.st_ino : 0;
  PASS(BE32(b + 46) == parentID && alias.parentID == parentID,
       "the parent id is the folder's inode number on HFS, zero elsewhere")
  NSArray *expected = @[ @0, @1, @2, @14, @15, @18, @19, @0xFFFF ];
  PASS_EQUAL(TagsOf(record), expected, "the tags in Finder's order, ended")
  NSString *posix = TagString(record, 18);
  NSString *mount = TagString(record, 19);
  PASS(posix != nil && mount != nil, "path and mount point tags")
  NSString *joined = [mount isEqual:@"/"] ? [@"/" stringByAppendingString:posix]
                                          : [mount stringByAppendingString:posix];
  PASS_EQUAL(joined, target, "mount point plus path rebuilds the target")
  PASS([mount isEqual:@"/"] ? ![posix hasPrefix:@"/"] : [posix hasPrefix:@"/"],
       "a leading slash only below another volume")
  GWAlias *parsed = [GWAlias aliasWithRecord:record];
  PASS(parsed != nil && [parsed.posixPath isEqual:posix] && [parsed.mountPoint isEqual:mount] &&
           parsed.targetID == alias.targetID && !parsed.isFolder,
       "a written record reads back")
  PASS_EQUAL(parsed.targetName, @"original.txt", "the long name reads back")
  PASS_EQUAL(parsed.targetPath, target, "the absolute path reads back")
  PASS([GWAlias aliasWithRecord:[NSData dataWithBytes:"book" length:4]] == nil,
       "garbage is no record")
  NSMutableData *v3 = [[record mutableCopy] autorelease];
  ((unsigned char *)[v3 mutableBytes])[7] = 3;
  PASS([GWAlias aliasWithRecord:v3] == nil, "only version 2 records are read")

  /* Reading (S-ALIAS-005): the long forms win, the short ones stand in. */
  NSString *longName = [@"" stringByPaddingToLength:70 withString:@"n" startingAtIndex:0];
  WriteText(P(docs, longName), @"");
  NSData *longRecord = [[GWAlias aliasForPath:P(docs, longName)] record];
  PASS_EQUAL([GWAlias aliasWithRecord:longRecord].targetName, longName,
             "a name longer than its short field reads back whole from tag 14")
  NSString *accented = @"caf\u00e9 a:b";
  WriteText(P(docs, accented), @"");
  NSData *shortOnly = WithoutTag([[GWAlias aliasForPath:P(docs, accented)] record], 14);
  PASS_EQUAL([[[FSNAlias alloc] initWithData:shortOnly] autorelease].targetName, accented,
             "without tag 14 the short name reads in the Finder encoding, slash as colon")
  NSMutableData *withParent = [[record mutableCopy] autorelease];
  memcpy((unsigned char *)[withParent mutableBytes] + 46, "\x00\x01\x02\x03", 4);
  PASS([GWAlias aliasWithRecord:withParent].parentID == 0x00010203, "the parent id reads back")
  if ([mount isEqual:@"/"]) {
    PASS_EQUAL([GWAlias aliasWithRecord:WithoutTag(record, 19)].targetPath, target,
               "without a mount point a path without a slash is on the startup volume")
  }
  PASS([[GWAlias aliasForPath:docs] isFolder], "a folder's record says folder")
  GWAlias *rootAlias = [GWAlias aliasForPath:@"/"];
  PASS([rootAlias.mountPoint isEqual:@"/"] && [rootAlias.volumeName isEqual:@"System Disk"],
       "the startup volume is named System Disk")
  END_SET("record (S-ALIAS-005 to S-ALIAS-007)")

  START_SET("containers (S-ALIAS-003, S-ALIAS-004)")
  NSData *record = [[GWAlias aliasForPath:target] record];
  NSData *fork = [GWAlias resourceForkWithRecord:record];
  const unsigned char *f = [fork bytes];
  PASS(BE32(f) == 256 && BE32(f + 256) == [record length] &&
           memcmp(f + 260, [record bytes], [record length]) == 0,
       "the record is the first resource behind the header")
  PASS(BE32(f + 4) == 256 + 4 + [record length] && BE32(f + 4) + BE32(f + 12) == [fork length],
       "the map follows the data")
  PASS_EQUAL([GWAlias recordInResourceFork:fork], record, "the record reads back from the fork")
  PASS([GWAlias recordInResourceFork:[NSData dataWithBytes:f length:100]] == nil,
       "a cut fork holds nothing")
  NSData *info = [[GWAlias aliasForPath:target] finderInfo];
  const unsigned char *i = [info bytes];
  PASS([info length] == 32 && memcmp(i, "alisMACS", 8) == 0, "type alis, creator MACS")
  PASS(BE16(i + 8) == 0x8400, "the alias and custom icon flags, not inited")
  NSData *folderInfo = [[GWAlias aliasForPath:docs] finderInfo];
  PASS([folderInfo length] == 32 && memcmp([folderInfo bytes], "fdrpMACS", 8) == 0,
       "an alias of a folder has type fdrp, as the Finder writes it")
  NSData *ad = [GWAlias appleDoubleWithFinderInfo:info resourceFork:fork];
  PASS(BE32([ad bytes]) == 0x00051607, "the sidecar is AppleDouble")
  PASS_EQUAL([GWAlias entry:9 inAppleDouble:ad], info, "the sidecar's Finder information")
  PASS_EQUAL([GWAlias entry:2 inAppleDouble:ad], fork, "the sidecar's resource fork")
  PASS([GWAlias entry:9 inAppleDouble:fork] == nil, "a fork is no AppleDouble")
  END_SET("containers (S-ALIAS-003, S-ALIAS-004)")

  START_SET("alias files (S-ALIAS-001, S-ALIAS-002)")
  NSString *aliasPath = P(docs, @"original alias.txt");
  NSError *error = nil;
  PASS([GWAlias makeAliasOfPath:target atPath:aliasPath error:&error], "an alias file is made")
  PASS([[[fm attributesOfItemAtPath:aliasPath
                              error:NULL] objectForKey:NSFileSize] unsignedLongLongValue] == 0,
       "its data fork is empty")
  PASS([GWAlias isAliasFileAtPath:aliasPath], "it is an alias")
  PASS_EQUAL([GWAlias originalOfItemAtPath:aliasPath], target, "it leads to the original")
  PASS(![GWAlias makeAliasOfPath:target atPath:aliasPath error:&error] && [error code] == EEXIST,
       "a taken name is never replaced")
  PASS(![GWAlias makeAliasOfPath:P(docs, @"gone") atPath:P(docs, @"x") error:&error] &&
           !Exists(P(docs, @"x")),
       "an alias of nothing leaves nothing behind")
  if (HasAttributes(aliasPath)) {
    PASS(!Exists(P(docs, @"._original alias.txt")), "attributes need no sidecar")
  }
  NSString *side = P(docs, @"sidecar alias");
  WriteText(side, @"");
  GWAlias *a = [GWAlias aliasForPath:target];
  PASS([GWAlias storeFinderInfo:[a finderInfo]
                   resourceFork:[GWAlias resourceForkWithRecord:[a record]]
                         atPath:side
                     useSidecar:YES
                          error:NULL],
       "the metadata goes into a sidecar")
  PASS(Exists(P(docs, @"._sidecar alias")) && [GWAlias isAliasFileAtPath:side],
       "an alias in a sidecar is an alias")
  PASS_EQUAL([GWAlias originalOfItemAtPath:side], target, "and leads to the original")
  NSString *book = P(docs, @"book.txt");
  WriteText(book, @"book0000mark");
  PASS(![GWAlias isAliasFileAtPath:book], "a text file that looks like a record is no alias")
  PASS(![GWAlias isAliasFileAtPath:docs], "a folder is no alias file")
  GWItemInfo *itemInfo = [GWItemInfo infoForPath:side];
  PASS(itemInfo.isAlias && [itemInfo.kindDescription isEqual:@"Alias"] &&
           [itemInfo.originalPath isEqual:target],
       "the Info window shows Kind Alias and the original")
  GWItem *item = [GWItem itemAtPath:aliasPath];
  PASS(item.isAlias, "the item knows it is an alias (badge)")
  PASS(![[GWItem itemAtPath:target] isAlias], "the original is not")
  END_SET("alias files (S-ALIAS-001, S-ALIAS-002)")

  START_SET("resolution (S-ALIAS-101, S-ALIAS-102)")
  NSString *aliasPath = P(docs, @"original alias.txt");
  NSString *deeper = P(docs, @"Archive");
  MakeFolder(docs, @"Archive");
  MakeFolder(deeper, @"2026");
  NSString *moved = P(P(deeper, @"2026"), @"renamed.txt");
  struct stat original;
  lstat([target fileSystemRepresentation], &original);
  /* The record as an HFS volume would have it: with the target's id. */
  NSMutableData *identified =
      [[[[GWAlias aliasOfFileAtPath:aliasPath] record] mutableCopy] autorelease];
  unsigned char *ib = [identified mutableBytes];
  ib[114] = (unsigned char)(original.st_ino >> 24);
  ib[115] = (unsigned char)(original.st_ino >> 16);
  ib[116] = (unsigned char)(original.st_ino >> 8);
  ib[117] = (unsigned char)original.st_ino;
  rename([target fileSystemRepresentation], [moved fileSystemRepresentation]);
  PASS_EQUAL([[GWAlias aliasWithRecord:identified] resolvedPath], moved,
             "a moved original with an id is found below its old folder")
  if (!GWFileSystemTypeHasCatalogIDs(GWFileSystemTypeAtPath(moved))) {
    PASS([GWAlias originalOfItemAtPath:aliasPath] == nil,
         "an alias made on a volume without catalog ids goes by its path alone")
  }
  WriteText(target, @"new");
  PASS_EQUAL([GWAlias originalOfItemAtPath:aliasPath], target,
             "an item at the old path wins: path first")
  unlink([target fileSystemRepresentation]);
  NSMutableData *anonymous =
      [[[[GWAlias aliasOfFileAtPath:aliasPath] record] mutableCopy] autorelease];
  memset((unsigned char *)[anonymous mutableBytes] + 114, 0, 4);
  PASS([[GWAlias aliasWithRecord:anonymous] resolvedPath] == nil,
       "without an id nothing is searched for")
  unlink([moved fileSystemRepresentation]);
  PASS([GWAlias originalOfItemAtPath:aliasPath] == nil, "a deleted original is not found")
  WriteText(target, @"back");

  NSString *link = P(docs, @"link");
  symlink("original.txt", [link fileSystemRepresentation]);
  PASS_EQUAL([GWAlias originalOfItemAtPath:link], target, "a relative link leads to its target")
  NSString *dangling = P(docs, @"dangling");
  symlink("nowhere", [dangling fileSystemRepresentation]);
  PASS([GWAlias originalOfItemAtPath:dangling] == nil, "a dangling link has no original")
  PASS([GWAlias canShowOriginalForPaths:@[ dangling ]],
       "Show Original stays available for a dangling link")
  PASS([GWAlias canShowOriginalForPaths:@[ aliasPath ]], "and for an alias")
  PASS(![GWAlias canShowOriginalForPaths:@[ target ]], "not for an ordinary file")
  NSArray *two = [NSArray arrayWithObjects:link, aliasPath, nil];
  PASS(![GWAlias canShowOriginalForPaths:two], "not for two items")
  END_SET("resolution (S-ALIAS-101, S-ALIAS-102)")

  START_SET("make alias operation (S-ALIAS-201, S-ALIAS-202)")
  NSString *ops = P(root, @"ops");
  MakeFolder(root, @"ops");
  WriteText(P(ops, @"a.txt"), @"a");
  MakeFolder(ops, @"Folder");
  GWOperationQueue *queue = MakeQueue(root);
  NSError *error = nil;
  GWOperation *op = Run(queue, GWOperationKindAlias, ops, ops, @[ @"a.txt", @"Folder" ], nil);
  PASS(op != nil && op.state == GWOperationStateDone, "the operation runs")
  PASS([GWAlias isAliasFileAtPath:P(ops, @"a alias.txt")] &&
           [GWAlias isAliasFileAtPath:P(ops, @"Folder alias")],
       "one alias per item, named after it")
  PASS([[[GWAlias aliasOfFileAtPath:P(ops, @"Folder alias")] resolvedPath]
           isEqual:P(ops, @"Folder")],
       "the folder's alias leads to the folder")
  PASS([op.completedItems count] == 2, "both items are recorded")
  op = Run(queue, GWOperationKindAlias, ops, ops, @[ @"a.txt" ], nil);
  PASS(Exists(P(ops, @"a alias 2.txt")), "a second alias gets the next free name")
  PASS(queue.undoStack.undoRecord.kind == GWOperationKindAlias, "making aliases is undoable")
  NSArray *undone = [queue undoWithDelegate:nil error:&error];
  SpinUntilDone(undone, 10);
  PASS(!Exists(P(ops, @"a alias 2.txt")) && Exists(P(queue.trash.path, @"a alias 2.txt")),
       "undo moves the alias to the Trash")
  NSArray *redone = [queue redoWithDelegate:nil error:&error];
  SpinUntilDone(redone, 10);
  PASS([GWAlias isAliasFileAtPath:P(ops, @"a alias 2.txt")],
       "redo makes the alias again under its name")
  NSString *other = P(root, @"other");
  MakeFolder(root, @"other");
  op = Run(queue, GWOperationKindAlias, ops, other, @[ @"a.txt" ], nil);
  PASS_EQUAL([GWAlias originalOfItemAtPath:P(other, @"a alias.txt")], P(ops, @"a.txt"),
             "an alias drop puts the alias into the destination")
  PASS_EQUAL(GWOperationNameForKind(GWOperationKindAlias), @"link",
             "the change notices call it a link")
  END_SET("make alias operation (S-ALIAS-201, S-ALIAS-202)")

  RemoveFolder(root);
  [pool release];
  return 0;
}
