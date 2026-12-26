/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Which items Blue opens: classic applications and documents, told by their
 * type and creator rather than by a name, and classic disk images. */

#import <Foundation/Foundation.h>

/* The application's name, nil when it is not installed. */
NSString *GWClassicApplication(void);

/* YES when path is Blue's to open.  A file whose extension some application
 * claims stays with that application. */
BOOL GWOpensInClassicEnvironment(NSString *path);
