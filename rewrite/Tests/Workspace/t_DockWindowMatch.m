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
  /* A wrapper bundle names its program's class under the key the wrapper
   * maker writes. */
  NSString *wrapper = [folder stringByAppendingPathComponent:@"Brave Origin.app"];
  NSString *wrapperResources = [wrapper stringByAppendingPathComponent:@"Resources"];
  [[NSFileManager defaultManager] createDirectoryAtPath:wrapperResources
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  [@{
    @"GSX11WindowClass" : @"brave-browser",
    @"GWWindowClass" : @[ @"Navigator" ]
  } writeToFile:[wrapperResources stringByAppendingPathComponent:@"Info-gnustep.plist"]
      atomically:YES];
  NSArray *wrapped = GWWindowClassNamesOfBundle(wrapper);
  PASS([wrapped containsObject:@"braveorigin"] && [wrapped containsObject:@"bravebrowser"] &&
           [wrapped containsObject:@"navigator"],
       "a wrapper answers to the class it declares under GSX11WindowClass as well");
  [[NSFileManager defaultManager] removeItemAtPath:folder error:NULL];
  END_SET("S-PLAT-508 window scan")

  /* (T-039) */
  START_SET("S-DOCK-012 applications that ask for no tile")
  NSString *place = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_DockNoTile-%d", (int)getpid()]];
  NSString *quiet = [place stringByAppendingPathComponent:@"Quiet.app"];
  NSString *plain = [place stringByAppendingPathComponent:@"Plain.app"];
  for (NSString *bundle in @[ quiet, plain ]) {
    [[NSFileManager defaultManager]
              createDirectoryAtPath:[bundle stringByAppendingPathComponent:@"Resources"]
        withIntermediateDirectories:YES
                         attributes:nil
                              error:NULL];
  }
  /* A window manager declares it in its bundle and has no identifier. */
  [@{ @"GSSuppressAppIcon" : @"YES", @"NSExecutable" : @"Quiet" }
      writeToFile:[quiet stringByAppendingPathComponent:@"Resources/Info-gnustep.plist"]
       atomically:YES];
  [@{ @"NSExecutable" : @"Plain" }
      writeToFile:[plain stringByAppendingPathComponent:@"Resources/Info-gnustep.plist"]
       atomically:YES];
  PASS(GWBundleAsksForNoDockTile(quiet), "the bundle's own GSSuppressAppIcon is honoured");
  PASS(!GWBundleAsksForNoDockTile(plain), "a bundle that does not ask gets a tile");
  [[NSUserDefaults standardUserDefaults] setPersistentDomain:@{
    @"GSSuppressAppIcon" : @YES
  }
                                                     forName:@"Plain"];
  PASS(GWBundleAsksForNoDockTile(plain),
       "the default in the domain named after the executable is honoured");
  [[NSUserDefaults standardUserDefaults] removePersistentDomainForName:@"Plain"];
  [[NSFileManager defaultManager] removeItemAtPath:place error:NULL];
  END_SET("S-DOCK-012 applications that ask for no tile")

  [pool release];
  return 0;
}
