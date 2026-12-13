/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

#import "FSNAliasIcon.h"
#import <AppKit/AppKit.h>
#include <math.h>

/* One filled polygon of the artwork, in a unit square with y pointing down. */
typedef struct {
  const float *pts;	/* x, y pairs */
  int count;		/* points */
  uint8_t rgb[3];
} Shape;

#define MAX_SHAPES 12
#define SAMPLES 3

static BOOL
shapeCovers(const Shape *s, float x, float y)
{
  int i;
  int j;
  BOOL in = NO;

  for (i = 0, j = s->count - 1; i < s->count; j = i++)
    {
      float xi = s->pts[2 * i], yi = s->pts[2 * i + 1];
      float xj = s->pts[2 * j], yj = s->pts[2 * j + 1];

      if (((yi > y) != (yj > y))
	  && x < (xj - xi) * (y - yi) / (yj - yi) + xi)
	{
	  in = !in;
	}
    }
  return in;
}

static void
setPoly(Shape *s, const float *pts, int count, uint8_t r, uint8_t g, uint8_t b)
{
  s->pts = pts;
  s->count = count;
  s->rgb[0] = r; s->rgb[1] = g; s->rgb[2] = b;
}

static const float pageOuter[] = { .20,.06, .62,.06, .82,.26, .82,.94, .20,.94 };
static const float pageInner[] = { .225,.085, .605,.085, .795,.275, .795,.915,
				   .225,.915 };
static const float pageFold[] = { .605,.085, .605,.275, .795,.275 };
static const float folderOuter[] = { .06,.22, .38,.22, .46,.30, .94,.30,
				     .94,.86, .06,.86 };
static const float folderInner[] = { .085,.245, .37,.245, .45,.325, .915,.325,
				     .915,.835, .085,.835 };

/* Where the badge sits on an icon, in the unit square with y pointing
 * down: a small square on the lower left, as link and shortcut badges are
 * drawn elsewhere. */
#define BADGE_LEFT 0.04f
#define BADGE_TOP 0.62f
#define BADGE_SIDE 0.30f

/* The arrow leaves the lower left of the badge to the right and bows up
 * to point at its upper right: a shaft along a curve and a head on its
 * end, in the unit badge with y pointing down. */
#define SHAFT_STEPS 9

/* The point of the shaft's curve at t from 0 to 1, and its direction
 * there as a unit vector: a quadratic curve from the tail through a
 * control point below the head, so it first runs right, then turns up. */
static void
curvePoint(float t, float *x, float *y, float *dx, float *dy)
{
  static const float p0[2] = { .14, .84 }, p1[2] = { .44, .84 }, p2[2] = { .60, .50 };
  float u = 1 - t;
  float len;

  *x = u * u * p0[0] + 2 * u * t * p1[0] + t * t * p2[0];
  *y = u * u * p0[1] + 2 * u * t * p1[1] + t * t * p2[1];
  *dx = u * (p1[0] - p0[0]) + t * (p2[0] - p1[0]);
  *dy = u * (p1[1] - p0[1]) + t * (p2[1] - p1[1]);
  len = sqrtf(*dx * *dx + *dy * *dy);
  *dx /= len;
  *dy /= len;
}

static void
arrowPoints(float *shaft, float *head, float left, float top, float side)
{
  const float half = .07f;
  float x, y, dx, dy;
  int i;

  for (i = 0; i < SHAFT_STEPS; i++)
    {
      int back = 2 * SHAFT_STEPS - 1 - i;

      curvePoint((float)i / (SHAFT_STEPS - 1), &x, &y, &dx, &dy);
      shaft[2 * i] = left + side * (x - dy * half);
      shaft[2 * i + 1] = top + side * (y + dx * half);
      shaft[2 * back] = left + side * (x + dy * half);
      shaft[2 * back + 1] = top + side * (y - dx * half);
    }
  /* The head: a triangle on the end of the shaft, along its direction. */
  head[0] = left + side * (x + dx * .34f);
  head[1] = top + side * (y + dy * .34f);
  head[2] = left + side * (x - dy * .24f);
  head[3] = top + side * (y + dx * .24f);
  head[4] = left + side * (x + dy * .24f);
  head[5] = top + side * (y - dx * .24f);
}

static void
squarePoints(float *out, float left, float top, float side)
{
  out[0] = left; out[1] = top;
  out[2] = left + side; out[3] = top;
  out[4] = left + side; out[5] = top + side;
  out[6] = left; out[7] = top + side;
}

/* Room for the points of the badge's shapes. */
typedef struct {
  float frame[8];
  float paper[8];
  float shaft[4 * SHAFT_STEPS];
  float head[6];
} BadgePoints;

/* The badge - a grey framed white square with a grey arrow - with its
 * top left corner at left, top and the given side, in the unit square;
 * adds its shapes after the n already in shapes and returns the new
 * count. */
static int addBadge(Shape *shapes, int n, BadgePoints *pts, float left, float top, float side)
{
  float inset = side * 0.09f;

  squarePoints(pts->frame, left, top, side);
  squarePoints(pts->paper, left + inset, top + inset, side - 2 * inset);
  arrowPoints(pts->shaft, pts->head, left, top, side);
  setPoly(&shapes[n++], pts->frame, 4, 110, 110, 110);
  setPoly(&shapes[n++], pts->paper, 4, 255, 255, 255);
  setPoly(&shapes[n++], pts->shaft, 2 * SHAFT_STEPS, 90, 90, 90);
  setPoly(&shapes[n++], pts->head, 3, 90, 90, 90);
  return n;
}

/* The shapes drawn into a size by size bitmap, transparent where none
 * covers it. */
static NSBitmapImageRep *render(const Shape *shapes, int n, int size)
{
  NSBitmapImageRep *rep;
  int x;
  int y;

  rep = [[[NSBitmapImageRep alloc]
	   initWithBitmapDataPlanes: NULL
			 pixelsWide: size
			 pixelsHigh: size
		      bitsPerSample: 8
		    samplesPerPixel: 4
			   hasAlpha: YES
			   isPlanar: NO
		     colorSpaceName: NSDeviceRGBColorSpace
		       bitmapFormat: NSAlphaNonpremultipliedBitmapFormat
			bytesPerRow: 0
		       bitsPerPixel: 32] autorelease];
  for (y = 0; y < size; y++)
    {
      uint8_t *row = [rep bitmapData] + y * [rep bytesPerRow];

      for (x = 0; x < size; x++)
	{
	  int covered = 0;
	  int sum[3] = { 0, 0, 0 };
	  int sx;
	  int sy;

	  /* Supersampling keeps the edges smooth without a graphics context. */
	  for (sy = 0; sy < SAMPLES; sy++)
	    {
	      for (sx = 0; sx < SAMPLES; sx++)
		{
		  float fx = (x + (sx + 0.5f) / SAMPLES) / size;
		  float fy = (y + (sy + 0.5f) / SAMPLES) / size;
		  int k;

		  for (k = n - 1; k >= 0; k--)
		    {
		      if (shapeCovers(&shapes[k], fx, fy))
			{
			  covered++;
			  sum[0] += shapes[k].rgb[0];
			  sum[1] += shapes[k].rgb[1];
			  sum[2] += shapes[k].rgb[2];
			  break;
			}
		    }
		}
	    }
	  if (covered > 0)
	    {
	      row[4 * x] = sum[0] / covered;
	      row[4 * x + 1] = sum[1] / covered;
	      row[4 * x + 2] = sum[2] / covered;
	    }
	  else
	    {
	      row[4 * x] = row[4 * x + 1] = row[4 * x + 2] = 0;
	    }
	  row[4 * x + 3] = covered * 255 / (SAMPLES * SAMPLES);
	}
    }
    return rep;
}

static NSData *pngForSize(int size, BOOL isDirectory)
{
  Shape shapes[MAX_SHAPES];
  BadgePoints pts;
  int n = 0;

  if (isDirectory) {
    setPoly(&shapes[n++], folderOuter, 6, 70, 100, 150);
    setPoly(&shapes[n++], folderInner, 6, 120, 170, 225);
  }
  else {
    setPoly(&shapes[n++], pageOuter, 5, 110, 110, 110);
    setPoly(&shapes[n++], pageInner, 5, 245, 245, 245);
    setPoly(&shapes[n++], pageFold, 3, 200, 200, 200);
  }
  n = addBadge(shapes, n, &pts, BADGE_LEFT, BADGE_TOP, BADGE_SIDE);
  return [render(shapes, n, size) representationUsingType:NSPNGFileType properties:nil];
}

static void
appendBE32(NSMutableData *d, uint32_t v)
{
  uint8_t b[4] = { v >> 24, v >> 16, v >> 8, v };

  [d appendBytes: b length: 4];
}

static void
appendChunk(NSMutableData *icns, const char *type, NSData *png)
{
  [icns appendBytes: type length: 4];
  appendBE32(icns, (uint32_t)[png length] + 8);
  [icns appendData: png];
}

@implementation FSNAliasIcon

+ (NSImage *)badgeOfSide:(CGFloat)side
{
  Shape shapes[MAX_SHAPES];
  BadgePoints pts;
  int n = addBadge(shapes, 0, &pts, 0, 0, 1);
  int pixels = (int)ceil(side);
  NSImage *badge = [[[NSImage alloc] initWithSize:NSMakeSize(pixels, pixels)] autorelease];

  [badge addRepresentation:render(shapes, n, pixels)];
  return badge;
}

+ (NSRect)badgeRectInRect:(NSRect)r
{
  /* Not so small at list sizes that the arrow is lost. */
  CGFloat side = MAX(7, round(MIN(NSWidth(r), NSHeight(r)) * BADGE_SIDE));

  return NSMakeRect(NSMinX(r) + round(NSWidth(r) * BADGE_LEFT),
                    NSMinY(r) + round(NSHeight(r) * (1 - BADGE_TOP - BADGE_SIDE)), side, side);
}

+ (NSImage *)badgedImage:(NSImage *)image
{
  NSSize size = [image size];
  NSRect r = NSMakeRect(0, 0, size.width, size.height);
  NSRect badgeRect = [self badgeRectInRect:r];
  NSImage *badged = [[[NSImage alloc] initWithSize:size] autorelease];

  [badged lockFocus];
  [image drawInRect:r fromRect:NSZeroRect operation:NSCompositeSourceOver fraction:1.0];
  [[self badgeOfSide:NSWidth(badgeRect)] drawInRect:badgeRect
                                           fromRect:NSZeroRect
                                          operation:NSCompositeSourceOver
                                           fraction:1.0];
  [badged unlockFocus];
  return badged;
}

+ (NSData *)icnsDataForDirectory:(BOOL)isDirectory
{
  NSData *small = pngForSize(128, isDirectory);
  NSData *large = pngForSize(256, isDirectory);
  NSMutableData *icns = [NSMutableData data];

  if (small == nil || large == nil)
    {
      return nil;
    }
  [icns appendBytes: "icns" length: 4];
  appendBE32(icns, (uint32_t)([small length] + [large length]) + 8 + 16);
  appendChunk(icns, "ic07", small);
  appendChunk(icns, "ic08", large);
  return icns;
}

@end
