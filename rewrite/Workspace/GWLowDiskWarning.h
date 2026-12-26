/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The warning about a nearly full startup disk (S-DESK-049).  The disk is
 * watched for the whole session, not only at launch: one that fills up
 * while the user works warns too. */

#import <Foundation/Foundation.h>

/* The warning's text for a disk of size bytes with free bytes left, or nil
 * when at least 3 percent is free. */
NSString *GWLowDiskText(unsigned long long size, unsigned long long free);

/* Whether free space on a startup disk of this type is worth a warning: not
 * on read-only media, nor on an overlay, whose lower layers are read-only
 * (live and install media, Q-B-0121). */
BOOL GWStartupDiskIsWatched(NSString *type, BOOL readOnly);

/* The text for the startup disk as it is now; nil also when it is not
 * watched. */
NSString *GWStartupDiskLowText(void);

/* When the warning shows: once each time the disk falls below the line,
 * not again while it stays below, so a user who has read it is not
 * interrupted every few minutes. */
@interface GWLowDiskWatch : NSObject
/* What to show for the disk as just read (GWStartupDiskLowText), or nil. */
- (NSString *)noticeForText:(NSString *)text;
/* Reads the disk; GWStartupDiskLowText unless replaced. */
@property (nonatomic, copy) NSString * (^reader)(void);
/* Reads the disk now and then every interval seconds, each time on a
 * thread of its own so a slow disk never stalls the main thread; show is
 * called on the main thread with each notice. */
- (void)startEvery:(NSTimeInterval)interval showing:(void (^)(NSString *text))show;
- (void)stop;
@end
