/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Q-B-0011: a file that is not named like an AppImage, and a folder, are
 * ruled out by name and kind alone: no look at the file, no background
 * work, the generic icon. */

#import "GWAppImageIcons.m"
#import "GWExternalTool.m"
#import "Testing.h"
#include <unistd.h>

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gw-appimg-%d", getpid()]];
  NSFileManager *files = [NSFileManager defaultManager];
  NSString *text = [root stringByAppendingPathComponent:@"notes.txt"];
  NSString *folder = [root stringByAppendingPathComponent:@"Fake.AppImage"];

  [files createDirectoryAtPath:folder withIntermediateDirectories:YES attributes:nil error:NULL];
  /* The AppImage magic under another name must not matter. */
  [[NSData dataWithBytes:"\x7f"
                         "ELF\2\1\1\0AI\2"
                  length:11] writeToFile:text atomically:NO];

  START_SET("Q-B-0011 ordinary names are ruled out at once")
  PASS(GWAppImageIconForItem([GWItem itemAtPath:text], 32) == nil,
       "a plain file with the magic but another name has the generic icon");
  PASS(GWAppImageIconForItem([GWItem itemAtPath:folder], 32) == nil,
       "a folder named like an AppImage has the generic icon");
  PASS(GWAppImageIconForItem([GWItem itemAtPath:[root stringByAppendingPathComponent:@"none"]],
                             32) == nil,
       "a path that does not exist has the generic icon");
  END_SET("Q-B-0011 ordinary names are ruled out at once")

  [files removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
