/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import <GWCore/GWItem.h>
#import <AppKit/AppKit.h>

/* The colour of a label (S-VIEW-011), the one table every presentation shares. */
NSColor *GWLabelColor(GWLabel label);

/* image with the label's dot composited into its bottom-right corner, 10 points wide and 2 in
 * on a 64-point picture (never under 10 points on a smaller one), so the badge is part of the
 * picture and costs no second drawing pass (S-VIEW-011, S-CORE-029).  Without a label it is
 * image itself. */
NSImage *GWImageWithLabel(NSImage *image, GWLabel label);
