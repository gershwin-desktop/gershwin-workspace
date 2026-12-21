/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Q-B-0059: a helper program run on the user's behalf is only taken from
 * an absolute search path entry.  A relative or empty entry stands for the
 * current directory, so a program planted in a folder the user happens to
 * be in must never be picked up. */

#import "GWExternalTool.m"
#import "Testing.h"
#import <objc/runtime.h>
#include <stdlib.h>
#include <unistd.h>

/* NSProcessInfo reads the environment once, so the search path the code
 * under test sees is served by a replacement of -environment. */
static NSString *CurrentPath;

static NSDictionary *FakeEnvironment(id self, SEL command)
{
  return @{ @"PATH" : CurrentPath };
}

static void SetPath(NSString *path)
{
  static BOOL replaced;

  CurrentPath = [path copy];
  if (!replaced) {
    Method method = class_getInstanceMethod([NSProcessInfo class], @selector(environment));
    method_setImplementation(method, (IMP)FakeEnvironment);
    replaced = YES;
  }
}

static void Plant(NSString *folder, NSString *name)
{
  NSString *path = [folder stringByAppendingPathComponent:name];

  [[NSFileManager defaultManager] createDirectoryAtPath:folder
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  [[NSData dataWithBytes:"#!/bin/sh\n" length:10] writeToFile:path atomically:NO];
  [[NSFileManager defaultManager] setAttributes:@{
    NSFilePosixPermissions : @0755
  }
                                   ofItemAtPath:path
                                          error:NULL];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gw-toolpath-%d", getpid()]];
  NSString *absolute = [root stringByAppendingPathComponent:@"abs"];
  NSString *oldDir = [[NSFileManager defaultManager] currentDirectoryPath];

  Plant(absolute, @"gwtool-abs");
  Plant([root stringByAppendingPathComponent:@"rel"], @"gwtool-rel");
  [[NSFileManager defaultManager] changeCurrentDirectoryPath:root];

  START_SET("Q-B-0059 tools come from absolute search path entries only")
  SetPath([NSString stringWithFormat:@"rel:%@", absolute]);
  PASS_EQUAL(GWFindTool(@"gwtool-abs"), [absolute stringByAppendingPathComponent:@"gwtool-abs"],
             "a tool in an absolute entry is found");
  PASS(GWFindTool(@"gwtool-rel") == nil, "a tool in a relative entry is not taken");
  SetPath([NSString stringWithFormat:@":%@", absolute]);
  PASS(GWFindTool(@"gwtool-abs") != nil, "an empty entry does not hide the others");
  Plant(root, @"gwtool-here");
  PASS(GWFindTool(@"gwtool-here") == nil, "an empty entry (the current folder) supplies nothing");
  SetPath(@".");
  PASS(GWFindTool(@"gwtool-here") == nil, "a dot entry supplies nothing");
  END_SET("Q-B-0059 tools come from absolute search path entries only")

  [[NSFileManager defaultManager] changeCurrentDirectoryPath:oldDir];
  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
