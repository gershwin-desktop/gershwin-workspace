/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWAppDelegate.h"
#import "GWAppIcon.h"
#import "GWDragEscape.h"
#import "GWInspector.h"
#import <AppKit/AppKit.h>
#import <GWCore/GWCore.h>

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
  @autoreleasepool {
    /* The password window of every elevation (sudo -A) says who asks. */
    setenv("ASKPASS_REQUESTER", "Workspace", 1);
    /* Before anything is started: a child gets the environment of the moment
     * it is launched. */
    [[GWSettings sharedSettings] exportScaleFactorToEnvironment];
    [NSApplication sharedApplication];
    /* Before a window can take part in a drag (S-CORE-117). */
    GWHoldDragPasteboard();
    /* (T-039) Before the Dock and the menu take it; 128 pixels stay sharp
     * at the largest magnified size (S-DOCK-048). */
    [NSApp setApplicationIconImage:GWWorkspaceIcon(128)];
    /* NSApp keeps its delegate unretained. */
    GWAppDelegate *delegate = [[GWAppDelegate alloc] init];
    [NSApp setDelegate:delegate];
    [NSApp run];
  }
  return 0;
}
