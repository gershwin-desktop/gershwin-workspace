/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Which items Blue opens: classic applications and documents, told by their
 * type and creator rather than by a name, and classic disk images.  And what
 * opening the classic files that need more than that does: archives are
 * expanded, a resource fork file goes to what it belongs to, and a program
 * runs in an environment that can run it. */

#import <Foundation/Foundation.h>

/* The application's name, nil when it is not installed. */
NSString *GWClassicApplication(void);

/* YES when path is Blue's to open.  A file whose extension some application
 * claims stays with that application, except a classic application, whose
 * type says it all. */
BOOL GWOpensInClassicEnvironment(NSString *path);

/* Opens a classic archive, resource fork file or application that has to be
 * treated its own way; NO for anything else, which opens as usual. */
BOOL GWOpenClassicPath(NSString *path);

/* The application's delegate expands archives, as Extract does. */
@protocol GWClassicArchiveExpander
- (void)expandClassicArchiveAtPath:(NSString *)path;
@end
