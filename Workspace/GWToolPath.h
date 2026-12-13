/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* GWToolPath.h - where a command line tool that Workspace runs is
 * installed. */

#ifndef GWTOOLPATH_H
#define GWTOOLPATH_H

#import <Foundation/Foundation.h>

/* The executable "name" as a shell finds it, in $PATH, and after that in
 * the system's standard directories (_PATH_STDPATH): mount tools live in
 * /sbin or /usr/sbin, which a desktop session's $PATH often leaves out.
 * nil when the tool is not installed or name is not a plain tool name. */
NSString *GWPathOfTool(NSString *name);

#endif
