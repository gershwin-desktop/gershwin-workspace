/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Workspace > About Workspace: the toolkit's standard information panel,
 * filled from the bundle's Info-gnustep.plist: name, description, the
 * release and commit the build wrote there, authors, website, copyright,
 * licence and the current theme, laid out by the theme.  Asking again
 * brings the same panel forward instead of opening another one
 * (Q-B-0112). */

#import <AppKit/AppKit.h>

@interface GWAboutPanel : NSObject
+ (void)show;
@end
