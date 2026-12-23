/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#ifndef GW_TOOLBAR_PALETTE_H
#define GW_TOOLBAR_PALETTE_H

#import <AppKit/AppKit.h>

/**
 * Closes the Customize Toolbar palette that runs for toolbar, if one does.
 *
 * The toolkit's palette keeps an unretained pointer to the toolbar it was
 * opened for and messages it when the palette closes.  A palette left
 * open after its window and toolbar were gone did that on a freed toolbar,
 * at the latest when the application closed all its windows on quitting.
 * Call it before the last reference to toolbar is dropped.
 */
void GWCloseCustomizationPaletteOfToolbar(NSToolbar *toolbar);

#endif
