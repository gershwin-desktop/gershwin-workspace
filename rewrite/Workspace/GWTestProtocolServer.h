/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Serves the Workspace Test Protocol (Tests/Contract/WTP.h) under its
 * Distributed Objects name, only when the application was started with -d.
 * Everything crosses as property list values; what the windows cannot do
 * yet answers "not implemented". */

#import "WTP.h"

@class GWAppDelegate;

@interface GWTestProtocolServer : NSObject <WTP>
- (instancetype)initWithDelegate:(GWAppDelegate *)delegate;
/* Registers the connection; NO when the name is taken. */
- (BOOL)start;
@end
