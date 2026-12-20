/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-PLAT-001: exactly one module includes the X11 headers.  The window
 * system code is the only place that may talk to Xlib; everything else
 * asks it for typed answers, so a port to a back end without X11 changes
 * one file.  The test reads the application's sources (the tree's Core,
 * Platform, Workspace, CoreServices and Extensions folders) and lists the
 * files that include an X11 header. */

#import "Testing.h"
#import <Foundation/Foundation.h>

/* The sources of one folder of the tree, leaving out build products and
 * the framework copies of the headers. */
static NSArray *SourcesBelow(NSString *root)
{
  NSFileManager *manager = [NSFileManager defaultManager];
  NSMutableArray *found = [NSMutableArray array];
  NSDirectoryEnumerator *walker = [manager enumeratorAtPath:root];
  NSString *relative;

  while ((relative = [walker nextObject]) != nil) {
    NSString *name = [relative lastPathComponent];
    if ([name isEqualToString:@"obj"] || [name hasSuffix:@".framework"] ||
        [name hasSuffix:@".app"] || [name isEqualToString:@"derived_src"]) {
      [walker skipDescendents];
      continue;
    }
    if ([name hasSuffix:@".m"] || [name hasSuffix:@".h"] || [name hasSuffix:@".mm"] ||
        [name hasSuffix:@".c"]) {
      [found addObject:[root stringByAppendingPathComponent:relative]];
    }
  }
  return found;
}

/* Whether a line is a preprocessor include of an X11 header. */
static BOOL IncludesXlib(NSString *line)
{
  NSString *trimmed = [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];

  if (![trimmed hasPrefix:@"#include"] && ![trimmed hasPrefix:@"#import"]) {
    return NO;
  }
  return [trimmed rangeOfString:@"X11/"].location != NSNotFound ||
         [trimmed rangeOfString:@"<Xlib"].location != NSNotFound;
}

int main(void)
{
  @autoreleasepool {
    NSArray *roots = @[ @"../../Core", @"../../Platform", @"../../Workspace", @"../../CoreServices",
                        @"../../Extensions" ];
    NSMutableArray *includers = [NSMutableArray array];
    NSUInteger scanned = 0;

    START_SET("S-PLAT-001 one module includes the X11 headers")
    for (NSString *root in roots) {
      for (NSString *path in SourcesBelow(root)) {
        NSString *text = [NSString stringWithContentsOfFile:path
                                                   encoding:NSUTF8StringEncoding
                                                      error:NULL];
        scanned++;
        for (NSString *line in [text componentsSeparatedByString:@"\n"]) {
          if (IncludesXlib(line)) {
            [includers addObject:[path lastPathComponent]];
            break;
          }
        }
      }
    }
    PASS(scanned > 100, "the sources of the tree were found (%lu)", (unsigned long)scanned);
    PASS_EQUAL(includers, (@[ @"GWWindowServer.m" ]),
               "only the window server includes an X11 header");
    END_SET("S-PLAT-001 one module includes the X11 headers")
  }
  return 0;
}
