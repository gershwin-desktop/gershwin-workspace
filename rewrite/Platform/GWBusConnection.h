/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* One session bus connection that owns a name and is served from the run
 * loop (S-PLAT-702), shared by the services of this framework that answer
 * on the bus.  Private to the framework.  Only functions that minibus's
 * libdbus subset implements are called. */

#ifndef GW_BUS_CONNECTION_H
#define GW_BUS_CONNECTION_H

#import <Foundation/Foundation.h>

#if defined(GW_HAVE_DBUS)
#include <dbus/dbus.h>

@interface GWBusConnection : NSObject
/* Connects to the bus at address (nil: the session's own), claims name
 * without queueing for it, adds the match rule (NULL: none) and hands
 * every message to filter with info, from the current run loop in the
 * default, modal and event tracking modes.  nil without a bus, or when
 * another process owns the name: that process keeps it. */
+ (instancetype)connectionAtAddress:(NSString *)address
                               name:(NSString *)name
                              match:(const char *)rule
                             filter:(DBusHandleMessageFunction)filter
                               info:(void *)info;
@property (nonatomic, readonly) DBusConnection *connection;
/* Sends a message and flushes it. */
- (void)send:(DBusMessage *)message;
/* Gives up the name and closes the connection; also done on dealloc. */
- (void)close;
@end

#endif

#endif
