/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* UI metrics shared by the small panels (Rewind, Run, Go to Folder, the
 * operation questions). A panel keeps its own constant only where its value
 * differs on purpose, such as the button width. */

#import <Foundation/Foundation.h>

static const CGFloat GWPanelMargin = 20;
static const CGFloat GWPanelGap = 12;
static const CGFloat GWPanelFieldHeight = 22;
static const CGFloat GWPanelButtonHeight = 24;
static const CGFloat GWPanelMinimumButtonWidth = 72;
