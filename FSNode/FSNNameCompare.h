/*
 * FSNNameCompare.h - the order folder windows sort names in.
 *
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef FSN_NAME_COMPARE_H
#define FSN_NAME_COMPARE_H

#import <Foundation/Foundation.h>

/* Case-insensitive, digit runs by value ("file2" before "file10"), files and
 * folders mixed. Kept free of FSNode and AppKit so that sorting a view and
 * walking it with Tab or type-select can share it, and tests can use it
 * headless. */
NSComparisonResult FSNCompareNames(NSString *name1, NSString *name2);

#endif
