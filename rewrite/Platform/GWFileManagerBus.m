/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The FileManager1 service and the launcher entry signals on the session
 * bus, written from the freedesktop file manager interface page, the
 * Unity launcher entry description and the libdbus reference. */

#import "GWBusConnection.h"
#import "GWServices.h"

#import <AppKit/NSApplication.h> /* the modal run loop modes */

@implementation GWFileManagerService {
#if defined(GW_HAVE_DBUS)
  GWBusConnection *_bus;
#endif
}

- (instancetype)initWithDelegate:(id<GWFileManagerDelegate>)delegate
{
  self = [super init];
  if (self != nil) {
    _delegate = delegate;
  }
  return self;
}

- (void)dealloc
{
  [self unregister];
}

+ (NSArray *)existingPathsForURIs:(NSArray *)uris directoriesOnly:(BOOL)directoriesOnly
{
  NSMutableArray *paths = [NSMutableArray array];
  NSString *host = [[NSProcessInfo processInfo] hostName];
  NSFileManager *manager = [NSFileManager defaultManager];

  for (id uri in uris) {
    NSString *path = [uri isKindOfClass:[NSString class]] ? GWPathFromFileURI(uri, host) : nil;
    BOOL directory = NO;
    if (path != nil && [manager fileExistsAtPath:path isDirectory:&directory] &&
        (directory || !directoriesOnly) && ![paths containsObject:path]) {
      [paths addObject:path];
    }
  }
  return paths;
}

#if defined(GW_HAVE_DBUS)

static NSArray *runLoopModes(void)
{
  return @[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode, NSEventTrackingRunLoopMode ];
}

/* The two arguments of every method: an array of strings and a string.
 * nil when the message carries anything else. */
static NSArray *uriArgument(DBusMessage *message)
{
  DBusMessageIter arguments, array;
  NSMutableArray *uris = [NSMutableArray array];

  if (!dbus_message_iter_init(message, &arguments) ||
      dbus_message_iter_get_arg_type(&arguments) != DBUS_TYPE_ARRAY ||
      dbus_message_iter_get_element_type(&arguments) != DBUS_TYPE_STRING) {
    return nil;
  }
  dbus_message_iter_recurse(&arguments, &array);
  while (dbus_message_iter_get_arg_type(&array) == DBUS_TYPE_STRING) {
    const char *value = NULL;
    dbus_message_iter_get_basic(&array, (void *)&value);
    [uris addObject:[[NSString alloc] initWithBytes:value
                                             length:strlen(value)
                                           encoding:NSUTF8StringEncoding]];
    dbus_message_iter_next(&array);
  }
  /* The startup id is accepted and ignored (S-PLAT-703). */
  if (!dbus_message_iter_next(&arguments) ||
      dbus_message_iter_get_arg_type(&arguments) != DBUS_TYPE_STRING) {
    return nil;
  }
  /* Nothing may follow the startup id; dbus_message_iter_next answers that
   * where dbus_message_iter_has_next is no longer declared. */
  if (dbus_message_iter_next(&arguments)) {
    return nil;
  }
  return uris;
}

static id variantValue(DBusMessageIter *variant)
{
  DBusMessageIter inner;
  dbus_bool_t flag;
  dbus_int64_t number;
  dbus_int32_t small;
  double real;

  dbus_message_iter_recurse(variant, &inner);
  switch (dbus_message_iter_get_arg_type(&inner)) {
    case DBUS_TYPE_BOOLEAN:
      dbus_message_iter_get_basic(&inner, &flag);
      return @(flag ? YES : NO);
    case DBUS_TYPE_INT64:
      dbus_message_iter_get_basic(&inner, &number);
      return @(number);
    case DBUS_TYPE_INT32:
      dbus_message_iter_get_basic(&inner, &small);
      return @(small);
    case DBUS_TYPE_DOUBLE:
      dbus_message_iter_get_basic(&inner, &real);
      return @(real);
    default:
      return nil;
  }
}

/* Update(s app_uri, a{sv} properties) */
static void handleLauncherEntry(GWFileManagerService *service, DBusMessage *message)
{
  DBusMessageIter arguments, array, entry, variant;
  const char *uri = NULL;
  NSMutableDictionary *properties = [NSMutableDictionary dictionary];
  id<GWFileManagerDelegate> delegate = [service delegate];

  if (!dbus_message_iter_init(message, &arguments) ||
      dbus_message_iter_get_arg_type(&arguments) != DBUS_TYPE_STRING) {
    return;
  }
  dbus_message_iter_get_basic(&arguments, (void *)&uri);
  if (!dbus_message_iter_next(&arguments) ||
      dbus_message_iter_get_arg_type(&arguments) != DBUS_TYPE_ARRAY) {
    return;
  }
  dbus_message_iter_recurse(&arguments, &array);
  while (dbus_message_iter_get_arg_type(&array) == DBUS_TYPE_DICT_ENTRY) {
    const char *key = NULL;
    id value;
    dbus_message_iter_recurse(&array, &entry);
    dbus_message_iter_get_basic(&entry, (void *)&key);
    dbus_message_iter_next(&entry);
    if (dbus_message_iter_get_arg_type(&entry) == DBUS_TYPE_VARIANT) {
      variant = entry;
      value = variantValue(&variant);
      if (value != nil && key != NULL) {
        [properties setObject:value forKey:[NSString stringWithUTF8String:key]];
      }
    }
    dbus_message_iter_next(&array);
  }
  if ([delegate respondsToSelector:@selector(launcherEntry:didUpdate:)]) {
    [delegate launcherEntry:[NSString stringWithUTF8String:uri] didUpdate:properties];
  }
}

static DBusHandlerResult handleMessage(DBusConnection *connection, DBusMessage *message, void *info)
{
  GWFileManagerService *service = (__bridge GWFileManagerService *)info;
  const char *member = dbus_message_get_member(message);
  const char *interface = dbus_message_get_interface(message);
  const char *path = dbus_message_get_path(message);
  DBusMessage *reply;
  NSString *method;
  NSArray *uris;

  if (dbus_message_get_type(message) == DBUS_MESSAGE_TYPE_SIGNAL) {
    if (interface != NULL && strcmp(interface, [GWLauncherEntryInterface UTF8String]) == 0 &&
        member != NULL && strcmp(member, "Update") == 0) {
      handleLauncherEntry(service, message);
    }
    return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
  }
  if (dbus_message_get_type(message) != DBUS_MESSAGE_TYPE_METHOD_CALL || path == NULL ||
      strcmp(path, [GWFileManagerObjectPath UTF8String]) != 0) {
    return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
  }
  if (interface != NULL && strcmp(interface, "org.freedesktop.DBus.Properties") == 0) {
    return DBUS_HANDLER_RESULT_NOT_YET_HANDLED; /* standard, not worth a log line */
  }
  method = member != NULL ? [NSString stringWithUTF8String:member] : @"";
  uris = uriArgument(message);
  if ((interface != NULL && strcmp(interface, [GWFileManagerBusName UTF8String]) != 0) ||
      ![@[ @"ShowFolders", @"ShowItems", @"ShowItemProperties" ] containsObject:method]) {
    NSLog(@"GWFileManagerService: unhandled call %s.%@", interface ? interface : "", method);
    reply = dbus_message_new_error(message, DBUS_ERROR_UNKNOWN_METHOD, "No such method");
  }
  else if (uris == nil) {
    reply = dbus_message_new_error(message, DBUS_ERROR_INVALID_ARGS,
                                   "Expected an array of URIs and a startup id");
  }
  else {
    reply = dbus_message_new_method_return(message);
    /* The reply goes out before any window appears. */
    [service performSelector:@selector(perform:)
                  withObject:@[ method, uris ]
                  afterDelay:0
                     inModes:runLoopModes()];
  }
  if (reply != NULL) {
    dbus_connection_send(connection, reply, NULL);
    dbus_message_unref(reply);
  }
  dbus_connection_flush(connection);
  return DBUS_HANDLER_RESULT_HANDLED;
}

- (void)perform:(NSArray *)request
{
  NSString *method = [request objectAtIndex:0];
  NSArray *uris = [request objectAtIndex:1];
  id<GWFileManagerDelegate> delegate = _delegate;

  if ([method isEqual:@"ShowFolders"]) {
    [delegate showFolders:[GWFileManagerService existingPathsForURIs:uris directoriesOnly:YES]];
  }
  else if ([method isEqual:@"ShowItems"]) {
    [delegate showItems:GWItemsByParent([GWFileManagerService existingPathsForURIs:uris
                                                                   directoriesOnly:NO])];
  }
  else {
    [delegate showItemProperties:[GWFileManagerService existingPathsForURIs:uris
                                                            directoriesOnly:NO]];
  }
}

- (BOOL)registerAtAddress:(NSString *)address
{
  if (_bus != nil) {
    return YES;
  }
  _bus = [GWBusConnection
      connectionAtAddress:address
                     name:GWFileManagerBusName
                    match:"type='signal',interface='com.canonical.Unity.LauncherEntry'"
                   filter:handleMessage
                     info:(__bridge void *)self];
  return _bus != nil;
}

- (void)unregister
{
  [_bus close];
  _bus = nil;
}

#else /* no bus library */

- (BOOL)registerAtAddress:(NSString *)address
{
  return NO;
}

- (void)unregister
{
}

#endif

@end
