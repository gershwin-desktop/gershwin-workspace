/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWNetworkPictures.h"
#import "GWImageDrawing.h"
#import "GWVolumePictures.h"

/* The file server, drawn: a grey tower with four drive bays and their
 * lights, in a 128 point square. */
static const CGFloat TowerLeft = 30;
static const CGFloat TowerWidth = 68;
static const CGFloat TowerBottom = 6;
static const CGFloat TowerHeight = 116;
static const CGFloat TowerRadius = 8;
static const CGFloat BayInset = 8;
static const CGFloat BayHeight = 16;
static const CGFloat BayGap = 6;
static const CGFloat BayTop = 14;
static const NSUInteger BayCount = 4;
static const CGFloat LightRadius = 2.5;
/* The share point's globe sits on the front of the folder. */
static const CGFloat BadgeScale = 0.42;
static const CGFloat BadgeLift = 0.18;

static void FillGradient(NSBezierPath *path, CGFloat top, CGFloat bottom)
{
  NSGradient *gradient =
      [[NSGradient alloc] initWithStartingColor:[NSColor colorWithCalibratedWhite:bottom alpha:1]
                                    endingColor:[NSColor colorWithCalibratedWhite:top alpha:1]];
  [gradient drawInBezierPath:path angle:90];
}

static void DrawFileServer(NSRect box)
{
  CGFloat scale = NSWidth(box) / GWNetworkPictureSide;
  NSRect tower = NSMakeRect(NSMinX(box) + TowerLeft * scale, NSMinY(box) + TowerBottom * scale,
                            TowerWidth * scale, TowerHeight * scale);
  NSBezierPath *body = [NSBezierPath bezierPathWithRoundedRect:tower
                                                       xRadius:TowerRadius * scale
                                                       yRadius:TowerRadius * scale];
  NSUInteger i;

  FillGradient(body, 0.9, 0.62);
  [[NSColor colorWithCalibratedWhite:0.35 alpha:1] set];
  [body setLineWidth:1.5 * scale];
  [body stroke];
  for (i = 0; i < BayCount; i++) {
    CGFloat top = NSMaxY(tower) - (BayTop + i * (BayHeight + BayGap)) * scale;
    NSRect bay = NSMakeRect(NSMinX(tower) + BayInset * scale, top - BayHeight * scale,
                            NSWidth(tower) - 2 * BayInset * scale, BayHeight * scale);
    NSBezierPath *slot = [NSBezierPath bezierPathWithRoundedRect:bay
                                                         xRadius:2 * scale
                                                         yRadius:2 * scale];
    FillGradient(slot, 0.38, 0.18);
    NSRect light = NSMakeRect(NSMaxX(bay) - (BayInset + LightRadius) * scale,
                              NSMidY(bay) - LightRadius * scale, 2 * LightRadius * scale,
                              2 * LightRadius * scale);
    [[NSColor colorWithCalibratedRed:0.3 green:0.9 blue:0.35 alpha:1] set];
    [[NSBezierPath bezierPathWithOvalInRect:light] fill];
  }
}

static NSImage *ThemeImage(NSString *name)
{
  return [[NSImage imageNamed:name] copy];
}

static void DrawSharePoint(NSRect box)
{
  NSImage *folder = ThemeImage(@"Folder") ?: ThemeImage(@"common_Folder");
  NSImage *globe = GWOwnPicture(GWPictureNetwork);
  CGFloat side = NSWidth(box) * BadgeScale;

  GWDrawImageUpright(folder, box, 1);
  GWDrawImageUpright(
      globe,
      NSMakeRect(NSMidX(box) - side / 2, NSMinY(box) + NSHeight(box) * BadgeLift, side, side), 1);
}

NSImage *GWNetworkPicture(GWNetworkEntryKind kind, GWNetworkDeviceKind device)
{
  NSRect box = NSMakeRect(0, 0, GWNetworkPictureSide, GWNetworkPictureSide);
  NSImage *picture = [[NSImage alloc] initWithSize:box.size];
  NSImage *drawn = nil;

  [picture lockFocus];
  [[NSColor clearColor] set];
  NSRectFillUsingOperation(box, NSCompositeCopy);
  if (kind == GWNetworkEntryShare) {
    DrawSharePoint(box);
  }
  else if (kind == GWNetworkEntryWorkgroup) {
    drawn = GWOwnPicture(GWPictureNetwork);
  }
  else if (device == GWNetworkDevicePrinter) {
    drawn = ThemeImage(@"common_Printer");
  }
  else if (device == GWNetworkDeviceFileServer) {
    DrawFileServer(box);
  }
  else {
    drawn = ThemeImage(@"common_Root_PC");
  }
  if (drawn != nil) {
    GWDrawImageUpright(drawn, box, 1);
  }
  else if (kind != GWNetworkEntryShare && device != GWNetworkDeviceFileServer) {
    /* A theme without the picture: the drawn server says "a device" still. */
    DrawFileServer(box);
  }
  [picture unlockFocus];
  return picture;
}

NSData *GWNetworkPictureData(GWNetworkEntryKind kind, GWNetworkDeviceKind device)
{
  return [GWNetworkPicture(kind, device) TIFFRepresentation];
}

NSString *GWNetworkPictureKind(GWNetworkEntryKind kind, GWNetworkDeviceKind device)
{
  switch (kind) {
    case GWNetworkEntryShare:
      return @"sharePoint";
    case GWNetworkEntryWorkgroup:
      return @"networkFolder";
    case GWNetworkEntryHost:
      return device == GWNetworkDevicePrinter      ? @"printer"
             : device == GWNetworkDeviceFileServer ? @"fileServer"
                                                   : @"computer";
    case GWNetworkEntryNone:
      break;
  }
  return nil;
}
