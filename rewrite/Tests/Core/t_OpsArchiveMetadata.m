/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Metadata in archives (S-OPS-709): Compress puts the label, comment,
 * resource fork, quarantine and every other user attribute of an item in
 * its "__MACOSX/._name" companion, and Extract gives them back from such a
 * companion or from a "._name" member beside the item (tar), leaving no
 * companion behind.  Archives made by the classic desktop's Compress and by
 * the old application are extracted for real. */

#import "GSAppleDouble.h"
#import "GWArchiving.h"
#import "GWExtendedAttributes.h"
#import "OpsTestSupport.h"
#import "Testing.h"

#define E29 @"../../../Tests/GWMetadata/interop/fixtures/finder106/E29-zips"

static GWOperation *Archive(GWOperationQueue *queue, GWOperationKind kind, NSString *folder,
                            NSArray *names, ScriptedDelegate *delegate)
{
  GWOperation *op = [queue addRequest:[GWOperationRequest requestWithKind:kind
                                                                   source:folder
                                                              destination:folder
                                                                    names:names]
                             delegate:delegate
                                error:NULL];
  if (op != nil) {
    SpinUntilDone(@[ op ], 120);
  }
  return op;
}

static NSData *Attr(NSString *path, NSString *name)
{
  const char *file = [path fileSystemRepresentation];
  const char *key = [[@"user." stringByAppendingString:name] UTF8String];
  ssize_t size = GWXattrGet(file, key, NULL, 0);
  if (size < 0) {
    return nil;
  }
  NSMutableData *value = [NSMutableData dataWithLength:(NSUInteger)size];
  size = GWXattrGet(file, key, [value mutableBytes], [value length]);
  return size < 0 ? nil : [value subdataWithRange:NSMakeRange(0, (NSUInteger)size)];
}

static BOOL SetAttr(NSString *path, NSString *name, NSData *value)
{
  return GWXattrSet([path fileSystemRepresentation],
                    [[@"user." stringByAppendingString:name] UTF8String], [value bytes],
                    [value length]) == 0;
}

static NSData *Label(int color)
{
  unsigned char info[32] = { 0 };
  info[9] = (unsigned char)(color << 1);
  return [NSData dataWithBytes:info length:sizeof info];
}

static NSData *Bytes(NSString *text)
{
  return [text dataUsingEncoding:NSUTF8StringEncoding];
}

/* The attributes the labelled file carries; the quarantine is plain. */
static NSDictionary *FileAttributes(void)
{
  return @{
    @"com.apple.FinderInfo" : Label(6),
    @"com.apple.metadata:kMDItemFinderComment" : Bytes(@"a comment"),
    @"com.apple.metadata:_kMDItemUserTags" : Bytes(@"tags"),
    @"com.apple.ResourceFork" : Bytes(@"fork bytes"),
    @"com.apple.quarantine" : Bytes(@"0081;5f000000;Browser;"),
    @"org.example.empty" : [NSData data],
    @"org.example.note" : Bytes(@"a note")
  };
}

static BOOL HasAttributes(NSString *path, NSDictionary *want)
{
  for (NSString *name in want) {
    if (![Attr(path, name) isEqual:[want objectForKey:name]]) {
      return NO;
    }
  }
  return YES;
}

/* Every relative path below folder named "._..." or "__MACOSX", sorted. */
static NSArray *Companions(NSString *folder)
{
  NSMutableArray *found = [NSMutableArray array];
  for (NSString *rel in [[NSFileManager defaultManager] enumeratorAtPath:folder]) {
    NSString *last = [rel lastPathComponent];
    if ([last hasPrefix:@"._"] || [last isEqualToString:@"__MACOSX"]) {
      [found addObject:rel];
    }
  }
  return [found sortedArrayUsingSelector:@selector(compare:)];
}

/* The members of an archive, sorted. */
static NSArray *Members(NSString *archive)
{
  NSString *list = [archive stringByAppendingString:@".list"];
  RunShell([NSString stringWithFormat:@"bsdtar -tf '%@' > '%@'", archive, list]);
  NSString *text = [NSString stringWithContentsOfFile:list
                                             encoding:NSUTF8StringEncoding
                                                error:NULL];
  [[NSFileManager defaultManager] removeItemAtPath:list error:NULL];
  NSMutableArray *names = [[[text componentsSeparatedByString:@"\n"] mutableCopy] autorelease];
  [names removeObject:@""];
  return [names sortedArrayUsingSelector:@selector(compare:)];
}

static GSAppleDouble *Companion(NSString *archive, NSString *member)
{
  NSString *out = [archive stringByAppendingString:@".member"];
  RunShell([NSString stringWithFormat:@"bsdtar -xOf '%@' '%@' > '%@'", archive, member, out]);
  NSData *data = [NSData dataWithContentsOfFile:out];
  [[NSFileManager defaultManager] removeItemAtPath:out error:NULL];
  return [[[GSAppleDouble alloc] initWithData:data] autorelease];
}

/* Extracts the archive copied into a fresh folder of root; the result. */
static NSString *ExtractCopy(GWOperationQueue *queue, ScriptedDelegate *delegate, NSString *root,
                             NSString *archive, NSString *folderName)
{
  NSString *folder = P(root, folderName);
  MakeFolder(root, folderName);
  [[NSFileManager defaultManager] copyItemAtPath:archive
                                          toPath:P(folder, [archive lastPathComponent])
                                           error:NULL];
  GWOperation *op =
      Archive(queue, GWOperationKindExtract, folder, @[ [archive lastPathComponent] ], delegate);
  return op.error == nil ? [[op.completedItems firstObject] toPath] : nil;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = MakeTempFolder();
  GWOperationQueue *queue = MakeQueue(root);
  ScriptedDelegate *delegate = [[ScriptedDelegate new] autorelease];
  BOOL haveTool = GWArchiveToolPath(@"bsdtar", nil) != nil;
  NSFileManager *fm = [NSFileManager defaultManager];

  NSString *probe = P(root, @"probe");
  WriteText(probe, @"probe");
  BOOL attributes = SetAttr(probe, @"org.example.probe", Bytes(@"x"));

  START_SET("S-OPS-709 Compress writes __MACOSX companions, Extract applies them")
  if (!haveTool || !attributes) {
    SKIP("bsdtar or user attributes are not available")
  }
  NSString *work = P(root, @"work");
  MakeFolder(root, @"work");
  NSString *proj = P(work, @"proj");
  MakeFolder(work, @"proj");
  MakeFolder(proj, @"sub");
  WriteText(P(proj, @"labeled.txt"), @"labeled");
  WriteText(P(proj, @"plain.txt"), @"plain");
  WriteText(P(P(proj, @"sub"), @"inner.txt"), @"inner");
  WriteText(P(proj, @"._lone"), @"a file merely named so");
  NSDictionary *want = FileAttributes();
  for (NSString *name in want) {
    SetAttr(P(proj, @"labeled.txt"), name, [want objectForKey:name]);
  }
  SetAttr(P(proj, @"sub"), @"com.apple.FinderInfo", Label(2));
  SetAttr(P(proj, @"plain.txt"), @"com.apple.FinderInfo", Label(0));
  chmod([P(proj, @"labeled.txt") fileSystemRepresentation], 0444);

  GWOperation *op = Archive(queue, GWOperationKindCompress, work, @[ @"proj" ], delegate);
  PASS(op.state == GWOperationStateDone && op.error == nil, "Compress ends without error (%s)",
       [[op.error localizedDescription] UTF8String]);
  NSString *zip = P(work, @"proj.zip");
  NSArray *members = Members(zip);
  PASS_EQUAL(members, (@[
               @"__MACOSX/", @"__MACOSX/proj/", @"__MACOSX/proj/._labeled.txt",
               @"__MACOSX/proj/._sub", @"proj/", @"proj/._lone", @"proj/labeled.txt",
               @"proj/plain.txt", @"proj/sub/", @"proj/sub/inner.txt"
             ]),
             "the zip holds the items and a companion for each item with metadata, none for "
             "an all-zero FinderInfo");
  GSAppleDouble *companion = Companion(zip, @"__MACOSX/proj/._labeled.txt");
  PASS_EQUAL([companion finderInfo], Label(6), "the companion holds the FinderInfo");
  PASS_EQUAL([companion resourceFork], Bytes(@"fork bytes"), "and the resource fork");
  NSDictionary *inside = [companion extendedAttributes];
  PASS_EQUAL([inside objectForKey:@"com.apple.quarantine"], Bytes(@"q/0081;5f000000;Browser;"),
             "the quarantine is stored with the q/ prefix the other side needs");
  PASS_EQUAL([inside objectForKey:@"com.apple.metadata:kMDItemFinderComment"], Bytes(@"a comment"),
             "the comment travels");
  PASS_EQUAL([inside objectForKey:@"org.example.empty"], [NSData data],
             "an empty attribute travels");
  PASS_EQUAL([inside objectForKey:@"org.example.note"], Bytes(@"a note"),
             "any other attribute travels");
  PASS_EQUAL(
      [[Companion(zip, @"__MACOSX/proj/._sub") finderInfo] subdataWithRange:NSMakeRange(0, 32)],
      Label(2), "the folder's label travels");

  NSString *result = ExtractCopy(queue, delegate, root, zip, @"out");
  PASS_EQUAL(result, P(P(root, @"out"), @"proj"), "the lone folder is the result");
  PASS(HasAttributes(P(result, @"labeled.txt"), want),
       "every attribute is back, on a read-only file too, the quarantine plain");
  PASS_EQUAL(Attr(P(result, @"sub"), @"com.apple.FinderInfo"), Label(2),
             "the folder's label is back");
  PASS(Attr(P(result, @"plain.txt"), @"com.apple.FinderInfo") == nil,
       "an item without a companion gets nothing");
  PASS_EQUAL(Companions(P(root, @"out")), (@[ @"proj/._lone" ]),
             "no companion and no __MACOSX is left, a file merely named ._lone is kept");
  PASS_EQUAL(ReadText(P(result, @"._lone")), @"a file merely named so", "with its contents");
  END_SET("S-OPS-709 Compress writes __MACOSX companions, Extract applies them")

  START_SET("S-OPS-709 the top item's companion, and a sidecar of the item")
  if (!haveTool || !attributes) {
    SKIP("bsdtar or user attributes are not available")
  }
  NSString *work = P(root, @"top");
  MakeFolder(root, @"top");
  WriteText(P(work, @"one.txt"), @"one");
  SetAttr(P(work, @"one.txt"), @"com.apple.FinderInfo", Label(3));
  /* A sidecar beside an item (a volume without attributes) goes into the
   * item's companion instead of into the zip as a file. */
  WriteText(P(work, @"two.txt"), @"two");
  GSAppleDouble *own = [[[GSAppleDouble alloc] init] autorelease];
  [own setFinderInfo:Label(5)];
  [own setXattr:Bytes(@"kept") forKey:@"org.example.sidecar"];
  [[own appleDoubleData] writeToFile:P(work, @"._two.txt") atomically:NO];
  GWOperation *op =
      Archive(queue, GWOperationKindCompress, work, @[ @"one.txt", @"two.txt" ], delegate);
  PASS(op.error == nil, "Compress of two files ends without error");
  NSString *zip = P(work, @"Archive.zip");
  PASS_EQUAL(
      Members(zip),
      (@[ @"__MACOSX/", @"__MACOSX/._one.txt", @"__MACOSX/._two.txt", @"one.txt", @"two.txt" ]),
      "top items have their companions at the top of __MACOSX, the sidecar is no member");
  PASS_EQUAL([[[Companion(zip, @"__MACOSX/._two.txt") extendedAttributes]
                 objectForKey:@"org.example.sidecar"] copy],
             Bytes(@"kept"), "what the sidecar held is in the companion");
  NSString *result = ExtractCopy(queue, delegate, root, zip, @"topout");
  PASS_EQUAL(Attr(P(result, @"one.txt"), @"com.apple.FinderInfo"), Label(3),
             "a top file gets its label back");
  PASS_EQUAL(Attr(P(result, @"two.txt"), @"org.example.sidecar"), Bytes(@"kept"),
             "and the other its attribute");
  PASS_EQUAL(Companions(P(root, @"topout")), (@[]), "nothing is left over");
  END_SET("S-OPS-709 the top item's companion, and a sidecar of the item")

  START_SET("S-OPS-709 a tar carries ._ members beside the items")
  if (!haveTool || !attributes) {
    SKIP("bsdtar or user attributes are not available")
  }
  NSString *work = P(root, @"tarsrc");
  MakeFolder(root, @"tarsrc");
  MakeFolder(work, @"t");
  WriteText(P(P(work, @"t"), @"f.txt"), @"tarred");
  GSAppleDouble *ad = [[[GSAppleDouble alloc] init] autorelease];
  [ad setFinderInfo:Label(4)];
  [ad setXattr:Bytes(@"q/0081;5f000000;Browser;") forKey:@"com.apple.quarantine"];
  [[ad appleDoubleData] writeToFile:P(P(work, @"t"), @"._f.txt") atomically:NO];
  GSAppleDouble *zero = [[[GSAppleDouble alloc] init] autorelease];
  [zero setFinderInfo:Label(0)];
  [[zero appleDoubleData] writeToFile:P(P(work, @"t"), @"._z.txt") atomically:NO];
  WriteText(P(P(work, @"t"), @"z.txt"), @"z");
  WriteText(P(P(work, @"t"), @"._junk"), @"no AppleDouble");
  WriteText(P(P(work, @"t"), @"junk"), @"junk");
  RunShell([NSString stringWithFormat:@"cd '%@' && bsdtar -cf t.tar t", work]);
  NSString *result = ExtractCopy(queue, delegate, root, P(work, @"t.tar"), @"tarout");
  PASS_EQUAL(Attr(P(result, @"f.txt"), @"com.apple.FinderInfo"), Label(4),
             "the ._ member gives its item the label");
  PASS_EQUAL(Attr(P(result, @"f.txt"), @"com.apple.quarantine"), Bytes(@"0081;5f000000;Browser;"),
             "and the quarantine without its q/ prefix");
  PASS(Attr(P(result, @"z.txt"), @"com.apple.FinderInfo") == nil,
       "an all-zero FinderInfo sets nothing");
  PASS_EQUAL(Companions(result), (@[ @"._junk" ]),
             "the ._ member is gone; one that is no AppleDouble stays a file");
  END_SET("S-OPS-709 a tar carries ._ members beside the items")

  START_SET("S-OPS-709 an archive of the old application")
  if (!haveTool || !attributes) {
    SKIP("bsdtar or user attributes are not available")
  }
  NSString *result = ExtractCopy(queue, delegate, root, @"Fixtures/classic-compress.zip", @"old");
  PASS_EQUAL(result, P(P(root, @"old"), @"proj"), "it extracts to its folder");
  PASS(HasAttributes(P(result, @"labeled.txt"), @{
         @"com.apple.FinderInfo" : Label(6),
         @"com.apple.metadata:kMDItemFinderComment" : Bytes(@"a comment of the item"),
         @"com.apple.ResourceFork" : Bytes(@"resource fork bytes"),
         @"com.apple.quarantine" : Bytes(@"0081;5f000000;Browser;"),
         @"org.example.note" : Bytes(@"a note")
       }),
       "the file has its label, comment, fork, quarantine and attribute");
  PASS_EQUAL(Attr(result, @"com.apple.FinderInfo"), Label(2), "the folder has its label");
  PASS_EQUAL(Companions(P(root, @"old")), (@[]), "nothing is left over");
  END_SET("S-OPS-709 an archive of the old application")

  START_SET("S-OPS-709 a zip of the classic desktop's Compress")
  if (!haveTool || !attributes) {
    SKIP("bsdtar or user attributes are not available")
  }
  NSString *result =
      ExtractCopy(queue, delegate, root, E29 @"/proj-labelled-folder-finder.zip", @"classic");
  PASS_EQUAL(result, P(P(root, @"classic"), @"proj"), "it extracts to its folder");
  NSData *folderInfo = Attr(result, @"com.apple.FinderInfo");
  PASS([folderInfo length] == 32 && ((const unsigned char *)[folderInfo bytes])[9] == 0x04,
       "the zipped folder's label is on the result (%s)", [[folderInfo description] UTF8String]);
  PASS([Attr(P(result, @"subfolder"), @"com.apple.FinderInfo") length] == 32,
       "a subfolder has its FinderInfo");
  PASS([Attr(P(result, @"commentonly.txt"), @"com.apple.metadata:kMDItemFinderComment") length] > 0,
       "a comment is an attribute");
  PASS([Attr(P(result, @"bigxattr.txt"), @"org.example.big") length] == 300,
       "a 300 byte attribute is an attribute");
  NSData *storeInfo = Attr(P(result, @".DS_Store"), @"com.apple.FinderInfo");
  PASS([storeInfo length] == 32 && ((const unsigned char *)[storeInfo bytes])[8] == 0x40 &&
           Exists(P(result, @".DS_Store")),
       "the zipped store is kept, invisible as its companion says");
  PASS_EQUAL(Companions(P(root, @"classic")),
             (@[ @"proj/._labeled.txt", @"proj/subfolder/._Icon\r" ]),
             "a 70 KB icon fork too large for an attribute stays in the item's sidecar");
  GSAppleDouble *kept = [[[GSAppleDouble alloc]
      initWithData:[NSData dataWithContentsOfFile:P(result, @"._labeled.txt")]] autorelease];
  PASS([[kept resourceFork] length] > 65536, "with its whole fork");
  END_SET("S-OPS-709 a zip of the classic desktop's Compress")

  START_SET("S-OPS-709 a volume without attributes keeps the sidecars")
  if (!haveTool || !attributes) {
    SKIP("bsdtar or user attributes are not available")
  }
  GWXattrSetRefusedForTesting(YES);
  NSString *result = ExtractCopy(queue, delegate, root, @"Fixtures/classic-compress.zip", @"fat");
  GWXattrSetRefusedForTesting(NO);
  PASS_EQUAL(Companions(P(root, @"fat")), (@[ @"._proj", @"proj/._labeled.txt" ]),
             "the companions become the items' sidecars, no __MACOSX is left");
  PASS_EQUAL(result, P(P(root, @"fat"), @"proj"), "the folder is still the result");
  END_SET("S-OPS-709 a volume without attributes keeps the sidecars")

  (void)fm;
  RemoveFolder(root);
  [pool release];
  return 0;
}
