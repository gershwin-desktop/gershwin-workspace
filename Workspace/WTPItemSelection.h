/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* How the test protocol selects items by name in a window.  Kept apart
 * from the protocol server so that it can be tested in-process with
 * stand-in views. */

#import <Foundation/Foundation.h>

/* Selects the items with these names in itemView and answers the paths
 * it was asked to select.  viewer is the viewer showing itemView, nil for
 * the desktop. */
NSArray *WTPSelectNamedItems(id itemView, id viewer, NSArray *names);
