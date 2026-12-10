/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#include "../../Inspector/InfoIconWell.m"
#import "GSIconFamily.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

/* Stands for the Info window: records the icon it is given. */
@interface StubOwner : NSObject <InfoIconWellOwner> {
@public
  BOOL canChange;
  BOOL called;
  NSData *icns;
}
@end
@implementation StubOwner
- (BOOL)iconWellCanChangeIcon:(InfoIconWell *)well
{
  return canChange;
}
- (void)iconWell:(InfoIconWell *)well changeIconTo:(NSData *)data
{
  called = YES;
  ASSIGN(icns, data);
}
@end

static NSBitmapImageRep *redSquare(NSInteger side)
{
  NSBitmapImageRep *rep =
      [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                               pixelsWide:side
                                               pixelsHigh:side
                                            bitsPerSample:8
                                          samplesPerPixel:4
                                                 hasAlpha:YES
                                                 isPlanar:NO
                                           colorSpaceName:NSCalibratedRGBColorSpace
                                              bytesPerRow:side * 4
                                             bitsPerPixel:32] autorelease];
  uint8_t *p = [rep bitmapData];
  NSInteger i;

  for (i = 0; i < side * side; i++) {
    p[i * 4] = 255;
    p[i * 4 + 1] = 0;
    p[i * 4 + 2] = 0;
    p[i * 4 + 3] = 255;
  }
  return rep;
}

/* Red at the middle of the 128 px image of the family. */
static BOOL isRedFamily(NSData *icns)
{
  NSEnumerator *e = [[[GSIconFamily imageWithICNSData:icns] representations] objectEnumerator];
  NSBitmapImageRep *rep;

  while ((rep = [e nextObject]) != nil) {
    if ([rep pixelsWide] == 128) {
      const uint8_t *p = [rep bitmapData] + 64 * [rep bytesPerRow] + 64 * 4;

      return p[0] == 255 && p[1] == 0 && p[3] == 255;
    }
  }
  return NO;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSString *dir =
      [NSString stringWithFormat:@"%@/t-iconwell-%d", NSTemporaryDirectory(), (int)getpid()];
  NSString *picture = [dir stringByAppendingPathComponent:@"red.png"];
  NSString *icnsFile = [dir stringByAppendingPathComponent:@"red.icns"];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSPasteboard *pb;
  NSData *family;

  [NSApplication sharedApplication];
  [fm removeFileAtPath:dir handler:nil];
  [fm createDirectoryAtPath:dir attributes:nil];
  [[redSquare(128) representationUsingType:NSPNGFileType
                                properties:[NSDictionary dictionary]] writeToFile:picture
                                                                       atomically:NO];
  family = [GSIconFamily
      icnsDataWithImage:[[[NSImage alloc] initWithContentsOfFile:picture] autorelease]];
  [family writeToFile:icnsFile atomically:NO];
  PASS(isRedFamily(family), "a picture file makes a red family");

  pb = [NSPasteboard pasteboardWithUniqueName];
  [pb declareTypes:[NSArray arrayWithObject:NSFilenamesPboardType] owner:nil];
  [pb setPropertyList:[NSArray arrayWithObject:picture] forType:NSFilenamesPboardType];
  PASS(isRedFamily([InfoIconWell iconFamilyFromPasteboard:pb]),
       "a copied picture file gives its picture");

  [pb declareTypes:[NSArray arrayWithObject:NSFilenamesPboardType] owner:nil];
  [pb setPropertyList:[NSArray arrayWithObject:icnsFile] forType:NSFilenamesPboardType];
  PASS([[InfoIconWell iconFamilyFromPasteboard:pb] isEqual:family],
       "a copied icns file gives its family as it is");

  [pb declareTypes:[NSArray arrayWithObject:NSFilenamesPboardType] owner:nil];
  [pb setPropertyList:[NSArray arrayWithObjects:picture, icnsFile, nil]
              forType:NSFilenamesPboardType];
  PASS([InfoIconWell iconFamilyFromPasteboard:pb] == nil, "several files have no one icon");

  [pb declareTypes:[NSArray arrayWithObject:InfoIconFamilyPboardType] owner:nil];
  [pb setData:family forType:InfoIconFamilyPboardType];
  PASS([[InfoIconWell iconFamilyFromPasteboard:pb] isEqual:family],
       "a copied family pastes without loss");

  [pb declareTypes:[NSArray arrayWithObject:NSTIFFPboardType] owner:nil];
  [pb setData:[redSquare(64) TIFFRepresentation] forType:NSTIFFPboardType];
  PASS(isRedFamily([InfoIconWell iconFamilyFromPasteboard:pb]), "a copied picture pastes");

  [pb declareTypes:[NSArray arrayWithObject:NSStringPboardType] owner:nil];
  [pb setString:@"text" forType:NSStringPboardType];
  PASS([InfoIconWell iconFamilyFromPasteboard:pb] == nil, "text is no icon");

  /* Commands go to the owner, and only when it allows a change. */
  {
    InfoIconWell *well =
        [[[InfoIconWell alloc] initWithFrame:NSMakeRect(0, 0, 38, 38)] autorelease];
    StubOwner *owner = [[StubOwner new] autorelease];
    /* Not the general pasteboard: running the test leaves the user's
     * clipboard alone. */
    NSPasteboard *clipboard = [NSPasteboard pasteboardWithUniqueName];

    [well setOwner:owner];
    [well setPath:picture];
    [clipboard declareTypes:[NSArray arrayWithObject:InfoIconFamilyPboardType] owner:nil];
    [clipboard setData:family forType:InfoIconFamilyPboardType];
    [well pasteFromPasteboard:clipboard];
    PASS(owner->called == NO, "no paste where the icon may not change");
    owner->canChange = YES;
    [well pasteFromPasteboard:clipboard];
    PASS(owner->called && [owner->icns isEqual:family], "paste hands over the family");
    owner->called = NO;
    [well delete:nil];
    PASS(owner->called == NO, "delete does nothing to an item without its own icon");
    [well copyToPasteboard:clipboard];
    PASS(isRedFamily([clipboard dataForType:InfoIconFamilyPboardType]),
         "copy takes the picture the item shows");
  }

  [fm removeFileAtPath:dir handler:nil];
  [arp release];
  return 0;
}
