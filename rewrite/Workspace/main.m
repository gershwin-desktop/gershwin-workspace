/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWAppDelegate.h"
#import "GWInspector.h"
#import <AppKit/AppKit.h>
#import <GWCore/GWCore.h>
#import <GWPlatform/GWIdleHeapTrim.h>

int main(int argc, const char *argv[])
{
  /* The privileged lock helper runs without any window (S-INSP-205). */
  if (argc == 4 && strcmp(argv[1], "--set-locked") == 0) {
    return GWInspectorLockHelperMain(argv[2], argv[3]);
  }
  /* (T-036) The administrator side of an operation, without any window
   * (S-OPS-012). */
  if (argc == 2 && strcmp(argv[1], GWFileOperationHelperFlag) == 0) {
    return GWAdministratorMain();
  }
  /* Before the first thread is started (S-PLAT-654). */
  GWLimitHeapArenas();
  @autoreleasepool {
    /* The password window of every elevation (sudo -A) says who asks. */
    setenv("ASKPASS_REQUESTER", "Workspace", 1);
    /* Before anything is started: a child gets the environment of the moment
     * it is launched. */
    [[GWSettings sharedSettings] exportScaleFactorToEnvironment];
    [NSApplication sharedApplication];
    /* NSApp keeps its delegate unretained. */
    GWAppDelegate *delegate = [[GWAppDelegate alloc] init];
    [NSApp setDelegate:delegate];
    [NSApp run];
  }
  return 0;
}
