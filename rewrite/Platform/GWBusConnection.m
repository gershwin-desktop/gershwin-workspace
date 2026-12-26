/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWBusConnection.h"

#if defined(GW_HAVE_DBUS)

#import <AppKit/NSApplication.h> /* the modal run loop modes */

@implementation GWBusConnection {
  DBusConnection *_connection;
  NSString *_name;
  DBusHandleMessageFunction _filter;
  void *_info;
  NSFileHandle *_socket;
  /* The bus library aborts the process when a filter it never got is
   * removed, as on a name another process holds. */
  BOOL _filtering;
}

static NSArray *RunLoopModes(void)
{
  return @[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode, NSEventTrackingRunLoopMode ];
}

+ (instancetype)connectionAtAddress:(NSString *)address
                               name:(NSString *)name
                              match:(const char *)rule
                             filter:(DBusHandleMessageFunction)filter
                               info:(void *)info
{
  GWBusConnection *bus = [[self alloc] init];

  return [bus openAtAddress:address name:name match:rule filter:filter info:info] ? bus : nil;
}

- (void)dealloc
{
  [self close];
}

- (DBusConnection *)connection
{
  return _connection;
}

- (BOOL)openAtAddress:(NSString *)address
                 name:(NSString *)name
                match:(const char *)rule
               filter:(DBusHandleMessageFunction)filter
                 info:(void *)info
{
  DBusError error;
  int fd = -1;
  int claimed;

  /* Before the connection may be used from more than one thread. */
  dbus_threads_init_default();
  dbus_error_init(&error);
  if (address != nil) {
    _connection = dbus_connection_open_private([address UTF8String], &error);
    if (_connection != NULL && !dbus_bus_register(_connection, &error)) {
      dbus_connection_close(_connection);
      dbus_connection_unref(_connection);
      _connection = NULL;
    }
  }
  else {
    _connection = dbus_bus_get_private(DBUS_BUS_SESSION, &error);
  }
  if (_connection == NULL) {
    NSLog(@"%@: no session bus (%s)", name, error.message ? error.message : "");
    dbus_error_free(&error);
    return NO;
  }
  dbus_connection_set_exit_on_disconnect(_connection, FALSE);
  claimed =
      dbus_bus_request_name(_connection, [name UTF8String], DBUS_NAME_FLAG_DO_NOT_QUEUE, &error);
  if (claimed != DBUS_REQUEST_NAME_REPLY_PRIMARY_OWNER &&
      claimed != DBUS_REQUEST_NAME_REPLY_ALREADY_OWNER) {
    NSLog(@"%@ is taken", name);
    dbus_error_free(&error);
    [self close];
    return NO;
  }
  _name = name;
  if (rule != NULL) {
    dbus_bus_add_match(_connection, rule, NULL);
  }
  _filter = filter;
  _info = info;
  _filtering = dbus_connection_add_filter(_connection, filter, info, NULL);
  if (!_filtering || !dbus_connection_get_unix_fd(_connection, &fd)) {
    [self close];
    return NO;
  }
  /* Served from the run loop on the socket; nothing polls. */
  _socket = [[NSFileHandle alloc] initWithFileDescriptor:fd closeOnDealloc:NO];
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(readable:)
                                               name:NSFileHandleDataAvailableNotification
                                             object:_socket];
  [_socket waitForDataInBackgroundAndNotifyForModes:RunLoopModes()];
  [self dispatch];
  return YES;
}

- (void)dispatch
{
  if (_connection == NULL) {
    return;
  }
  dbus_connection_read_write(_connection, 0);
  while (dbus_connection_dispatch(_connection) == DBUS_DISPATCH_DATA_REMAINS) {
  }
  dbus_connection_flush(_connection);
}

- (void)readable:(NSNotification *)notification
{
  [self dispatch];
  if (_connection != NULL && dbus_connection_get_is_connected(_connection)) {
    [_socket waitForDataInBackgroundAndNotifyForModes:RunLoopModes()];
  }
}

- (void)send:(DBusMessage *)message
{
  if (_connection != NULL && message != NULL) {
    dbus_connection_send(_connection, message, NULL);
    dbus_connection_flush(_connection);
  }
}

- (void)close
{
  if (_socket != nil) {
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:NSFileHandleDataAvailableNotification
                                                  object:_socket];
    _socket = nil;
  }
  if (_connection != NULL) {
    if (_filtering) {
      dbus_connection_remove_filter(_connection, _filter, _info);
      _filtering = NO;
    }
    /* The next owner need not wait for the socket to close. */
    if (_name != nil) {
      dbus_bus_release_name(_connection, [_name UTF8String], NULL);
      dbus_connection_flush(_connection);
      _name = nil;
    }
    dbus_connection_close(_connection);
    dbus_connection_unref(_connection);
    _connection = NULL;
  }
}

@end

#endif
