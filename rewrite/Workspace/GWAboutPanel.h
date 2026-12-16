/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Workspace > About Workspace: one small panel with the application's
 * icon, name and version.  Asking again brings the same panel forward
 * instead of opening another one (Q-B-0112). */

#import <AppKit/AppKit.h>

@interface GWAboutPanel : NSObject
+ (void)show;
@end
