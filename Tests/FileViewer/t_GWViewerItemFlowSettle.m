/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* Item Flow mirrors each picture at its bottom edge: a picture with
 * transparent rows under it is moved down onto that edge. */

#import "Testing.h"
#import <Foundation/Foundation.h>

#include "../../Workspace/FileViewer/GWViewerGeometry.m"

/* A 2x4 RGBA bitmap, rows top-down; row r is visible when its alpha is set. */
static void fill(unsigned char *p, const BOOL *visibleRows)
{
  for (int r = 0; r < 4; r++) {
    for (int x = 0; x < 2; x++) {
      unsigned char *px = p + r * 8 + x * 4;
      px[0] = (unsigned char)(10 * r + 1);
      px[1] = px[2] = 0;
      px[3] = visibleRows[r] ? 255 : 0;
    }
  }
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  unsigned char p[32];

  {
    BOOL rows[4] = { YES, YES, NO, NO };

    fill(p, rows);
    PASS(GWViewerItemFlowSettlePicture(p, 4, 8, 4) == 2, "two empty rows under the icon");
    PASS(p[3] == 0 && p[11] == 0 && p[19] == 255 && p[27] == 255,
         "the icon now ends on the bottom row");
    PASS(p[16] == 1 && p[24] == 11, "its rows keep their order and pixels");
    PASS(p[0] == 0 && p[8] == 0, "the rows freed at the top are cleared");
  }

  {
    BOOL rows[4] = { NO, YES, NO, YES };

    fill(p, rows);
    PASS(GWViewerItemFlowSettlePicture(p, 4, 8, 4) == 0 && p[27] == 255,
         "a picture that reaches the bottom row stays");
  }

  {
    BOOL rows[4] = { NO, NO, NO, NO };

    fill(p, rows);
    PASS(GWViewerItemFlowSettlePicture(p, 4, 8, 4) == 0 && p[0] == 1,
         "a picture with nothing visible is not moved");
  }

  {
    BOOL rows[4] = { YES, NO, NO, NO };

    fill(p, rows);
    p[1 * 8 + 7] = 64;
    p[2 * 8 + 3] = 63;
    PASS(GWViewerItemFlowSettlePicture(p, 4, 8, 4) == 2,
         "a row with one pixel a quarter opaque is visible, a fainter shadow is not");
    PASS(p[3 * 8 + 7] == 64, "the visible row is now the bottom one");
  }

  RELEASE(arp);
  return 0;
}
