/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#ifndef _FSNALIASFILE_H_
#define _FSNALIASFILE_H_

#import "FSNAlias.h"

/* Alias FILES as a Finder stores them, as opposed to the bare records in
 * FSNAlias.h.  Reading them goes through GSFileMetadata (extended attributes
 * or a "._" sidecar). */
@interface FSNAlias (FSNAliasFile)

/* (T-041) Telling an alias file from another file, and Show Original, are
 * GWAlias's in GWCore; these read the record in a file known to be one. */

/* The alias record of an alias file, or nil if the file is not marked as an
 * alias or holds no record that parses.  The record is searched in the 'alis'
 * resource of the resource fork (classic and 10.6 Finder aliases, the 10.6
 * bookmark form included) and then in the data fork (bookmark files written
 * by NSURL). */
+ (FSNAlias *)aliasWithContentsOfFile:(NSString *)path;

/* The same for a caller that has read the file's resource fork already:
 * the record in fork, else in the data fork of the file at path. */
+ (FSNAlias *)aliasWithResourceFork:(NSData *)fork dataForkAtPath:(NSString *)path;

@end

#endif
