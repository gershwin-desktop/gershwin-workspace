/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The window scan that gives a program with no connection to Workspace its
 * running dot (S-PLAT-502, S-PLAT-508). */

#include "GWDockWindowMatch.m"
#import "Testing.h"

/* Answers what the scan reads of a client window. */
@interface FakeWindow : NSObject
@property (nonatomic, copy) NSString *windowClass;
@property (nonatomic, copy) NSString *windowInstance;
@property (nonatomic) int pid;
@property (nonatomic) BOOL skipsTaskbar;
@end

@implementation FakeWindow
@synthesize windowClass, windowInstance, pid, skipsTaskbar;
@end

static FakeWindow *Window(NSString *windowClass, NSString *instance, int pid, BOOL skips)
{
  FakeWindow *window = [[FakeWindow new] autorelease];
  window.windowClass = windowClass;
  window.windowInstance = instance;
  window.pid = pid;
  window.skipsTaskbar = skips;
  return window;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("S-PLAT-502 folding")
  PASS_EQUAL(GWFoldedWindowClass(@"Gimp-2.10"), @"gimp2.10", "case and hyphens fold");
  PASS_EQUAL(GWFoldedWindowClass(@"Visual Studio_Code"), @"visualstudiocode",
             "spaces and underscores fold");
  PASS_EQUAL(GWFoldedWindowClass(nil), @"", "a missing class folds to nothing");
  END_SET("S-PLAT-502 folding")

  START_SET("S-PLAT-508 window scan")
  NSString *folder = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString
                                         stringWithFormat:@"t_DockWindowMatch-%d", (int)getpid()]];
  NSString *bundle = [folder stringByAppendingPathComponent:@"Fire Fox.app"];
  NSString *resources = [bundle stringByAppendingPathComponent:@"Resources"];
  [[NSFileManager defaultManager] createDirectoryAtPath:resources
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  [@{ @"GWWindowClass" : @"Navigator" }
      writeToFile:[resources stringByAppendingPathComponent:@"Info-gnustep.plist"]
       atomically:YES];
  NSArray *names = GWWindowClassNamesOfBundle(bundle);
  PASS([names containsObject:@"firefox"] && [names containsObject:@"navigator"],
       "the bundle answers to its name and its declared class");
  NSArray *windows = @[
    Window(@"Firefox", @"tooltip", 40, YES), Window(@"Other", @"other", 41, NO),
    Window(@"Navigator", @"x", 0, NO), Window(@"x", @"fire-fox", 42, NO)
  ];
  PASS(GWProcessOfWindowNamed(windows, names) == 42,
       "a window that skips the taskbar or hides its process is passed over");
  PASS(GWProcessOfWindowNamed(@[ Window(@"Other", @"other", 41, NO) ], names) == 0,
       "a window of another application never counts");
  PASS(GWProcessOfWindowNamed(windows, @[]) == 0, "nothing answers to no name");
  [[NSFileManager defaultManager] removeItemAtPath:folder error:NULL];
  END_SET("S-PLAT-508 window scan")

  [pool release];
  return 0;
}
