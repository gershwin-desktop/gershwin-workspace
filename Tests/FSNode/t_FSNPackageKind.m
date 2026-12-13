/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* A document saved as a package (an .rtfd folder) is a document of its kind
 * in the Kind column, like the flat file of the same type; only a package
 * whose type has no name is called a package. */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "FSNode.h"

static NSString *makeFolder(NSString *root, NSString *name)
{
  NSString *path = [root stringByAppendingPathComponent: name];

  [[NSFileManager defaultManager] createDirectoryAtPath: path
                            withIntermediateDirectories: YES
                                             attributes: nil
                                                  error: NULL];
  [@"x" writeToFile: [path stringByAppendingPathComponent: @"TXT.rtf"]
         atomically: NO
           encoding: NSUTF8StringEncoding
              error: NULL];
  return path;
}

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
    [NSString stringWithFormat: @"fsnpkg-%d", (int)getpid()]];
  FSNode *rtfd;
  FSNode *kext;

  [NSApplication sharedApplication];
  rtfd = [FSNode nodeWithPath: makeFolder(root, @"Report.rtfd")];
  kext = [FSNode nodeWithPath: makeFolder(root, @"Driver.kext")];

  PASS([rtfd isPackage], "an rtfd folder is a package");
  PASS_EQUAL([rtfd typeDescription], @"Rich Text Document",
             "an rtfd package is described as rich text");
  PASS([kext isPackage], "a kext folder is a package");
  PASS_EQUAL([kext typeDescription], @"Package",
             "a package of a type without a name stays a package");

  [[NSFileManager defaultManager] removeItemAtPath: root error: NULL];
  [arp release];
  return 0;
}
