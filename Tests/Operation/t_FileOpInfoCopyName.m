/* t_FileOpInfoCopyName.m - a duplicate, or an item put in the Trash next to
 * one of the same name, is called "name copy.ext", then "name copy 2.ext",
 * and never takes the name of an item already there.
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */
/* FileOpInfo.h uses AppKit types without importing AppKit. */
#import <AppKit/AppKit.h>

#import "FileOpInfo.h"
#import "Testing.h"

static void touch(NSString *dir, NSString *name)
{
  [[NSData data] writeToFile:[dir stringByAppendingPathComponent:name] atomically:NO];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_copyname_%d", (int)getpid()]];

  [NSUserDefaults setUserLanguages:[NSArray arrayWithObject:@"English"]];
  [FileOpInfo setStringsBundle:[NSBundle bundleWithPath:[[fm currentDirectoryPath]
                                                            stringByAppendingPathComponent:
                                                                @"../../Workspace/Resources"]]];
  [fm createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:NULL];

  touch(dir, @"big.dat");
  PASS_EQUAL([FileOpInfo nameForCopyOfName:@"big.dat" inDirectory:dir], @"big copy.dat",
             "the first copy is called name copy.ext");

  touch(dir, @"big copy.dat");
  PASS_EQUAL([FileOpInfo nameForCopyOfName:@"big.dat" inDirectory:dir], @"big copy 2.dat",
             "the next one is numbered");

  PASS_EQUAL([FileOpInfo nameForCopyOfName:@"Folder" inDirectory:dir], @"Folder copy",
             "a name without an extension gets no dot");

  PASS_EQUAL([FileOpInfo nameForCopyOfName:@".profile" inDirectory:dir], @".profile copy",
             "a hidden file keeps its leading dot");

  [fm removeItemAtPath:dir error:NULL];
  [arp release];
  return 0;
}
