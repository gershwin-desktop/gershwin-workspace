/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWFileChooserPortal.h"
#import "GWBusConnection.h"

#import <AppKit/NSApplication.h> /* the modal run loop modes */

NSString *const GWPortalBusName = @"org.freedesktop.portal.Desktop";
NSString *const GWPortalObjectPath = @"/org/freedesktop/portal/desktop";
const unsigned GWFileChooserPortalVersion = 4;

static NSString *const FileChooserInterface = @"org.freedesktop.portal.FileChooser";
static NSString *const RequestInterface = @"org.freedesktop.portal.Request";

/* The standard error names, spelled out: minibus's headers name only the
 * errors its library itself raises. */
static const char *const UnknownInterfaceError = "org.freedesktop.DBus.Error.UnknownInterface";
static const char *const UnknownPropertyError = "org.freedesktop.DBus.Error.UnknownProperty";
static const char *const PropertyReadOnlyError = "org.freedesktop.DBus.Error.PropertyReadOnly";

NSString *GWFileURIFromPath(NSString *path)
{
  const char *bytes = [path fileSystemRepresentation];
  NSMutableString *uri = [NSMutableString stringWithString:@"file://"];

  for (const unsigned char *b = (const unsigned char *)bytes; *b != 0; b++) {
    if ((*b >= 'a' && *b <= 'z') || (*b >= 'A' && *b <= 'Z') || (*b >= '0' && *b <= '9') ||
        strchr("-._~/", *b) != NULL) {
      [uri appendFormat:@"%c", *b];
    }
    else {
      [uri appendFormat:@"%%%02X", *b];
    }
  }
  return uri;
}

/* A byte string of the portal: a path with its trailing NUL. */
static NSString *PathOfBytes(id value)
{
  NSData *data = [value isKindOfClass:[NSData class]] ? value : nil;
  NSUInteger length = [data length];
  const char *bytes = [data bytes];

  while (length > 0 && bytes[length - 1] == 0) {
    length--;
  }
  if (length == 0 || bytes[0] != '/') {
    return nil;
  }
  return [[NSFileManager defaultManager] stringWithFileSystemRepresentation:bytes length:length];
}

/* A file name of SaveFiles: a byte string without a slash. */
static NSString *NameOfBytes(id value)
{
  NSData *data = [value isKindOfClass:[NSData class]] ? value : nil;
  NSUInteger length = [data length];
  const char *bytes = [data bytes];

  while (length > 0 && bytes[length - 1] == 0) {
    length--;
  }
  if (length == 0 || memchr(bytes, '/', length) != NULL) {
    return nil;
  }
  return [[NSFileManager defaultManager] stringWithFileSystemRepresentation:bytes length:length];
}

static NSString *StringOf(id value)
{
  return [value isKindOfClass:[NSString class]] && [value length] > 0 ? value : nil;
}

/* The X11 window of "x11:<hex>". */
static NSNumber *ParentWindowOf(NSString *parent)
{
  unsigned long long window = 0;

  if (![parent hasPrefix:@"x11:"] ||
      ![[NSScanner scannerWithString:[parent substringFromIndex:4]] scanHexLongLong:&window] ||
      window == 0) {
    return nil;
  }
  return @(window);
}

/* A portal filter, (s name, a(us) patterns), as the service has it. */
static NSDictionary *FilterOf(id portalFilter)
{
  NSMutableArray *patterns = [NSMutableArray array];
  NSMutableArray *types = [NSMutableArray array];

  if (![portalFilter isKindOfClass:[NSArray class]] || [portalFilter count] != 2) {
    return nil;
  }
  for (id item in [portalFilter objectAtIndex:1]) {
    if (![item isKindOfClass:[NSArray class]] || [item count] != 2 ||
        StringOf([item objectAtIndex:1]) == nil) {
      continue;
    }
    [[[item objectAtIndex:0] intValue] == 1 ? types : patterns addObject:[item objectAtIndex:1]];
  }
  return @{
    @"Name" : StringOf([portalFilter objectAtIndex:0]) ?: @"",
    @"Patterns" : patterns,
    @"MIMETypes" : types
  };
}

/* The portal filters of a call, with current_filter at the end when the
 * list does not have it: the list the panel shows. */
static NSArray *PortalFilters(NSDictionary *options)
{
  NSMutableArray *filters = [NSMutableArray array];
  id current = [options objectForKey:@"current_filter"];

  for (id filter in [options objectForKey:@"filters"]) {
    if (FilterOf(filter) != nil) {
      [filters addObject:filter];
    }
  }
  if (FilterOf(current) != nil && ![filters containsObject:current]) {
    [filters addObject:current];
  }
  return filters;
}

static NSDictionary *ChoiceOf(id portalChoice)
{
  NSMutableArray *options = [NSMutableArray array];

  if (![portalChoice isKindOfClass:[NSArray class]] || [portalChoice count] != 4 ||
      StringOf([portalChoice objectAtIndex:0]) == nil) {
    return nil;
  }
  for (id option in [portalChoice objectAtIndex:2]) {
    if ([option isKindOfClass:[NSArray class]] && [option count] == 2) {
      [options
          addObject:@{ @"ID" : [option objectAtIndex:0], @"Label" : [option objectAtIndex:1] }];
    }
  }
  NSMutableDictionary *choice = [NSMutableDictionary dictionaryWithDictionary:@{
    @"ID" : [portalChoice objectAtIndex:0],
    @"Label" : StringOf([portalChoice objectAtIndex:1]) ?: [portalChoice objectAtIndex:0],
    @"Default" : [portalChoice objectAtIndex:3]
  }];
  if ([options count] > 0) {
    [choice setObject:options forKey:@"Options"];
  }
  return choice;
}

NSDictionary *GWFilePanelRequestFromPortal(NSString *method, NSString *parentWindow,
                                           NSString *title, NSDictionary *options,
                                           NSString *requestID)
{
  NSMutableDictionary *request = [NSMutableDictionary dictionary];
  NSMutableArray *filters = [NSMutableArray array];
  NSMutableArray *choices = [NSMutableArray array];
  NSArray *portalFilters = PortalFilters(options);
  id current = [options objectForKey:@"current_filter"];
  NSString *folder = PathOfBytes([options objectForKey:@"current_folder"]);

  [request setObject:requestID forKey:@"RequestID"];
  if ([method isEqual:@"OpenFile"]) {
    BOOL directory = [[options objectForKey:@"directory"] boolValue];
    [request setObject:directory ? @"ChooseFolder" : @"Open" forKey:@"Mode"];
    [request setObject:@([[options objectForKey:@"multiple"] boolValue]) forKey:@"AllowsMultiple"];
  }
  else if ([method isEqual:@"SaveFile"]) {
    [request setObject:@"Save" forKey:@"Mode"];
    if (StringOf([options objectForKey:@"current_name"]) != nil) {
      [request setObject:[options objectForKey:@"current_name"] forKey:@"Name"];
    }
    if (PathOfBytes([options objectForKey:@"current_file"]) != nil) {
      [request setObject:PathOfBytes([options objectForKey:@"current_file"]) forKey:@"File"];
    }
  }
  else if ([method isEqual:@"SaveFiles"]) {
    /* The files are saved under their own names in the folder chosen. */
    [request setObject:@"ChooseFolder" forKey:@"Mode"];
  }
  else {
    return nil;
  }
  if (folder != nil) {
    [request setObject:folder forKey:@"Folder"];
  }
  if (StringOf(title) != nil) {
    [request setObject:title forKey:@"Title"];
  }
  if (StringOf([options objectForKey:@"accept_label"]) != nil) {
    [request setObject:[options objectForKey:@"accept_label"] forKey:@"Prompt"];
  }
  if (ParentWindowOf(parentWindow) != nil) {
    [request setObject:ParentWindowOf(parentWindow) forKey:@"ParentWindow"];
  }
  for (id filter in portalFilters) {
    [filters addObject:FilterOf(filter)];
  }
  if ([filters count] > 0) {
    [request setObject:filters forKey:@"Filters"];
    if (FilterOf(current) != nil) {
      [request setObject:@([portalFilters indexOfObject:current]) forKey:@"CurrentFilter"];
    }
  }
  for (id choice in [options objectForKey:@"choices"]) {
    if (ChoiceOf(choice) != nil) {
      [choices addObject:ChoiceOf(choice)];
    }
  }
  if ([choices count] > 0) {
    [request setObject:choices forKey:@"Choices"];
  }
  return GWFilePanelNormalizedRequest(request);
}

NSDictionary *GWPortalResultsFromReply(NSDictionary *reply, NSString *method, NSDictionary *options,
                                       NSDictionary *request, unsigned *response)
{
  NSMutableDictionary *results = [NSMutableDictionary dictionary];
  NSMutableArray *uris = [NSMutableArray array];
  NSMutableArray *choices = [NSMutableArray array];
  NSArray *paths;
  NSArray *filters = PortalFilters(options);
  NSNumber *current = [reply objectForKey:@"CurrentFilter"];

  reply = GWFilePanelNormalizedReply(reply);
  /* Callers read "uris" without asking whether it is there (GTK 3 crashes
   * on its absence), so every Response carries it. */
  [results setObject:uris forKey:@"uris"];
  if (![[reply objectForKey:@"Result"] isEqual:@"OK"]) {
    *response = 1;
    return results;
  }
  *response = 0;
  paths = [reply objectForKey:@"Paths"];
  if ([method isEqual:@"SaveFiles"]) {
    for (id bytes in [options objectForKey:@"files"]) {
      NSString *name = NameOfBytes(bytes);
      if (name != nil) {
        [uris
            addObject:GWFileURIFromPath([[paths firstObject] stringByAppendingPathComponent:name])];
      }
    }
  }
  else {
    for (NSString *path in paths) {
      [uris addObject:GWFileURIFromPath(path)];
    }
  }
  for (NSDictionary *choice in [request objectForKey:@"Choices"]) {
    id value = [[reply objectForKey:@"Choices"] objectForKey:[choice objectForKey:@"ID"]];
    if (value != nil) {
      [choices addObject:@[ [choice objectForKey:@"ID"], value ]];
    }
  }
  if ([choices count] > 0) {
    [results setObject:choices forKey:@"choices"];
  }
  if (current != nil && [current integerValue] >= 0 &&
      (NSUInteger)[current integerValue] < [filters count]) {
    [results setObject:[filters objectAtIndex:[current integerValue]] forKey:@"current_filter"];
  }
  return results;
}

/* One request from the call to its Response. */
@interface GWPortalRequest : NSObject
@property (nonatomic, copy) NSString *handle;
@property (nonatomic, copy) NSString *sender;
@property (nonatomic, copy) NSString *method;
@property (nonatomic, copy) NSString *parentWindow;
@property (nonatomic, copy) NSString *title;
@property (nonatomic, strong) NSDictionary *options;
@property (nonatomic, strong) NSDictionary *request;
/* Closed by the caller: no Response follows. */
@property (nonatomic) BOOL closed;
@end

@implementation GWPortalRequest
@end

#if defined(GW_HAVE_DBUS)

static NSArray *RunLoopModes(void)
{
  return @[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode, NSEventTrackingRunLoopMode ];
}

/* Any value of a message as Foundation objects: strings, numbers, NSData
 * for byte arrays, dictionaries for dictionary arrays, arrays for other
 * arrays and structs. */
static id DecodeValue(DBusMessageIter *iter)
{
  DBusMessageIter inner;
  int type = dbus_message_iter_get_arg_type(iter);

  switch (type) {
    case DBUS_TYPE_STRING:
    case DBUS_TYPE_OBJECT_PATH:
    case DBUS_TYPE_SIGNATURE: {
      const char *value = NULL;
      dbus_message_iter_get_basic(iter, (void *)&value);
      return [NSString stringWithUTF8String:value];
    }
    case DBUS_TYPE_BOOLEAN: {
      dbus_bool_t value;
      dbus_message_iter_get_basic(iter, &value);
      return @(value ? YES : NO);
    }
    case DBUS_TYPE_BYTE: {
      unsigned char value;
      dbus_message_iter_get_basic(iter, &value);
      return @(value);
    }
    case DBUS_TYPE_INT32: {
      dbus_int32_t value;
      dbus_message_iter_get_basic(iter, &value);
      return @(value);
    }
    case DBUS_TYPE_UINT32: {
      dbus_uint32_t value;
      dbus_message_iter_get_basic(iter, &value);
      return @(value);
    }
    case DBUS_TYPE_INT64: {
      dbus_int64_t value;
      dbus_message_iter_get_basic(iter, &value);
      return @(value);
    }
    case DBUS_TYPE_UINT64: {
      dbus_uint64_t value;
      dbus_message_iter_get_basic(iter, &value);
      return @(value);
    }
    case DBUS_TYPE_DOUBLE: {
      double value;
      dbus_message_iter_get_basic(iter, &value);
      return @(value);
    }
    case DBUS_TYPE_VARIANT:
      dbus_message_iter_recurse(iter, &inner);
      return DecodeValue(&inner);
    case DBUS_TYPE_ARRAY: {
      int element = dbus_message_iter_get_element_type(iter);
      NSMutableData *bytes = [NSMutableData data];
      NSMutableDictionary *dictionary = [NSMutableDictionary dictionary];
      NSMutableArray *array = [NSMutableArray array];
      dbus_message_iter_recurse(iter, &inner);
      while (dbus_message_iter_get_arg_type(&inner) != DBUS_TYPE_INVALID) {
        if (element == DBUS_TYPE_BYTE) {
          unsigned char value;
          dbus_message_iter_get_basic(&inner, &value);
          [bytes appendBytes:&value length:1];
        }
        else if (element == DBUS_TYPE_DICT_ENTRY) {
          DBusMessageIter entry;
          id key, value;
          dbus_message_iter_recurse(&inner, &entry);
          key = DecodeValue(&entry);
          dbus_message_iter_next(&entry);
          value = DecodeValue(&entry);
          if (key != nil && value != nil) {
            [dictionary setObject:value forKey:key];
          }
        }
        else {
          id value = DecodeValue(&inner);
          if (value != nil) {
            [array addObject:value];
          }
        }
        dbus_message_iter_next(&inner);
      }
      return element == DBUS_TYPE_BYTE         ? (id)bytes
             : element == DBUS_TYPE_DICT_ENTRY ? (id)dictionary
                                               : (id)array;
    }
    case DBUS_TYPE_STRUCT: {
      NSMutableArray *fields = [NSMutableArray array];
      dbus_message_iter_recurse(iter, &inner);
      while (dbus_message_iter_get_arg_type(&inner) != DBUS_TYPE_INVALID) {
        id value = DecodeValue(&inner);
        if (value != nil) {
          [fields addObject:value];
        }
        dbus_message_iter_next(&inner);
      }
      return fields;
    }
    default:
      return nil;
  }
}

static void AppendString(DBusMessageIter *iter, NSString *string)
{
  const char *value = [string UTF8String];
  dbus_message_iter_append_basic(iter, DBUS_TYPE_STRING, &value);
}

/* A filter in the portal's shape, (sa(us)). */
static void AppendFilter(DBusMessageIter *iter, NSArray *filter)
{
  DBusMessageIter fields, items, item;

  dbus_message_iter_open_container(iter, DBUS_TYPE_STRUCT, NULL, &fields);
  AppendString(&fields, [filter objectAtIndex:0]);
  dbus_message_iter_open_container(&fields, DBUS_TYPE_ARRAY, "(us)", &items);
  for (NSArray *pair in [filter objectAtIndex:1]) {
    dbus_uint32_t kind = [[pair objectAtIndex:0] unsignedIntValue];
    dbus_message_iter_open_container(&items, DBUS_TYPE_STRUCT, NULL, &item);
    dbus_message_iter_append_basic(&item, DBUS_TYPE_UINT32, &kind);
    AppendString(&item, [pair objectAtIndex:1]);
    dbus_message_iter_close_container(&items, &item);
  }
  dbus_message_iter_close_container(&fields, &items);
  dbus_message_iter_close_container(iter, &fields);
}

/* One entry of an a{sv} whose value is written by append. */
static void AppendEntry(DBusMessageIter *array, NSString *key, const char *signature,
                        void (^append)(DBusMessageIter *variant))
{
  DBusMessageIter entry, variant;

  dbus_message_iter_open_container(array, DBUS_TYPE_DICT_ENTRY, NULL, &entry);
  AppendString(&entry, key);
  dbus_message_iter_open_container(&entry, DBUS_TYPE_VARIANT, signature, &variant);
  append(&variant);
  dbus_message_iter_close_container(&entry, &variant);
  dbus_message_iter_close_container(array, &entry);
}

static void AppendResults(DBusMessageIter *iter, NSDictionary *results)
{
  DBusMessageIter array;

  dbus_message_iter_open_container(iter, DBUS_TYPE_ARRAY, "{sv}", &array);
  if ([results objectForKey:@"uris"] != nil) {
    AppendEntry(&array, @"uris", "as", ^(DBusMessageIter *variant) {
      DBusMessageIter uris;
      dbus_message_iter_open_container(variant, DBUS_TYPE_ARRAY, "s", &uris);
      for (NSString *uri in [results objectForKey:@"uris"]) {
        AppendString(&uris, uri);
      }
      dbus_message_iter_close_container(variant, &uris);
    });
  }
  if ([results objectForKey:@"choices"] != nil) {
    AppendEntry(&array, @"choices", "a(ss)", ^(DBusMessageIter *variant) {
      DBusMessageIter choices, choice;
      dbus_message_iter_open_container(variant, DBUS_TYPE_ARRAY, "(ss)", &choices);
      for (NSArray *pair in [results objectForKey:@"choices"]) {
        dbus_message_iter_open_container(&choices, DBUS_TYPE_STRUCT, NULL, &choice);
        AppendString(&choice, [pair objectAtIndex:0]);
        AppendString(&choice, [pair objectAtIndex:1]);
        dbus_message_iter_close_container(&choices, &choice);
      }
      dbus_message_iter_close_container(variant, &choices);
    });
  }
  if ([results objectForKey:@"current_filter"] != nil) {
    AppendEntry(&array, @"current_filter", "(sa(us))", ^(DBusMessageIter *variant) {
      AppendFilter(variant, [results objectForKey:@"current_filter"]);
    });
  }
  dbus_message_iter_close_container(iter, &array);
}

static DBusHandlerResult HandleMessage(DBusConnection *connection, DBusMessage *message,
                                       void *info);

@implementation GWFileChooserPortal {
  __weak id<GWFilePanelPresenter> _presenter;
  GWBusConnection *_bus;
  /* Handle path -> GWPortalRequest. */
  NSMutableDictionary *_requests;
  NSUInteger _counter;
}

- (instancetype)initWithPresenter:(id<GWFilePanelPresenter>)presenter
{
  self = [super init];
  if (self != nil) {
    _presenter = presenter;
    _requests = [NSMutableDictionary dictionary];
  }
  return self;
}

- (void)dealloc
{
  [self unregister];
}

- (BOOL)registerAtAddress:(NSString *)address
{
  if (_bus != nil) {
    return YES;
  }
  _bus = [GWBusConnection connectionAtAddress:address
                                         name:GWPortalBusName
                                        match:NULL
                                       filter:HandleMessage
                                         info:(__bridge void *)self];
  return _bus != nil;
}

- (void)unregister
{
  id<GWFilePanelPresenter> presenter = _presenter;

  for (GWPortalRequest *request in [_requests allValues]) {
    request.closed = YES;
    [presenter dismissFilePanel:[request.request objectForKey:@"RequestID"]];
  }
  [_requests removeAllObjects];
  [_bus close];
  _bus = nil;
}

static void Reply(DBusConnection *connection, DBusMessage *reply)
{
  if (reply != NULL) {
    dbus_connection_send(connection, reply, NULL);
    dbus_connection_flush(connection);
    dbus_message_unref(reply);
  }
}

static DBusHandlerResult HandleMessage(DBusConnection *connection, DBusMessage *message, void *info)
{
  return [(__bridge GWFileChooserPortal *)info handle:message];
}

- (DBusHandlerResult)handle:(DBusMessage *)message
{
  DBusConnection *connection = [_bus connection];
  const char *interface = dbus_message_get_interface(message);
  const char *member = dbus_message_get_member(message);
  const char *path = dbus_message_get_path(message);
  NSString *method, *object;

  if (dbus_message_get_type(message) != DBUS_MESSAGE_TYPE_METHOD_CALL || path == NULL ||
      member == NULL) {
    return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
  }
  method = [NSString stringWithUTF8String:member];
  object = [NSString stringWithUTF8String:path];
  if ([object isEqual:GWPortalObjectPath] && interface != NULL &&
      [FileChooserInterface isEqual:[NSString stringWithUTF8String:interface]] &&
      [@[ @"OpenFile", @"SaveFile", @"SaveFiles" ] containsObject:method]) {
    [self call:method message:message connection:connection];
    return DBUS_HANDLER_RESULT_HANDLED;
  }
  if ([object isEqual:GWPortalObjectPath] && interface != NULL &&
      strcmp(interface, "org.freedesktop.DBus.Properties") == 0) {
    [self properties:method message:message connection:connection];
    return DBUS_HANDLER_RESULT_HANDLED;
  }
  if ([_requests objectForKey:object] != nil && [method isEqual:@"Close"] &&
      (interface == NULL || [RequestInterface isEqual:[NSString stringWithUTF8String:interface]])) {
    GWPortalRequest *request = [_requests objectForKey:object];
    request.closed = YES;
    Reply(connection, dbus_message_new_method_return(message));
    [_presenter dismissFilePanel:[request.request objectForKey:@"RequestID"]];
    return DBUS_HANDLER_RESULT_HANDLED;
  }
  /* The bus library answers the rest as unknown. */
  return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
}

/* S-PLAT-723: the version property, which callers read before they use
 * the interface. */
- (void)properties:(NSString *)method
           message:(DBusMessage *)message
        connection:(DBusConnection *)connection
{
  DBusMessageIter arguments, iter, array, variant;
  NSString *interface = nil, *property = nil;
  dbus_uint32_t version = GWFileChooserPortalVersion;
  DBusMessage *reply;

  if (dbus_message_iter_init(message, &arguments)) {
    interface = DecodeValue(&arguments);
    if (dbus_message_iter_next(&arguments)) {
      property = DecodeValue(&arguments);
    }
  }
  if (![interface isKindOfClass:[NSString class]] || ![interface isEqual:FileChooserInterface]) {
    Reply(connection, dbus_message_new_error(message, UnknownInterfaceError, "No such interface"));
    return;
  }
  if ([method isEqual:@"GetAll"]) {
    reply = dbus_message_new_method_return(message);
    dbus_message_iter_init_append(reply, &iter);
    dbus_message_iter_open_container(&iter, DBUS_TYPE_ARRAY, "{sv}", &array);
    AppendEntry(&array, @"version", "u", ^(DBusMessageIter *value) {
      dbus_message_iter_append_basic(value, DBUS_TYPE_UINT32, &version);
    });
    dbus_message_iter_close_container(&iter, &array);
    Reply(connection, reply);
  }
  else if ([method isEqual:@"Get"] && [property isEqual:@"version"]) {
    reply = dbus_message_new_method_return(message);
    dbus_message_iter_init_append(reply, &iter);
    dbus_message_iter_open_container(&iter, DBUS_TYPE_VARIANT, "u", &variant);
    dbus_message_iter_append_basic(&variant, DBUS_TYPE_UINT32, &version);
    dbus_message_iter_close_container(&iter, &variant);
    Reply(connection, reply);
  }
  else if ([method isEqual:@"Get"]) {
    Reply(connection, dbus_message_new_error(message, UnknownPropertyError, "No such property"));
  }
  else {
    Reply(connection, dbus_message_new_error(message, PropertyReadOnlyError, "Read only"));
  }
}

/* S-PLAT-721: the handle path the caller predicts from its unique name and
 * its token. */
- (NSString *)handleFor:(NSString *)sender token:(NSString *)token
{
  NSString *name = [[sender hasPrefix:@":"] ? [sender substringFromIndex:1] : sender
      stringByReplacingOccurrencesOfString:@"."
                                withString:@"_"];
  NSCharacterSet *bad = [[NSCharacterSet
      characterSetWithCharactersInString:
          @"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789_"] invertedSet];
  NSString *handle;

  if ([token length] == 0 || [token rangeOfCharacterFromSet:bad].location != NSNotFound) {
    token = [NSString stringWithFormat:@"gw%lu", (unsigned long)++_counter];
  }
  handle = [NSString stringWithFormat:@"%@/request/%@/%@", GWPortalObjectPath, name, token];
  while ([_requests objectForKey:handle] != nil) {
    handle = [NSString stringWithFormat:@"%@/request/%@/gw%lu", GWPortalObjectPath, name,
                                        (unsigned long)++_counter];
  }
  return handle;
}

- (void)call:(NSString *)method
       message:(DBusMessage *)message
    connection:(DBusConnection *)connection
{
  DBusMessageIter arguments;
  GWPortalRequest *request = [[GWPortalRequest alloc] init];
  NSString *parent = nil, *title = nil;
  NSDictionary *options = nil;
  const char *sender = dbus_message_get_sender(message);
  const char *handle;
  DBusMessage *reply;

  if (dbus_message_iter_init(message, &arguments)) {
    parent = DecodeValue(&arguments);
    if (dbus_message_iter_next(&arguments)) {
      title = DecodeValue(&arguments);
      if (dbus_message_iter_next(&arguments)) {
        options = DecodeValue(&arguments);
      }
    }
  }
  if (![parent isKindOfClass:[NSString class]] || ![title isKindOfClass:[NSString class]] ||
      ![options isKindOfClass:[NSDictionary class]] || sender == NULL) {
    Reply(connection, dbus_message_new_error(message, DBUS_ERROR_INVALID_ARGS,
                                             "Expected a parent window, a title and options"));
    return;
  }
  request.sender = [NSString stringWithUTF8String:sender];
  request.handle = [self handleFor:request.sender token:[options objectForKey:@"handle_token"]];
  request.method = method;
  request.parentWindow = parent;
  request.title = title;
  request.options = options;
  [_requests setObject:request forKey:request.handle];

  reply = dbus_message_new_method_return(message);
  handle = [request.handle UTF8String];
  dbus_message_append_args(reply, DBUS_TYPE_OBJECT_PATH, &handle, DBUS_TYPE_INVALID);
  Reply(connection, reply);
  /* The request is made into a panel request off the main thread: a MIME
   * type of a filter reads the system's table. */
  [NSThread detachNewThreadSelector:@selector(prepare:) toTarget:self withObject:request];
}

- (void)prepare:(GWPortalRequest *)request
{
  @autoreleasepool {
    NSString *identifier = [NSString stringWithFormat:@"portal-%@", request.handle];
    NSDictionary *panel = GWFilePanelRequestFromPortal(request.method, request.parentWindow,
                                                       request.title, request.options, identifier);
    request.request = GWFilePanelPreparedRequest(panel);
    [self performSelectorOnMainThread:@selector(present:)
                           withObject:request
                        waitUntilDone:NO
                                modes:RunLoopModes()];
  }
}

- (void)present:(GWPortalRequest *)request
{
  id<GWFilePanelPresenter> presenter = _presenter;
  __weak GWFileChooserPortal *weakSelf = self;

  if (request.closed || [_requests objectForKey:request.handle] != request) {
    return;
  }
  if (presenter == nil || request.request == nil) {
    [self respond:request code:2 results:@{ @"uris" : @[] }];
    return;
  }
  [presenter presentFilePanel:request.request
                       finish:^(NSDictionary *reply) {
                         unsigned code = 2;
                         NSDictionary *results = GWPortalResultsFromReply(
                             reply, request.method, request.options, request.request, &code);
                         [weakSelf respond:request code:code results:results];
                       }];
}

/* S-PLAT-722: the Response signal on the request's object, to the caller
 * only. */
- (void)respond:(GWPortalRequest *)request code:(unsigned)code results:(NSDictionary *)results
{
  DBusMessage *signal;
  DBusMessageIter iter;
  dbus_uint32_t response = code;

  [_requests removeObjectForKey:request.handle];
  if (request.closed || _bus == nil) {
    return;
  }
  signal = dbus_message_new_signal([request.handle UTF8String], [RequestInterface UTF8String],
                                   "Response");
  dbus_message_set_destination(signal, [request.sender UTF8String]);
  dbus_message_iter_init_append(signal, &iter);
  dbus_message_iter_append_basic(&iter, DBUS_TYPE_UINT32, &response);
  AppendResults(&iter, results);
  [_bus send:signal];
  dbus_message_unref(signal);
}

@end

#else /* no bus library */

@implementation GWFileChooserPortal

- (instancetype)initWithPresenter:(id<GWFilePanelPresenter>)presenter
{
  return [super init];
}

- (BOOL)registerAtAddress:(NSString *)address
{
  return NO;
}

- (void)unregister
{
}

@end

#endif
