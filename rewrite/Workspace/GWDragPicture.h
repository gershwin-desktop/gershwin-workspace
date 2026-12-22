/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The picture a drag of items shows (S-CORE-085): the dragged icons where
 * they sit in the view, with their names where the view draws them for it,
 * inside a clear margin. */

#import "GWLayoutHost.h"

/* The picture of items as layout shows them; origin receives where it is
 * dragged from, in the layout's document view as -dragImage:at:... wants
 * it.  nil when no item is shown. */
NSImage *GWDragPictureOfItems(NSArray *items, id<GWLayoutView> layout, NSPoint *origin);
