/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-PLAT-801, S-PLAT-802: the implementation a system without X11 (the
 * Windows build) compiles, selected here on any system by building the
 * window server without GW_HAVE_X11, under other class names so it lives
 * beside the linked framework. */

#define GWWindowServer GWStubWindowServer
#define GWClientWindow GWStubClientWindow
#undef GW_HAVE_X11
#include "../../Platform/GWWindowServer.m"
#undef GWWindowServer
#undef GWClientWindow

#import "Testing.h"

int main(void)
{
  @autoreleasepool {
    GWStubWindowServer *server = [GWStubWindowServer sharedServer];
    GWFrameExtents extents;
    NSRect rect;
    NSPoint point;
    NSInteger primary = 7;
    long values[2] = { 1, 2 };
    BOOL raised = NO;

    START_SET("S-PLAT-801, S-PLAT-802 the stub window server")
    PASS(server != nil && server == [GWStubWindowServer sharedServer], "one shared stub");
    PASS(![server connected] && [server rootWindow] == 0 && [server windowIDForWindow:nil] == 0,
         "no display, no root, no windows");
    PASS(NSEqualSizes([server rootSize], NSZeroSize) &&
             [[server monitorRectsWithPrimaryIndex:&primary] count] == 0 && primary == -1,
         "no monitors");
    @try {
      PASS(![server sendMessage:@"_NET_ACTIVE_WINDOW" forWindow:1 values:values count:2 toRoot:YES],
           "no client messages");
      PASS([server longsOfProperty:@"X" window:1] == nil &&
               ![server setLongs:values count:2 type:@"CARDINAL" property:@"X" window:1] &&
               [server stringOfProperty:@"X" window:1] == nil &&
               ![server setString:@"a" property:@"X" window:1],
           "no properties");
      [server deleteProperty:@"X" window:1];
      [server synchronize];
      [server drainEvents];
      [server watchPropertiesOfWindow:1
                              handler:^(GWWindowID w, NSString *p){
                              }];
      [server close];
      PASS(![server hasCompositingManager] && ![server setType:GWWindowTypeDock forWindow:1] &&
               ![server setPid:1 forWindow:1] &&
               ![server setInputRect:NSMakeRect(0, 0, 1, 1) forWindow:1] &&
               ![server reserveRect:NSMakeRect(0, 0, 1, 1) atEdge:GWScreenEdgeBottom forWindow:1],
           "no types, shapes or struts");
      PASS(![server getWorkArea:&rect] &&
               ![server getFrameExtents:&extents ofWindow:1 attempts:3] &&
               ![server getContentRect:&rect ofWindow:1],
           "no work area or frames");
      PASS(![server activateWindow:1] && ![server activateApplicationWithPid:1] &&
               ![server setFullScreen:YES forWindow:1] && ![server isFullScreen:1] &&
               ![server minimizeWindow:1] && ![server closeWindow:1] &&
               ![server setIconGeometry:NSMakeRect(0, 0, 1, 1) forWindow:1],
           "no activation, full screen or hiding");
      [server setSpatialPathProperty:@"_P"];
      PASS(![server setSpatialPath:@"/" forWindow:1] &&
               [server takeNavigationRequestOfWindow:1] == nil,
           "the spatial path only stays with its owner");
      PASS(![server supportsWindowAnimations] &&
               ![server requestBirthAnimationFrom:NSZeroRect to:NSZeroRect type:0 forWindow:1] &&
               ![server requestCloseAnimationOfWindow:1 to:NSZeroRect],
           "the birth and close animations are off");
      PASS(![server getPointerLocation:&point] &&
               ![server pointerIsOverForeignWindowOfPid:1 skipping:nil] &&
               ![server optionKeyIsDown] && ![server commandKeyIsDown] &&
               ![server escapeKeyIsDown] && [[server clientWindowsForTaskbar:YES] count] == 0 &&
               [[server clientWindowsForTaskbar:NO] count] == 0,
           "no pointer ownership and no client list");
    }
    @catch (NSException *exception) {
      raised = YES;
    }
    PASS(!raised, "no stub call raises");
    END_SET("S-PLAT-801, S-PLAT-802 the stub window server")
  }
  return 0;
}
