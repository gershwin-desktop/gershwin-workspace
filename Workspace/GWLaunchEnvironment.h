/*
 * Copyright (c) 2026 Joseph Maloney
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef GWLAUNCHENVIRONMENT_H
#define GWLAUNCHENVIRONMENT_H

#import <Foundation/Foundation.h>

/* Whether the executable at `path` is a binary of another operating system
 * than the one Workspace runs on: on NextBSD, FreeBSD, NetBSD and OpenBSD an
 * ELF file that carries neither the system's EI_OSABI nor its ABI-tag note
 * (a Linux program, run by the system's Linux compatibility), or one of
 * another ELF class or byte order.  The kernel tells native binaries from
 * the others by the same marks.  Scripts, unreadable files and every file
 * on a Linux host count as native, so nothing changes for them. */
extern BOOL GWIsForeignExecutable(NSString *path);

/* A copy of `environment` with the groups of `table` (its format is described
 * in Resources/ToolkitEnvironment.plist) whose required paths all exist:
 * their Lists in front of the colon-separated variables, their Variables
 * where the name is not set yet.  With `foreign`, every variable under
 * Lists, LD_PRELOAD and LD_LIBRARY_PATH are removed instead: native libraries
 * and plugins cannot load into such a program, and its run-time linker only
 * complains about them. */
extern NSDictionary *GWEnvironmentWithToolkitTable(NSDictionary *environment,
                                                   NSArray *table,
                                                   BOOL foreign);

/* `environment` (nil: this process' own) for launching `path`, with the table
 * in the application's resources, ToolkitEnvironment.plist. */
extern NSDictionary *GWEnvironmentForExecutable(NSString *path,
                                                NSDictionary *environment);

#endif
