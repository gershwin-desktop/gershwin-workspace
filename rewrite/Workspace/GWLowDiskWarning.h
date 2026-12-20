/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The warning about a nearly full startup disk (S-DESK-049). */

#import <Foundation/Foundation.h>

/* The warning's text for a disk of size bytes with free bytes left, or nil
 * when at least 3 percent is free. */
NSString *GWLowDiskText(unsigned long long size, unsigned long long free);

@interface GWLowDiskWarning : NSObject

+ (instancetype)sharedWarning;

/* The text to show now, or nil: a warning comes once each time the free
 * space falls below the mark. */
- (NSString *)textForSize:(unsigned long long)size free:(unsigned long long)free;

/* The same for the startup disk as it is now. */
- (NSString *)textForStartupDisk;

@end
