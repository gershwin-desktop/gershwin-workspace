/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The decisions of T-034 that need no window: rename questions
 * (S-CORE-081), spring-loading settings and targets (S-CORE-093,
 * S-CORE-094), moving icons inside a view (S-CORE-087), the drag picture
 * (S-CORE-085), the Dock's name label
 * (S-DOCK-056) and Open With (S-PREF-401). */

#include "GWInteractionRules.m"
#import "Testing.h"

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("rename questions")
  PASS_EQUAL(GWNameExtension(@"report.txt"), @"txt", "the extension follows the last dot");
  PASS_EQUAL(GWNameExtension(@".profile"), @"", "a leading dot begins no extension");
  PASS_EQUAL(GWNameExtension(@"notes."), @"", "a trailing dot begins no extension");
  PASS_EQUAL(GWNameExtension(@"archive.tar.gz"), @"gz", "only the last part counts");
  PASS(GWRenameQuestionsFor(@"a.txt", @"b.txt", NO) == GWRenameQuestionNone,
       "a new base name asks nothing");
  PASS(GWRenameQuestionsFor(@"a.txt", @".a.txt", NO) == GWRenameQuestionHidden,
       "a name that starts with a dot asks about hiding");
  PASS(GWRenameQuestionsFor(@".a", @".b", NO) == GWRenameQuestionNone,
       "a hidden item that stays hidden asks nothing");
  PASS(GWRenameQuestionsFor(@"a.txt", @"a.md", NO) == GWRenameQuestionExtension,
       "a changed extension asks which to keep");
  PASS(GWRenameQuestionsFor(@"a.txt", @"a", NO) == GWRenameQuestionExtension,
       "a removed extension asks which to keep");
  PASS(GWRenameQuestionsFor(@"a", @"a.txt", NO) == GWRenameQuestionNone,
       "adding an extension to a file without one asks nothing");
  PASS(GWRenameQuestionsFor(@"Folder", @"Folder.app", YES) == GWRenameQuestionFolderExtension,
       "a plain folder given an extension asks first");
  PASS(GWRenameQuestionsFor(@"Folder.old", @"Folder.new", YES) == GWRenameQuestionNone,
       "a folder that had an extension asks nothing");
  PASS(GWRenameQuestionsFor(@"a.txt", @".a.md", NO) ==
           (GWRenameQuestionHidden | GWRenameQuestionExtension),
       "both questions can be due");
  PASS_EQUAL(GWNameWithExtension(@"b.md", @"txt"), @"b.txt",
             "keeping re-applies the old extension");
  PASS_EQUAL(GWNameWithExtension(@"b", @"txt"), @"b.txt", "keeping adds back a removed one");
  PASS_EQUAL(GWNameWithExtension(@"b.md", @""), @"b", "an empty extension removes it");
  PASS(GWRenameClickDelay(0.3) == 0.3, "a click on a name waits for the double-click interval");
  PASS(GWRenameClickDelay(0) == 0.5, "or half a second when the toolkit reports none");
  END_SET("rename questions")

  START_SET("spring-loading")
  PASS(GWSpringEnabledFromValue(nil), "spring-loading is on by default");
  PASS(!GWSpringEnabledFromValue([NSNumber numberWithBool:NO]), "it can be switched off");
  PASS(GWSpringDelayFromValue(nil) == 0.5, "the delay is 0.5 seconds by default");
  PASS(GWSpringDelayFromValue([NSNumber numberWithDouble:0.01]) == 0.1, "a short delay is clamped");
  PASS(GWSpringDelayFromValue(@"9") == 2.0, "a long delay is clamped");
  PASS(GWSpringDelayFromValue(@"junk") == 0.5, "an unreadable delay is the default");
  PASS(GWSpringFlashStep > 0.03, "a flash step is longer than the 30 ms between drag updates");
  PASS(!GWSpringFlashHighlighted(0) && GWSpringFlashHighlighted(1) &&
           !GWSpringFlashHighlighted(2) && GWSpringFlashHighlighted(3),
       "the folder flashes twice in four steps");
  NSArray *dragged = [NSArray arrayWithObjects:@"/tmp/a", @"/tmp/b", nil];
  PASS(GWSpringPathIsDragged(@"/tmp/a", dragged), "a dragged folder does not spring");
  PASS(GWSpringPathIsDragged(@"/tmp/a/sub", dragged), "a folder inside a dragged one does not");
  PASS(!GWSpringPathIsDragged(@"/tmp/ab", dragged), "a sibling with a longer name does");
  END_SET("spring-loading")

  START_SET("moving icons inside a view")
  NSArray *own = [NSArray arrayWithObjects:@"/tmp/a/x.txt", @"/tmp/a/y.txt", nil];
  PASS(GWDragStaysInFolder(own, @"/tmp/a"),
       "S-CORE-087 icons dropped on the background of their own folder only move there");
  PASS(GWDragStaysInFolder(own, @"/tmp/a/"), "a trailing slash names the same folder");
  PASS(!GWDragStaysInFolder(own, @"/tmp/a/sub"),
       "S-CORE-096 a folder their window sprang open to takes them in");
  PASS(!GWDragStaysInFolder([NSArray arrayWithObjects:@"/tmp/a/x.txt", @"/tmp/b/y.txt", nil],
                            @"/tmp/a"),
       "items from another folder are no move inside");
  PASS(!GWDragStaysInFolder([NSArray array], @"/tmp/a"), "nothing dragged is no move inside");
  END_SET("moving icons inside a view")

  START_SET("drag picture")
  NSArray *rects =
      [NSArray arrayWithObjects:[NSValue valueWithRect:NSMakeRect(10, 10, 32, 32)],
                                [NSValue valueWithRect:NSMakeRect(100, 50, 32, 32)], nil];
  PASS(NSEqualRects(GWDragPictureFrame(rects, 4), NSMakeRect(6, 6, 130, 80)),
       "the picture covers every icon with a clear margin");
  PASS(NSIsEmptyRect(GWDragPictureFrame([NSArray array], 4)), "no icons, no picture");
  PASS(GWDragPictureMargin >= 4, "the margin keeps a compositor from shadowing the square");
  END_SET("drag picture")

  START_SET("Dock label")
  NSRect screen = NSMakeRect(0, 0, 800, 600);
  NSRect box =
      GWDockLabelBox(NSMakeRect(380, 0, 48, 48), NSMakeSize(80, 20), GWScreenEdgeBottom, screen, 6);
  PASS(NSEqualRects(box, NSMakeRect(364, 54, 80, 20)), "above a bottom Dock, centred on the tile");
  box = GWDockLabelBox(NSMakeRect(0, 300, 48, 48), NSMakeSize(80, 20), GWScreenEdgeLeft, screen, 6);
  PASS(NSEqualRects(box, NSMakeRect(54, 314, 80, 20)), "right of a left Dock");
  box = GWDockLabelBox(NSMakeRect(752, 300, 48, 48), NSMakeSize(80, 20), GWScreenEdgeRight, screen,
                       6);
  PASS(NSEqualRects(box, NSMakeRect(666, 314, 80, 20)), "left of a right Dock");
  box =
      GWDockLabelBox(NSMakeRect(380, 552, 48, 48), NSMakeSize(80, 20), GWScreenEdgeTop, screen, 6);
  PASS(NSEqualRects(box, NSMakeRect(364, 526, 80, 20)), "below a top Dock");
  box =
      GWDockLabelBox(NSMakeRect(0, 0, 48, 48), NSMakeSize(200, 20), GWScreenEdgeBottom, screen, 6);
  PASS(NSMinX(box) == 0, "a label at the corner is kept on the screen");
  END_SET("Dock label")

  START_SET("Open With")
  NSData *resource = GWApplicationBindingResource(@"/Applications/TextEdit.app");
  PASS([resource length] == 1028, "the binding resource is 1028 bytes");
  PASS(((const unsigned char *)[resource bytes])[3] == 26, "it starts with the path's length");
  PASS_EQUAL(GWApplicationInBindingResource(resource), @"/Applications/TextEdit.app",
             "the binding reads back");
  PASS(GWApplicationInBindingResource([NSData dataWithBytes:"\0\0\4\0" length:4]) == nil,
       "a length beyond the data is refused");
  PASS(GWApplicationBindingResource([@"" stringByPaddingToLength:1100
                                                      withString:@"x"
                                                 startingAtIndex:0]) == nil,
       "a path too long for the resource is refused");
  NSArray *order = GWOpenWithOrder(
      [NSArray arrayWithObjects:@"zed", @"TextEdit", @"Atom", @"TextEdit", nil], @"TextEdit");
  PASS_EQUAL(order, ([NSArray arrayWithObjects:@"TextEdit", @"Atom", @"zed", nil]),
             "the default first, then the others by name, each once");
  PASS_EQUAL(GWOpenWithMenuTitle(@"TextEdit.app"), @"TextEdit",
             "the menu names an application without its suffix and without a default mark");
  PASS_EQUAL(GWOpenWithMenuTitle(@"TextEdit"), @"TextEdit", "a name without the suffix stays");
  PASS_EQUAL(GWOpenWithMenuTitle(@"Abiword.app.app"), @"Abiword.app", "only the last suffix goes");
  PASS_EQUAL(GWOpenWithMenuTitle(@"Notes.txt"), @"Notes.txt", "another extension stays");
  PASS_EQUAL(GWOpenWithOrder([NSArray arrayWithObject:@"b"], @"a"),
             ([NSArray arrayWithObjects:@"a", @"b", nil]), "a default nobody lists still leads");
  PASS_EQUAL(GWOpenWithCommonNames([NSArray arrayWithObjects:@"c", @"a", @"b", nil],
                                   [NSArray arrayWithObjects:@"b", @"c", @"x", nil]),
             ([NSArray arrayWithObjects:@"c", @"b", nil]),
             "the common applications keep the order of the first list");
  PASS([GWOpenWithCommonNames([NSArray arrayWithObject:@"a"], [NSArray array]) count] == 0,
       "nothing in common leaves nothing");
  PASS_EQUAL(
      GWUniqueStandardPaths([NSArray
          arrayWithObjects:@"/a/b", @"rel", @"/a/./b", @"/a//c", [NSNull null], @"/a/b", nil]),
      ([NSArray arrayWithObjects:@"/a/b", @"/a/c", nil]),
      "paths are made standard, once each in first-seen order, relative and odd ones left out");
  NSDictionary *info = GWAppForExtensionUserInfo(@"TextEdit", [NSArray arrayWithObject:@"txt"]);
  PASS_EQUAL([info objectForKey:@"app"], @"TextEdit", "the notice names the application");
  PASS_EQUAL([info objectForKey:@"exts"], [NSArray arrayWithObject:@"txt"], "and the extensions");
  PASS([[info objectForKey:GWSettingsSenderKey] intValue] == getpid(),
       "and the sender, so the poster does not apply it again (S-CORE-110)");
  END_SET("Open With")

  START_SET("S-DESK-039 disks are not dropped")
  GWMountEntry *disk = [[[GWMountEntry alloc] initWithMountPoint:@"/Volumes/Disk"
                                                          device:@"/dev/sdb1"
                                                  fileSystemType:@"ext4"
                                                         options:@"rw"] autorelease];
  NSArray *table = [NSArray arrayWithObject:disk];
  PASS(GWPathIsMountPoint(@"/Volumes/Disk/", table), "a mount point is a disk");
  PASS(!GWPathIsMountPoint(@"/Volumes/Disk/file", table), "a file inside it is not");
  PASS(GWPathsAreAllMountPoints([NSArray arrayWithObject:@"/Volumes/Disk"], table),
       "a drag of only disks is a drag of disks");
  PASS(!GWPathsAreAllMountPoints([NSArray arrayWithObjects:@"/Volumes/Disk", @"/tmp", nil], table),
       "a mixed drag is not");
  PASS(!GWPathsAreAllMountPoints([NSArray array], table), "an empty drag is not");
  NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:@"t_desk039"];
  [[NSFileManager defaultManager] createDirectoryAtPath:folder
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  NSArray *first = GWMountsOfDragSession(7);
  PASS(GWFolderDropOperation([NSArray arrayWithObject:@"/"], folder, 0, NO, first) ==
           NSDragOperationNone,
       "the root disk is not dropped on a folder");
  PASS(GWMountsOfDragSession(7) == first, "the updates of one drag share one reading of the table");
  PASS(GWMountsOfDragSession(8) != first, "the next drag reads the table anew");
  [[NSFileManager defaultManager] removeItemAtPath:folder error:NULL];
  END_SET("S-DESK-039 disks are not dropped")

  START_SET("S-ISO-005 an image on a volume that takes no files")
  GWMountEntry *stick = [[[GWMountEntry alloc] initWithMountPoint:@"/Volumes/RO"
                                                           device:@"/dev/sdb1"
                                                   fileSystemType:@"iso9660"
                                                          options:@"ro"] autorelease];
  NSArray *table = [NSArray arrayWithObject:stick];
  NSString *iso = [NSTemporaryDirectory() stringByAppendingPathComponent:@"t_iso005.iso"];
  [@"image" writeToFile:iso atomically:NO encoding:NSASCIIStringEncoding error:NULL];
  NSArray *image = [NSArray arrayWithObject:iso];
  PASS(GWDropWritesImage(image, @"/Volumes/RO", 0, table), "an image goes to the image rule");
  PASS(!GWDropWritesImage(image, @"/Volumes/RO", NSAlternateKeyMask, table), "not with Option");
  PASS(!GWDropWritesImage(image, @"/tmp", 0, table), "nor on a folder that is no volume");
  PASS(!GWDropWritesImage([NSArray arrayWithObject:@"/tmp/a.txt"], @"/Volumes/RO", 0, table),
       "nor for another file");
  [[NSFileManager defaultManager] removeItemAtPath:iso error:NULL];
  END_SET("S-ISO-005 an image on a volume that takes no files")

  START_SET("S-DESK-035 S-DESK-043 volume alerts")
  PASS_EQUAL(GWRootEjectRefusalText(@"System Disk"),
             @"\"System Disk\" cannot be ejected, because the system runs from it.",
             "the refusal names the disk as shown");
  PASS_EQUAL(GWRemovalWarningText(@"STICK"),
             @"\"STICK\" was removed without being ejected first.\n\nAlways eject removable "
             @"volumes before unplugging them to prevent data loss and avoid crashes.",
             "a pulled out volume keeps the advice");
  END_SET("S-DESK-035 S-DESK-043 volume alerts")

  [pool release];
  return 0;
}
