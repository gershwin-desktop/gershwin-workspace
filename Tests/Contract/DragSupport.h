/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* DragSupport.h - a real pointer drag for contract tests.  The protocol's
 * -dragItems: and -dropPayload: skip the press, the toolkit's drag session,
 * its modifier masks and the window under the pointer; these send the X
 * events a user's hand would, with xdotool, between points taken from the
 * protocol (screen coordinates, origin bottom left). */

#import "WTPClient.h"
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <unistd.h>

static inline NSString *DGDisplay(void)
{
  NSDictionary *e = [[NSProcessInfo processInfo] environment];
  NSString *d = [e objectForKey:@"WTP_DISPLAY"];

  return d != nil ? d : [e objectForKey:@"DISPLAY"];
}

static inline NSString *DGShell(NSString *command)
{
  FILE *f = popen(
      [[NSString stringWithFormat:@"export DISPLAY=%@; %@", DGDisplay(), command] UTF8String], "r");
  NSMutableData *data = [NSMutableData data];
  char buffer[512];
  size_t n;

  if (f == NULL) {
    return @"";
  }
  while ((n = fread(buffer, 1, sizeof(buffer), f)) > 0) {
    [data appendBytes:buffer length:n];
  }
  pclose(f);
  return [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease];
}

static inline void DGXdo(NSString *arguments)
{
  DGShell([@"xdotool " stringByAppendingString:arguments]);
}

static inline CGFloat DGScreenHeight(void)
{
  static CGFloat height;

  if (height == 0) {
    NSArray *size = [DGShell(@"xdotool getdisplaygeometry") componentsSeparatedByString:@" "];
    height = [size count] == 2 ? [[size objectAtIndex:1] intValue] : 600;
  }
  return height;
}

/* X root coordinates of a screen point. */
static inline NSPoint DGRootPoint(NSPoint p)
{
  return NSMakePoint(p.x, DGScreenHeight() - p.y);
}

static inline NSRect DGItemRect(WTPClient *c, NSNumber *w, NSString *name, NSString *key)
{
  NSDictionary *item = [c itemNamed:name inWindow:w];
  NSString *frame = [item objectForKey:key];

  return NSRectFromString(frame != nil ? frame : [item objectForKey:WTPItemFrame]);
}

/* The middle of an item's icon, where a drag is grabbed. */
static inline NSPoint DGItemPoint(WTPClient *c, NSNumber *w, NSString *name)
{
  NSRect r = DGItemRect(c, w, name, WTPItemIconFrame);

  return NSMakePoint(NSMidX(r), NSMidY(r));
}

static inline void DGMoveTo(NSPoint from, NSPoint to)
{
  NSMutableString *steps = [NSMutableString string];
  int i;

  from = DGRootPoint(from);
  to = DGRootPoint(to);
  for (i = 1; i <= 12; i++) {
    [steps appendFormat:@"mousemove %d %d sleep 0.04 ", (int)(from.x + (to.x - from.x) * i / 12),
                        (int)(from.y + (to.y - from.y) * i / 12)];
  }
  DGXdo(steps);
}

/* Presses at from and starts the drag towards to; the button stays down. */
static inline void DGPressAndMove(NSPoint from, NSPoint to)
{
  NSPoint p = DGRootPoint(from);

  DGXdo([NSString
      stringWithFormat:@"mousemove %d %d sleep 0.3 mousedown 1 sleep 0.2", (int)p.x, (int)p.y]);
  DGMoveTo(from, to);
}

static inline void DGRelease(void)
{
  DGXdo(@"mouseup 1");
  usleep(1500000);
}

/* Modifier keys pressed while a drag is under way (keysyms or keycodes
 * separated by spaces; the pointer is nudged so the drag notices), released with
 * DGKeys(..., NO). */
static inline void DGKeys(NSString *keys, BOOL down, NSPoint at)
{
  NSEnumerator *e = [[keys componentsSeparatedByString:@" "] objectEnumerator];
  NSString *key;
  NSPoint p = DGRootPoint(at);

  while ((key = [e nextObject]) != nil) {
    if ([key length] > 0) {
      DGXdo([NSString stringWithFormat:@"%@ %@", down ? @"keydown" : @"keyup", key]);
    }
  }
  if (down) {
    DGXdo([NSString stringWithFormat:@"sleep 0.1 mousemove %d %d sleep 0.1 mousemove %d %d",
                                     (int)p.x + 2, (int)p.y, (int)p.x, (int)p.y]);
  }
}

/* A whole drag: press, move, hold the keys, release. */
static inline void DGDrag(NSPoint from, NSPoint to, NSString *keys)
{
  DGPressAndMove(from, to);
  DGKeys(keys, YES, to);
  usleep(600000);
  DGRelease();
  DGKeys(keys, NO, to);
}

/* The screen as a PNG file. */
static inline void DGScreenshot(NSString *path)
{
  DGShell([NSString stringWithFormat:@"import -window root '%@'", path]);
}

/* The bounding box (root coordinates, as ImageMagick writes it: WxH+X+Y) of
 * what differs between two screenshots inside crop, NSZeroRect when nothing
 * does. */
static inline NSRect DGChangedBox(NSString *before, NSString *after, NSRect crop)
{
  NSString *geometry =
      [NSString stringWithFormat:@"%dx%d+%d+%d", (int)NSWidth(crop), (int)NSHeight(crop),
                                 (int)NSMinX(crop), (int)NSMinY(crop)];
  NSString *out = DGShell([NSString
      stringWithFormat:@"convert \\( '%@' -crop %@ +repage \\) \\( '%@' -crop %@ +repage \\) "
                       @"-compose difference -composite -colorspace Gray -threshold 2%% "
                       @"-format '%%@' info: 2>/dev/null",
                       before, geometry, after, geometry]);
  int w = 0, h = 0, x = 0, y = 0;

  if (sscanf([out UTF8String], "%dx%d+%d+%d", &w, &h, &x, &y) != 4 || w <= 0 || h <= 0 || x < 0 ||
      y < 0) {
    return NSZeroRect;
  }
  return NSMakeRect(NSMinX(crop) + x, NSMinY(crop) + y, w, h);
}
