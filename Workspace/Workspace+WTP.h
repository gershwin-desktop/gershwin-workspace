/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import <Foundation/Foundation.h>

/* Registers the Workspace Test Protocol (Tests/Contract/WTP.h) under
 * WTPConnectionName.  Called by main() only when Workspace was started with
 * -d, after the application object exists. */
void WTPStartServer(void);
