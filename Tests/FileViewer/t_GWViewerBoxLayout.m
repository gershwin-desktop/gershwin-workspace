/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

/* Layout of the browsing window's content box: the content (with its
 * horizontal scroller at its bottom edge) sits directly above the path
 * bar, the inspector beside the content, the path bar under both. */

#import <Foundation/Foundation.h>
#import "Testing.h"

#include "../../Workspace/FileViewer/GWViewerGeometry.m"

int
main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSSize size = NSMakeSize(500, 300);
  GWViewerBoxLayout l;

  l = GWViewerBoxLayoutForSize(size, NO, 20, YES, 30, NO, 288);
  PASS(NSEqualRects(l.pathBar, NSMakeRect(0, 0, 500, 30)),
       "path bar is the bottom strip over the full width");
  PASS(NSEqualRects(l.content, NSMakeRect(0, 30, 500, 270)),
       "content starts right on top of the path bar, nothing between");
  PASS(NSMinY(l.content) == NSMaxY(l.pathBar),
       "the content's bottom edge (its horizontal scroller) touches the path bar's top");
  PASS(NSIsEmptyRect(l.inspector), "no inspector without the toggle");

  l = GWViewerBoxLayoutForSize(size, NO, 20, NO, 30, NO, 288);
  PASS(NSEqualRects(l.content, NSMakeRect(0, 0, 500, 300)),
       "hidden path bar gives its height back to the content");
  PASS(NSIsEmptyRect(l.pathBar), "hidden path bar has no frame");

  l = GWViewerBoxLayoutForSize(size, NO, 20, YES, 30, YES, 288);
  PASS(NSEqualRects(l.content, NSMakeRect(0, 30, 212, 270)),
       "content gives the inspector's width away on the right");
  PASS(NSEqualRects(l.inspector, NSMakeRect(212, 30, 288, 270)),
       "inspector sits beside the content, above the path bar");
  PASS(NSEqualRects(l.pathBar, NSMakeRect(0, 0, 500, 30)),
       "path bar spans under the inspector too");

  l = GWViewerBoxLayoutForSize(size, NO, 20, NO, 30, YES, 288);
  PASS(NSEqualRects(l.inspector, NSMakeRect(212, 0, 288, 300)),
       "inspector fills the full height without a path bar");

  l = GWViewerBoxLayoutForSize(NSMakeSize(200, 20), NO, 20, YES, 30, YES, 288);
  PASS(NSWidth(l.content) == 0 && NSHeight(l.content) == 0
       && NSWidth(l.inspector) == 200,
       "a box smaller than path bar and inspector gives empty, never negative, sizes");

  l = GWViewerBoxLayoutForSize(size, YES, 20, YES, 30, YES, 288);
  PASS(NSEqualRects(l.statusBar, NSMakeRect(0, 0, 500, 20)),
       "the status bar is the lowest strip, over the full width");
  PASS(NSEqualRects(l.pathBar, NSMakeRect(0, 20, 500, 30)),
       "the path bar sits right on top of it");
  PASS(NSEqualRects(l.content, NSMakeRect(0, 50, 212, 250))
           && NSEqualRects(l.inspector, NSMakeRect(212, 50, 288, 250)),
       "content and inspector start above both bars");

  l = GWViewerBoxLayoutForSize(size, YES, 20, NO, 30, NO, 288);
  PASS(NSEqualRects(l.content, NSMakeRect(0, 20, 500, 280)),
       "without the path bar the content starts right on the status bar");
  l = GWViewerBoxLayoutForSize(size, NO, 20, YES, 30, NO, 288);
  PASS(NSIsEmptyRect(l.statusBar), "a hidden status bar has no frame");

  {
    NSRect carousel;
    NSRect list;

    GWViewerItemFlowLayout(NSMakeRect(0, 30, 500, 400), &carousel, &list);
    PASS(NSEqualRects(carousel, NSMakeRect(0, 210, 500, 220)),
         "the Item Flow carousel takes the upper part of the content");
    PASS(NSEqualRects(list, NSMakeRect(0, 30, 500, 180)),
         "the list takes the rest, right under the carousel");

    GWViewerItemFlowLayout(NSMakeRect(0, 0, 500, 150), &carousel, &list);
    PASS(NSHeight(list) == 100 && NSHeight(carousel) == 50,
         "a low window keeps a few rows of the list");

    GWViewerItemFlowLayout(NSMakeRect(0, 0, 500, 60), &carousel, &list);
    PASS(NSHeight(carousel) == 0 && NSHeight(list) == 60,
         "a window too low for both shows only the list");
  }

  {
    NSRect bar;
    NSRect list;

    GWViewerSearchBarLayout(NSMakeRect(0, 30, 500, 400), 60, &bar, &list);
    PASS(NSEqualRects(bar, NSMakeRect(0, 370, 500, 60)),
         "the search bar sits on top of the content");
    PASS(NSEqualRects(list, NSMakeRect(0, 30, 500, 340)),
         "the results take the rest, right under the search bar");

    GWViewerSearchBarLayout(NSMakeRect(0, 0, 500, 40), 60, &bar, &list);
    PASS(NSHeight(bar) == 40 && NSHeight(list) == 0 && NSMinY(bar) == 0,
         "a window lower than the search bar gives the results no room, never less");
  }

  RELEASE(arp);
  return 0;
}
