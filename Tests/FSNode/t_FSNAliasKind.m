/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* An alias file is an Alias in the Kind column, whatever kind of item it
 * leads to; an empty file that is no alias keeps the kind of its name. */

#import "FSNAlias.h"
#import "FSNode.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"fsnalias-%d", (int)getpid()]];
  NSString *original = [root stringByAppendingPathComponent:@"Notes.txt"];
  NSString *empty = [root stringByAppendingPathComponent:@"Empty.txt"];
  NSString *alias;

  [NSApplication sharedApplication];
  [fm createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:NULL];
  [@"notes" writeToFile:original atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  [@"" writeToFile:empty atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  alias = [FSNAlias writeAliasFileForPath:original inDirectory:root];

  PASS_EQUAL([[FSNode nodeWithPath:alias] typeDescription], @"Alias", "an alias file is an Alias");
  PASS_EQUAL([[FSNode nodeWithPath:empty] typeDescription],
             [[FSNode nodeWithPath:original] typeDescription],
             "an empty file that is no alias keeps the kind of its name");

  [fm removeItemAtPath:root error:NULL];
  [arp release];
  return 0;
}
