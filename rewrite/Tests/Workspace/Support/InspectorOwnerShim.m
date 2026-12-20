/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Info window owner's own source, built with ARC like the application,
 * so a test can hand it windows that are stand-ins and see what it tells
 * them when the file system changes. */

#include "GWInspector.m"

/* The stand-ins the window controllers' categories need to link. */
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wincomplete-implementation"
@implementation GWViewerWindowController
@end
@implementation GWDesktopWindowController
@end
#pragma clang diagnostic pop

/* Puts controller among the windows the owner keeps. */
void ShimAddWindow(GWInspector *inspector, GWInspectorWindowController *controller)
{
  [[inspector valueForKey:@"_windows"] addObject:controller];
}
