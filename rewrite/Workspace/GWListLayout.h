/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The list view: a plain outline view whose data source reads the folder
 * model through the host (spike verdict, Documentation/rewrite/spikes.md).
 * The rows are flat for now; disclosure comes with the sub-folder work. */

#import "GWLayoutHost.h"

@interface GWListLayout : NSOutlineView <GWLayoutView>
@property (nonatomic, weak) id<GWLayoutHost> host;
@end
