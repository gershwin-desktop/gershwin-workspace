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
    NSRect f = GWLookInsidePanelFrame(usable, NSZeroSize);
    PASS(NSWidth(f) == 800 && NSHeight(f) == 640 && NSMidX(f) == 500,
         "S-LOOK-009 80 percent of the area, centered")
    f = GWLookInsidePanelFrame(usable, NSMakeSize(100, 100));
    PASS(NSWidth(f) == 420 && NSHeight(f) == 300, "never below 420 by 300")
    f = GWLookInsidePanelFrame(usable, NSMakeSize(4000, 4000));
    PASS(NSWidth(f) == 1000 && NSHeight(f) == 800, "cut to the usable area")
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
    const unsigned char bad[] = { 'a', 0xC3, 'b' };
    PASS(!GWSampleIsText([NSData dataWithBytes:bad length:3]), "invalid UTF-8 is no text")
    RemoveFolder(root);
    END_SET("kind of preview")
  }
  return 0;
}
