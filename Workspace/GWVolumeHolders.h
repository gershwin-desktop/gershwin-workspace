/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>

/* The processes that keep a volume busy, so the person can see who is
 * using it before it is forced off. */
@interface GWVolumeHolders : NSObject

/* Each entry is a dictionary with "pid" (NSNumber) and "name" (NSString):
 * a process with a file open on the path or with its working directory
 * there. Empty when nothing uses it. */
+ (NSArray *)processesUsingPath:(NSString *)path;

/* Reads the output of "fstat -f <path>" (FreeBSD, OpenBSD, NetBSD) into
 * the same entries as processesUsingPath:. The header and any line without
 * a pid are skipped; a process with several open files is listed once. */
+ (NSArray *)processesInFstatOutput:(NSString *)output;

/* Sends SIGKILL to each listed process except this one. YES when every
 * listed process was ended. Only call this after the person agreed. */
+ (BOOL)quitProcesses:(NSArray *)holders;

@end
