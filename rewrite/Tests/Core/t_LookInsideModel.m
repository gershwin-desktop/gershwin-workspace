/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The pure rules of Look Inside (Search.md 2.1, 2.2, 2.6). */

#import "CoreTestSupport.h"
#import "GWLookInsideModel.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

int main(void)
{
  @autoreleasepool {
    START_SET("toggle")
    PASS(GWLookInsideToggleFor(YES, 0) == GWLookInsideToggleClose &&
             GWLookInsideToggleFor(YES, 3) == GWLookInsideToggleClose,
         "S-LOOK-001 closing always wins")
    PASS(GWLookInsideToggleFor(NO, 1) == GWLookInsideToggleOpen, "a selection opens the panel")
    PASS(GWLookInsideToggleFor(NO, 0) == GWLookInsideToggleNothing,
         "an empty selection with nothing open does nothing")
    PASS(GWLookInsideMenuToggleFor(NO) == GWLookInsideToggleOpen &&
             GWLookInsideMenuToggleFor(YES) == GWLookInsideToggleClose,
         "S-LOOK-011 the menu command opens with nothing selected and closes an open panel")
    END_SET("toggle")

    START_SET("stepping and overview")
    PASS(GWLookInsideStep(2, 1, 3) == 0 && GWLookInsideStep(0, -1, 3) == 2,
         "S-LOOK-007 stepping wraps at both ends")
    NSArray *cells = GWLookInsideOverviewCells(4, NSMakeSize(1000, 600));
    NSRect first = [[cells firstObject] rectValue];
    PASS([cells count] == 4 && NSWidth(first) == NSHeight(first) && NSWidth(first) <= 256,
         "S-LOOK-007 square cells no larger than 256")
    PASS(NSMinX([[cells objectAtIndex:1] rectValue]) > NSMinX(first),
         "cells run in reading order")
    END_SET("stepping and overview")

    START_SET("frame")
    NSRect usable = NSMakeRect(0, 0, 1000, 800);
    NSRect f = GWLookInsidePanelFrame(usable, NSZeroSize, 1.0);
    PASS(NSWidth(f) == 800 && NSHeight(f) == 640 && NSMidX(f) == 500 && NSMidY(f) == 400,
         "S-LOOK-009 80 percent of the area, centered")
    f = GWLookInsidePanelFrame(NSMakeRect(0, 64, 800, 514), NSZeroSize, 1.0);
    PASS(NSEqualRects(f, NSMakeRect(80, 115, 640, 411)),
         "the old application's window on 800 by 600 above a Dock of 64 and below a menu bar of "
         "22: 640 by 411 at 80, 115 (%s)",
         [NSStringFromRect(f) UTF8String])
    f = GWLookInsidePanelFrame(usable, NSMakeSize(100, 100), 1.0);
    PASS(NSWidth(f) == 420 && NSHeight(f) == 300, "never below 420 by 300")
    f = GWLookInsidePanelFrame(usable, NSMakeSize(4000, 4000), 1.0);
    PASS(NSWidth(f) == 1000 && NSHeight(f) == 800, "cut to the usable area")
    f = GWLookInsidePanelFrame(usable, NSMakeSize(500, 400), 1.0);
    PASS(NSWidth(f) == 500 && NSHeight(f) == 400 && NSMidX(f) == 500 && NSMidY(f) == 400,
         "a size the user left it at comes back, centered")
    END_SET("frame")

    START_SET("frame at a scale factor")
    /* The usable area and the answer are device pixels, the stored size is
     * points, as the toolkit reports a content size. */
    NSRect f = GWLookInsidePanelFrame(NSMakeRect(0, 33, 800, 567), NSZeroSize, 1.5);
    PASS(NSWidth(f) == 640 && NSHeight(f) == 453,
         "S-LOOK-009 80 percent of the area in device pixels, as the old application's 640 by "
         "453 at 1.5 (%s)",
         [NSStringFromRect(f) UTF8String])
    NSRect usable = NSMakeRect(0, 0, 1200, 900);
    f = GWLookInsidePanelFrame(usable, NSMakeSize(640, 480), 1.5);
    PASS(NSWidth(f) == 960 && NSHeight(f) == 720,
         "the size stored at the last close comes back as large, not shrunk by the factor "
         "(%s)",
         [NSStringFromRect(f) UTF8String])
    f = GWLookInsidePanelFrame(usable, NSMakeSize(100, 100), 1.5);
    PASS(NSWidth(f) == 630 && NSHeight(f) == 450, "never below 420 by 300 points (%s)",
         [NSStringFromRect(f) UTF8String])
    f = GWLookInsidePanelFrame(NSMakeRect(0, 0, 1920, 1080), NSZeroSize, 2.0);
    PASS(NSWidth(f) == 1536 && NSHeight(f) == 864 && NSMidX(f) == 960,
         "at 2.0 on a large screen it covers 80 percent as well")
    END_SET("frame")

    START_SET("kind of preview")
    NSString *root = MakeTempFolder();
    NSSet *images = [NSSet setWithObjects:@"png", nil];
    WriteFile(root, @"pic.png", 10);
    [@"plain text" writeToFile:[root stringByAppendingPathComponent:@"notes"]
                    atomically:NO
                      encoding:NSUTF8StringEncoding
                         error:NULL];
    WriteFile(root, @"blob.bin", 10);
    WriteFile(root, @"song.mp3", 10);
    PASS(GWPreviewKindOfPath([root stringByAppendingPathComponent:@"none"], images) ==
             GWPreviewKindNone,
         "nothing at the path has no preview")
    PASS(GWPreviewKindOfPath(root, images) == GWPreviewKindFolder, "a folder")
    PASS(GWPreviewKindOfPath([root stringByAppendingPathComponent:@"pic.png"], images) ==
             GWPreviewKindImage,
         "an image by an extension the system decodes")
    PASS(GWPreviewKindOfPath([root stringByAppendingPathComponent:@"song.mp3"], images) ==
             GWPreviewKindAudio,
         "audio by extension")
    PASS(GWPreviewKindOfPath([root stringByAppendingPathComponent:@"notes"], images) ==
             GWPreviewKindText,
         "text by its first bytes")
    PASS(GWPreviewKindOfPath([root stringByAppendingPathComponent:@"blob.bin"], images) ==
             GWPreviewKindGeneric,
         "zero bytes are no text")
    const unsigned char cut[] = { 'a', 0xC3 };
    PASS(GWSampleIsText([NSData dataWithBytes:cut length:2]),
         "a character cut off at the end still reads as text")
    const unsigned char latin[] = { 'a', 0xC3, 'b' };
    PASS(GWSampleIsText([NSData dataWithBytes:latin length:3]),
         "S-LOOK-101 bytes that are no UTF-8 are text (shown as Latin-1)")
    const unsigned char control[] = { 'a', 0x02, 'b' };
    PASS(!GWSampleIsText([NSData dataWithBytes:control length:3]),
         "a control byte that is no whitespace is no text")
    RemoveFolder(root);
    END_SET("kind of preview")

    START_SET("S-LOOK-105 cover art")
    NSData *jpeg = [NSData dataWithBytes:"\xff\xd8\xff\xe0JPEGDATA" length:12];
    /* An ID3v2.3 tag: a text frame, a back cover, then the front cover. */
    NSMutableData *tag = [NSMutableData data];
    [tag appendBytes:"TIT2\0\0\0\x04\0\0\0abc" length:14];
    [tag appendBytes:"APIC\0\0\0\x0f\0\0\0image/png\0\x04\0XY" length:25];
    NSMutableData *front = [NSMutableData data];
    [front appendBytes:"\0image/jpeg\0\x03"
                       "desc\0"
                length:18];
    [front appendData:jpeg];
    unsigned char header[10] = { 'A', 'P', 'I', 'C', 0, 0, 0, (unsigned char)[front length], 0, 0 };
    [tag appendBytes:header length:10];
    [tag appendData:front];
    NSMutableData *file = [NSMutableData dataWithBytes:"ID3\x03\0\0" length:6];
    unsigned char size[4] = { 0, 0, (unsigned char)([tag length] >> 7),
                              (unsigned char)([tag length] & 0x7f) };
    [file appendBytes:size length:4];
    [file appendData:tag];
    [file appendBytes:"\xff\xfb audio" length:8];
    PASS_EQUAL(GWEmbeddedCoverArt(file), jpeg, "the front cover of an ID3v2.3 tag is found");
    [tag setLength:39];
    file = [NSMutableData dataWithBytes:"ID3\x03\0\0\0\0\0\x27" length:10];
    [file appendData:tag];
    PASS_EQUAL(GWEmbeddedCoverArt(file), [NSData dataWithBytes:"XY" length:2],
               "another picture serves when there is no front cover");

    /* A FLAC stream with a picture block. */
    NSMutableData *flac = [NSMutableData dataWithBytes:"fLaC" length:4];
    [flac appendBytes:"\0\0\0\x22" length:4];
    [flac appendData:[NSMutableData dataWithLength:0x22]];
    NSMutableData *block = [NSMutableData data];
    [block appendBytes:"\0\0\0\x03\0\0\0\x0aimage/jpeg\0\0\0\0" length:22];
    [block appendData:[NSMutableData dataWithLength:16]];
    unsigned char dataLength[4] = { 0, 0, 0, (unsigned char)[jpeg length] };
    [block appendBytes:dataLength length:4];
    [block appendData:jpeg];
    unsigned char blockHeader[4] = { 0x86, 0, 0, (unsigned char)[block length] };
    [flac appendBytes:blockHeader length:4];
    [flac appendData:block];
    PASS_EQUAL(GWEmbeddedCoverArt(flac), jpeg, "the picture of a FLAC stream is found");
    PASS(GWEmbeddedCoverArt([NSData dataWithBytes:"\xff\xfb plain" length:8]) == nil,
         "a file without a tag has no cover art");
    PASS(GWEmbeddedCoverArt([NSData dataWithBytes:"ID3\x03\0\0\0\0\x7f\x7f" length:10]) == nil,
         "a tag cut short is no picture");
    END_SET("S-LOOK-105 cover art")
  }
  return 0;
}
