/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import <AppKit/AppKit.h>

/* The icns icon family: the format of custom icons (the 'icns' resource -16455
 * of a file, of a folder's "Icon\r" file) and of ".VolumeIcon.icns".
 *
 * A family is "icns", its total length, and elements of a four-character
 * type, a length that includes the 8-byte element header, and the data.
 * Which elements a system reads depends on its age (system versions as the
 * format's documentation numbers them):
 *
 *   is32 s8mk  16 px  RGB, run-length coded per channel, and 8-bit mask
 *   il32 l8mk  32 px  (8.5 and later)
 *   ih32 h8mk  48 px
 *   it32 t8mk 128 px  (10.0 and later; it32 starts with 4 zero bytes)
 *   ic08 ic09 256, 512 px PNG (10.5 and later)
 *   ic07 ic10-ic14, icp4-icp6  PNG (10.7 and later); may also be JPEG 2000
 *   ic04 ic05  16, 32 px "ARGB" and four run-length coded channels (11)
 *
 * GNUstep's own icns reader takes only the run-length coded elements, so an
 * icon a current system wrote, which is often only PNG, would not show. */
@interface GSIconFamily : NSObject

/* An image with one representation per element that could be decoded: the
 * run-length coded ones with their masks, ARGB, and PNG in any element.
 * JPEG 2000, table of contents, nested families and the like are skipped.
 * nil when the data is no icon family or holds nothing usable. */
+ (NSImage *)imageWithICNSData:(NSData *)data;

/* A family every system since 10.0 shows: 16, 32, 48 and 128 px
 * run-length coded with masks, and 256 and 512 px PNG for systems that draw
 * larger icons.  The image is scaled to fit each size, keeping its shape. */
+ (NSData *)icnsDataWithImage:(NSImage *)image;

/* The run-length code of the RGB and ARGB elements: a byte below 0x80 is
 * followed by that many plus one bytes taken as they are; a byte of 0x80 or
 * more by one byte repeated that many minus 125 times. */
+ (NSData *)packedChannel:(const uint8_t *)bytes length:(NSUInteger)length;

/* Unpacks `count` bytes from `bytes` (at most `length` read) into `out`;
 * returns how many input bytes were used, or 0 when the data ran out. */
+ (NSUInteger)unpackChannelInto:(uint8_t *)out
                          count:(NSUInteger)count
                      fromBytes:(const uint8_t *)bytes
                         length:(NSUInteger)length;

@end
