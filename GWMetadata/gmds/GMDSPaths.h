/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef GMDS_PATHS_H
#define GMDS_PATHS_H

#import <Foundation/Foundation.h>

/* Where gmds keeps its databases (one directory per schema version) and
 * mdextractor its status, lock and log: ~/Library/gmds/.db. */
static inline NSString *GMDSDatabaseDirectory(void)
{
  NSString *library = [NSSearchPathForDirectoriesInDomains(NSLibraryDirectory,
                                                           NSUserDomainMask, YES) lastObject];

  return [[library stringByAppendingPathComponent: @"gmds"]
           stringByAppendingPathComponent: @".db"];
}

#endif
