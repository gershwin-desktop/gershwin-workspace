/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The FileChooser portal (S-PLAT-720 to S-PLAT-725): the mapping of its
 * calls onto file panel requests and of the replies onto its Response, and
 * the service on a private bus (minibus where it is installed, else the
 * system's bus daemon), called from another thread with plain bus library
 * calls as a toolkit calls it.  A stand-in presenter answers by the title
 * of the request. */

#import "GWFileChooserPortal.h"
#import "GWServices.h"
#import "Testing.h"
#include <dbus/dbus.h>

/* A program of the system: in /usr/bin, or where the BSDs keep the ones
 * from packages. */
static NSString *SystemTool(NSString *name)
{
  NSString *directory;

  for (directory in @[ @"/usr/bin", @"/usr/local/bin", @"/usr/pkg/bin" ]) {
    NSString *path = [directory stringByAppendingPathComponent:name];

    if ([[NSFileManager defaultManager] isExecutableFileAtPath:path]) {
      return path;
    }
  }
  return [@"/usr/bin" stringByAppendingPathComponent:name];
}

@interface Presenter : NSObject <GWFilePanelPresenter>
@property (nonatomic, retain) NSMutableArray *shown;
@property (nonatomic, retain) NSMutableArray *dismissed;
@property (nonatomic, retain) NSMutableDictionary *finishers;
@end

@implementation Presenter
- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _shown = [[NSMutableArray alloc] init];
    _dismissed = [[NSMutableArray alloc] init];
    _finishers = [[NSMutableDictionary alloc] init];
  }
  return self;
}
/* "ok": chosen at once; "cancel": cancelled at once; else it waits. */
- (void)presentFilePanel:(NSDictionary *)request finish:(void (^)(NSDictionary *))finish
{
  NSString *title = [request objectForKey:@"Title"];
  NSArray *choices = [request objectForKey:@"Choices"];
  [_shown addObject:request];
  if ([title isEqual:@"ok"]) {
    finish(@{
      @"Result" : @"OK",
      @"Paths" : [[request objectForKey:@"Mode"] isEqual:@"ChooseFolder"]
          ? @[ @"/tmp/out dir" ]
          : @[ @"/tmp/a b.txt", @"/tmp/c.txt" ],
      @"CurrentFilter" : @1,
      @"Choices" : [choices count] > 0 ? @{ @"enc" : @"latin1" } : @{}
    });
  }
  else if ([title isEqual:@"cancel"]) {
    finish(@{ @"Result" : @"Cancel" });
  }
  else {
    [_finishers setObject:[[finish copy] autorelease] forKey:[request objectForKey:@"RequestID"]];
  }
}
- (void)dismissFilePanel:(NSString *)identifier
{
  void (^finish)(NSDictionary *) = [_finishers objectForKey:identifier];
  [_dismissed addObject:identifier];
  if (finish != nil) {
    finish(nil);
    [_finishers removeObjectForKey:identifier];
  }
}
@end

static void RunUntil(NSTimeInterval seconds, BOOL (^done)(void))
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:seconds];

  while (!done() && [limit timeIntervalSinceNow] > 0) {
    @autoreleasepool {
      [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                               beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
    }
  }
}

/* ---- the calling program, on its own thread ---- */

static void AppendString(DBusMessageIter *iter, const char *value)
{
  dbus_message_iter_append_basic(iter, DBUS_TYPE_STRING, &value);
}

static void OpenEntry(DBusMessageIter *array, const char *key, const char *signature,
                      DBusMessageIter *entry, DBusMessageIter *variant)
{
  dbus_message_iter_open_container(array, DBUS_TYPE_DICT_ENTRY, NULL, entry);
  AppendString(entry, key);
  dbus_message_iter_open_container(entry, DBUS_TYPE_VARIANT, signature, variant);
}

static void CloseEntry(DBusMessageIter *array, DBusMessageIter *entry, DBusMessageIter *variant)
{
  dbus_message_iter_close_container(entry, variant);
  dbus_message_iter_close_container(array, entry);
}

static void StringOption(DBusMessageIter *array, const char *key, const char *value)
{
  DBusMessageIter entry, variant;
  OpenEntry(array, key, "s", &entry, &variant);
  AppendString(&variant, value);
  CloseEntry(array, &entry, &variant);
}

static void BoolOption(DBusMessageIter *array, const char *key, dbus_bool_t value)
{
  DBusMessageIter entry, variant;
  OpenEntry(array, key, "b", &entry, &variant);
  dbus_message_iter_append_basic(&variant, DBUS_TYPE_BOOLEAN, &value);
  CloseEntry(array, &entry, &variant);
}

static void AppendBytes(DBusMessageIter *iter, const char *value)
{
  DBusMessageIter bytes;
  size_t i, length = strlen(value) + 1;
  dbus_message_iter_open_container(iter, DBUS_TYPE_ARRAY, "y", &bytes);
  for (i = 0; i < length; i++) {
    unsigned char byte = (unsigned char)value[i];
    dbus_message_iter_append_basic(&bytes, DBUS_TYPE_BYTE, &byte);
  }
  dbus_message_iter_close_container(iter, &bytes);
}

static void BytesOption(DBusMessageIter *array, const char *key, const char *value)
{
  DBusMessageIter entry, variant;
  OpenEntry(array, key, "ay", &entry, &variant);
  AppendBytes(&variant, value);
  CloseEntry(array, &entry, &variant);
}

static void AppendFilter(DBusMessageIter *iter, const char *name, dbus_uint32_t kind,
                         const char *pattern)
{
  DBusMessageIter filter, items, item;
  dbus_message_iter_open_container(iter, DBUS_TYPE_STRUCT, NULL, &filter);
  AppendString(&filter, name);
  dbus_message_iter_open_container(&filter, DBUS_TYPE_ARRAY, "(us)", &items);
  dbus_message_iter_open_container(&items, DBUS_TYPE_STRUCT, NULL, &item);
  dbus_message_iter_append_basic(&item, DBUS_TYPE_UINT32, &kind);
  AppendString(&item, pattern);
  dbus_message_iter_close_container(&items, &item);
  dbus_message_iter_close_container(&filter, &items);
  dbus_message_iter_close_container(iter, &filter);
}

/* What the calling thread found, read by the main thread at the end. */
@interface Caller : NSObject {
@public
  NSString *address;
  NSString *unique;
  NSMutableDictionary *found;
  BOOL done;
}
@end

static DBusMessage *Call(DBusConnection *c, const char *method, const char *title,
                         void (^options)(DBusMessageIter *array))
{
  DBusMessage *message = dbus_message_new_method_call("org.freedesktop.portal.Desktop",
                                                      "/org/freedesktop/portal/desktop",
                                                      "org.freedesktop.portal.FileChooser", method);
  DBusMessageIter iter, array;
  DBusMessage *reply;

  dbus_message_iter_init_append(message, &iter);
  AppendString(&iter, "x11:2a00007");
  AppendString(&iter, title);
  dbus_message_iter_open_container(&iter, DBUS_TYPE_ARRAY, "{sv}", &array);
  options(&array);
  dbus_message_iter_close_container(&iter, &array);
  reply = dbus_connection_send_with_reply_and_block(c, message, 5000, NULL);
  dbus_message_unref(message);
  return reply;
}

static NSString *HandleOf(DBusMessage *reply)
{
  const char *path = NULL;
  DBusMessageIter iter;
  if (reply == NULL || dbus_message_get_type(reply) != DBUS_MESSAGE_TYPE_METHOD_RETURN ||
      !dbus_message_iter_init(reply, &iter) ||
      dbus_message_iter_get_arg_type(&iter) != DBUS_TYPE_OBJECT_PATH) {
    return nil;
  }
  dbus_message_iter_get_basic(&iter, (void *)&path);
  return [NSString stringWithUTF8String:path];
}

/* The Response on handle within seconds: [code, results description], with
 * the uris and choices pulled out; nil when none came. */
static NSDictionary *Response(DBusConnection *c, NSString *handle, NSTimeInterval seconds)
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:seconds];

  while ([limit timeIntervalSinceNow] > 0) {
    DBusMessage *message;
    dbus_connection_read_write(c, 100);
    while ((message = dbus_connection_pop_message(c)) != NULL) {
      DBusMessageIter iter, array, entry, variant, inner, pair;
      NSMutableDictionary *answer = [NSMutableDictionary dictionary];
      dbus_uint32_t code = 99;
      if (dbus_message_get_type(message) != DBUS_MESSAGE_TYPE_SIGNAL ||
          dbus_message_get_path(message) == NULL ||
          strcmp(dbus_message_get_path(message), [handle UTF8String]) != 0 ||
          strcmp(dbus_message_get_member(message), "Response") != 0 ||
          !dbus_message_iter_init(message, &iter)) {
        dbus_message_unref(message);
        continue;
      }
      dbus_message_iter_get_basic(&iter, &code);
      [answer setObject:@(code) forKey:@"code"];
      dbus_message_iter_next(&iter);
      dbus_message_iter_recurse(&iter, &array);
      while (dbus_message_iter_get_arg_type(&array) == DBUS_TYPE_DICT_ENTRY) {
        const char *key = NULL;
        NSMutableArray *values = [NSMutableArray array];
        dbus_message_iter_recurse(&array, &entry);
        dbus_message_iter_get_basic(&entry, (void *)&key);
        dbus_message_iter_next(&entry);
        dbus_message_iter_recurse(&entry, &variant);
        [answer setObject:[NSString stringWithUTF8String:dbus_message_iter_get_signature(&variant)]
                   forKey:[NSString stringWithFormat:@"%s-signature", key]];
        if (dbus_message_iter_get_arg_type(&variant) == DBUS_TYPE_ARRAY) {
          dbus_message_iter_recurse(&variant, &inner);
          while (dbus_message_iter_get_arg_type(&inner) != DBUS_TYPE_INVALID) {
            const char *a = NULL, *b = NULL;
            if (dbus_message_iter_get_arg_type(&inner) == DBUS_TYPE_STRING) {
              dbus_message_iter_get_basic(&inner, (void *)&a);
              [values addObject:[NSString stringWithUTF8String:a]];
            }
            else if (dbus_message_iter_get_arg_type(&inner) == DBUS_TYPE_STRUCT) {
              dbus_message_iter_recurse(&inner, &pair);
              dbus_message_iter_get_basic(&pair, (void *)&a);
              dbus_message_iter_next(&pair);
              dbus_message_iter_get_basic(&pair, (void *)&b);
              [values addObject:[NSString stringWithFormat:@"%s=%s", a, b]];
            }
            dbus_message_iter_next(&inner);
          }
        }
        else if (dbus_message_iter_get_arg_type(&variant) == DBUS_TYPE_STRUCT) {
          const char *a = NULL;
          dbus_message_iter_recurse(&variant, &pair);
          dbus_message_iter_get_basic(&pair, (void *)&a);
          [values addObject:[NSString stringWithUTF8String:a]];
        }
        [answer setObject:values forKey:[NSString stringWithUTF8String:key]];
        dbus_message_iter_next(&array);
      }
      dbus_message_unref(message);
      return answer;
    }
  }
  return nil;
}

@implementation Caller
- (void)run
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  DBusConnection *c = dbus_connection_open_private([address UTF8String], NULL);
  DBusMessage *reply, *message;
  NSString *handle;
  DBusMessageIter iter, variant;

  if (c == NULL || !dbus_bus_register(c, NULL)) {
    done = YES;
    [pool release];
    return;
  }
  unique = [[NSString alloc] initWithUTF8String:dbus_bus_get_unique_name(c)];
  /* As the toolkits listen for their answers. */
  dbus_bus_add_match(c,
                     "type='signal',sender='org.freedesktop.portal.Desktop',"
                     "interface='org.freedesktop.portal.Request',member='Response'",
                     NULL);

  /* The version property. */
  message = dbus_message_new_method_call("org.freedesktop.portal.Desktop",
                                         "/org/freedesktop/portal/desktop",
                                         "org.freedesktop.DBus.Properties", "Get");
  dbus_message_iter_init_append(message, &iter);
  AppendString(&iter, "org.freedesktop.portal.FileChooser");
  AppendString(&iter, "version");
  reply = dbus_connection_send_with_reply_and_block(c, message, 5000, NULL);
  dbus_message_unref(message);
  if (reply != NULL && dbus_message_iter_init(reply, &iter) &&
      dbus_message_iter_get_arg_type(&iter) == DBUS_TYPE_VARIANT) {
    dbus_uint32_t version = 0;
    dbus_message_iter_recurse(&iter, &variant);
    if (dbus_message_iter_get_arg_type(&variant) == DBUS_TYPE_UINT32) {
      dbus_message_iter_get_basic(&variant, &version);
    }
    [found setObject:@(version) forKey:@"version"];
  }
  if (reply != NULL) {
    dbus_message_unref(reply);
  }

  /* OpenFile, chosen. */
  reply = Call(c, "OpenFile", "ok", ^(DBusMessageIter *array) {
    DBusMessageIter entry, v, filters;
    StringOption(array, "handle_token", "t1");
    BoolOption(array, "multiple", TRUE);
    OpenEntry(array, "filters", "a(sa(us))", &entry, &v);
    dbus_message_iter_open_container(&v, DBUS_TYPE_ARRAY, "(sa(us))", &filters);
    AppendFilter(&filters, "Text", 0, "*.txt");
    AppendFilter(&filters, "Images", 1, "image/png");
    dbus_message_iter_close_container(&v, &filters);
    CloseEntry(array, &entry, &v);
    OpenEntry(array, "choices", "a(ssa(ss)s)", &entry, &v);
    {
      DBusMessageIter choices, choice, options, option;
      dbus_message_iter_open_container(&v, DBUS_TYPE_ARRAY, "(ssa(ss)s)", &choices);
      dbus_message_iter_open_container(&choices, DBUS_TYPE_STRUCT, NULL, &choice);
      AppendString(&choice, "enc");
      AppendString(&choice, "Encoding");
      dbus_message_iter_open_container(&choice, DBUS_TYPE_ARRAY, "(ss)", &options);
      dbus_message_iter_open_container(&options, DBUS_TYPE_STRUCT, NULL, &option);
      AppendString(&option, "utf8");
      AppendString(&option, "UTF-8");
      dbus_message_iter_close_container(&options, &option);
      dbus_message_iter_open_container(&options, DBUS_TYPE_STRUCT, NULL, &option);
      AppendString(&option, "latin1");
      AppendString(&option, "Latin-1");
      dbus_message_iter_close_container(&options, &option);
      dbus_message_iter_close_container(&choice, &options);
      AppendString(&choice, "utf8");
      dbus_message_iter_close_container(&choices, &choice);
      dbus_message_iter_close_container(&v, &choices);
    }
    CloseEntry(array, &entry, &v);
  });
  handle = HandleOf(reply);
  if (reply != NULL) {
    dbus_message_unref(reply);
  }
  if (handle != nil) {
    [found setObject:handle forKey:@"openHandle"];
    [found setObject:Response(c, handle, 5) ?: @{} forKey:@"open"];
  }

  /* SaveFile, cancelled. */
  reply = Call(c, "SaveFile", "cancel", ^(DBusMessageIter *array) {
    StringOption(array, "current_name", "new.txt");
    BytesOption(array, "current_folder", "/tmp");
  });
  handle = HandleOf(reply);
  if (reply != NULL) {
    dbus_message_unref(reply);
  }
  if (handle != nil) {
    [found setObject:Response(c, handle, 5) ?: @{} forKey:@"save"];
  }

  /* SaveFiles, chosen: a folder for the named files. */
  reply = Call(c, "SaveFiles", "ok", ^(DBusMessageIter *array) {
    DBusMessageIter entry, v, files;
    OpenEntry(array, "files", "aay", &entry, &v);
    dbus_message_iter_open_container(&v, DBUS_TYPE_ARRAY, "ay", &files);
    AppendBytes(&files, "one.txt");
    AppendBytes(&files, "two.txt");
    dbus_message_iter_close_container(&v, &files);
    CloseEntry(array, &entry, &v);
  });
  handle = HandleOf(reply);
  if (reply != NULL) {
    dbus_message_unref(reply);
  }
  if (handle != nil) {
    [found setObject:Response(c, handle, 5) ?: @{} forKey:@"saveFiles"];
  }

  /* A request the caller closes: no Response. */
  reply = Call(c, "OpenFile", "wait", ^(DBusMessageIter *array) {
    StringOption(array, "handle_token", "t4");
  });
  handle = HandleOf(reply);
  if (reply != NULL) {
    dbus_message_unref(reply);
  }
  if (handle != nil) {
    [NSThread sleepForTimeInterval:0.5];
    message = dbus_message_new_method_call("org.freedesktop.portal.Desktop", [handle UTF8String],
                                           "org.freedesktop.portal.Request", "Close");
    reply = dbus_connection_send_with_reply_and_block(c, message, 5000, NULL);
    dbus_message_unref(message);
    [found setObject:@(reply != NULL &&
                       dbus_message_get_type(reply) == DBUS_MESSAGE_TYPE_METHOD_RETURN)
              forKey:@"closeAnswered"];
    if (reply != NULL) {
      dbus_message_unref(reply);
    }
    [found setObject:@(Response(c, handle, 1) == nil) forKey:@"closedSilently"];
  }

  /* Bad arguments. */
  message = dbus_message_new_method_call("org.freedesktop.portal.Desktop",
                                         "/org/freedesktop/portal/desktop",
                                         "org.freedesktop.portal.FileChooser", "OpenFile");
  dbus_message_iter_init_append(message, &iter);
  AppendString(&iter, "x11:1");
  reply = dbus_connection_send_with_reply_and_block(c, message, 5000, NULL);
  dbus_message_unref(message);
  [found setObject:@(reply == NULL || dbus_message_get_type(reply) == DBUS_MESSAGE_TYPE_ERROR)
            forKey:@"badArgumentsRefused"];
  if (reply != NULL) {
    dbus_message_unref(reply);
  }

  dbus_connection_close(c);
  dbus_connection_unref(c);
  done = YES;
  [pool release];
}
@end

/* ---- the bus ---- */

static NSMutableDictionary *SystemToolEnvironment(void)
{
  NSMutableDictionary *environment =
      [[[[NSProcessInfo processInfo] environment] mutableCopy] autorelease];
  [environment removeObjectForKey:@"LD_LIBRARY_PATH"];
  return environment;
}

/* minibus where it is installed (Gershwin's bus), else the system's. */
static NSTask *StartBus(NSString **address)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *minibus = [[[NSProcessInfo processInfo] environment] objectForKey:@"GW_TEST_MINIBUS"];
  NSString *socket = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gwportal-%d", getpid()]];
  NSTask *bus = [[[NSTask alloc] init] autorelease];
  NSPipe *pipe = [NSPipe pipe];
  NSData *line;

  if (minibus == nil) {
    for (NSString *candidate in
         @[ @"/System/Library/Tools/minibus", @"/usr/local/bin/minibus", @"/usr/bin/minibus" ]) {
      if ([fm isExecutableFileAtPath:candidate]) {
        minibus = candidate;
        break;
      }
    }
  }
  [bus setEnvironment:SystemToolEnvironment()];
  if (minibus != nil) {
    [bus setLaunchPath:minibus];
    [bus setArguments:@[
      [@"--address=unix:path=" stringByAppendingString:socket], @"--nofork", @"--print-address=1"
    ]];
  }
  else if ([fm isExecutableFileAtPath:SystemTool(@"dbus-daemon")]) {
    [bus setLaunchPath:SystemTool(@"dbus-daemon")];
    [bus setArguments:@[ @"--session", @"--nofork", @"--print-address=1" ]];
  }
  else {
    return nil;
  }
  [bus setStandardOutput:pipe];
  [bus launch];
  line = [[pipe fileHandleForReading] availableData];
  *address = [[[[NSString alloc] initWithData:line encoding:NSUTF8StringEncoding] autorelease]
      stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  printf("bus: %s at %s\n", [[bus launchPath] UTF8String], [*address UTF8String]);
  return [*address length] > 0 ? bus : nil;
}

static BOOL NameHasOwner(NSString *address, NSString *name)
{
  DBusConnection *c = dbus_connection_open_private([address UTF8String], NULL);
  BOOL owned;
  if (c == NULL || !dbus_bus_register(c, NULL)) {
    return NO;
  }
  owned = dbus_bus_name_has_owner(c, [name UTF8String], NULL);
  dbus_connection_close(c);
  dbus_connection_unref(c);
  return owned;
}

int main(void)
{
  @autoreleasepool {
    START_SET("URIs (S-PLAT-722)")
    PASS([GWFileURIFromPath(@"/tmp/a b/caf\u00e9#1.txt")
             isEqual:@"file:///tmp/a%20b/caf%C3%A9%231.txt"],
         "a path becomes a file URI with its bytes escaped");
    PASS([GWPathFromFileURI(GWFileURIFromPath(@"/tmp/x y%z"), nil) isEqual:@"/tmp/x y%z"],
         "and reads back as the same path");
    END_SET("URIs (S-PLAT-722)")

    START_SET("calls (S-PLAT-721)")
    NSData *folder = [NSData dataWithBytes:"/tmp\0" length:5];
    NSArray *text = @[ @"Text", @[ @[ @0, @"*.txt" ] ] ];
    NSArray *png = @[ @"PNG", @[ @[ @1, @"image/png" ], @[ @0, @"*.PNG" ] ] ];
    NSArray *other = @[ @"Other", @[ @[ @0, @"*.x" ] ] ];
    NSDictionary *request = GWFilePanelRequestFromPortal(
        @"OpenFile", @"x11:2a00007", @"Pick", @{
          @"multiple" : @YES,
          @"accept_label" : @"Take",
          @"current_folder" : folder,
          @"filters" : @[ text, png ],
          @"current_filter" : other,
          @"choices" : @[
            @[ @"enc", @"Encoding", @[ @[ @"utf8", @"UTF-8" ] ], @"utf8" ],
            @[ @"ro", @"Read only", @[], @"true" ]
          ]
        },
        @"p1");
    PASS([[request objectForKey:@"Mode"] isEqual:@"Open"] &&
             [[request objectForKey:@"AllowsMultiple"] boolValue] &&
             [[request objectForKey:@"Title"] isEqual:@"Pick"] &&
             [[request objectForKey:@"Prompt"] isEqual:@"Take"] &&
             [[request objectForKey:@"Folder"] isEqual:@"/tmp"],
         "OpenFile: mode, multiple, title, accept label, folder");
    PASS([[request objectForKey:@"ParentWindow"] unsignedLongValue] == 0x2a00007,
         "x11:<hex> names the parent window");
    PASS(([[request objectForKey:@"Filters"]
             isEqual:(@[
               @{@"Name" : @"Text",
                 @"Patterns" : @[ @"*.txt" ],
                 @"MIMETypes" : @[]},
               @{@"Name" : @"PNG",
                 @"Patterns" : @[ @"*.PNG" ],
                 @"MIMETypes" : @[ @"image/png" ]},
               @{@"Name" : @"Other",
                 @"Patterns" : @[ @"*.x" ],
                 @"MIMETypes" : @[]}
             ])]) &&
             [[request objectForKey:@"CurrentFilter"] intValue] == 2,
         "filters by glob and MIME type, a current filter not in the list added to it");
    PASS(([[request objectForKey:@"Choices"]
             isEqual:(@[
               @{
                 @"ID" : @"enc",
                 @"Label" : @"Encoding",
                 @"Options" : @[ @{ @"ID" : @"utf8", @"Label" : @"UTF-8" } ],
                 @"Default" : @"utf8"
               },
               @{ @"ID" : @"ro", @"Label" : @"Read only", @"Default" : @"true" }
             ])]),
         "choices, a checkbox where there are no options");
    request = GWFilePanelRequestFromPortal(
        @"OpenFile", @"wayland:x", @"",
        @{@"directory" : @YES}, @"p2");
    PASS([[request objectForKey:@"Mode"] isEqual:@"ChooseFolder"] &&
             [request objectForKey:@"ParentWindow"] == nil &&
             [request objectForKey:@"Title"] == nil,
         "directory chooses folders; another window system has no parent here");
    request = GWFilePanelRequestFromPortal(@"SaveFile", @"", @"Save", @{
      @"current_name" : @"n.txt",
      @"current_file" : [NSData dataWithBytes:"/tmp/o.txt\0" length:11]
    },
                                           @"p3");
    PASS([[request objectForKey:@"Mode"] isEqual:@"Save"] &&
             [[request objectForKey:@"Name"] isEqual:@"n.txt"] &&
             [[request objectForKey:@"File"] isEqual:@"/tmp/o.txt"],
         "SaveFile: the proposed name and the file to replace");
    PASS([[GWFilePanelRequestFromPortal(@"SaveFiles", @"", @"", @{}, @"p4") objectForKey:@"Mode"]
             isEqual:@"ChooseFolder"] &&
             GWFilePanelRequestFromPortal(@"Print", @"", @"", @{}, @"p5") == nil,
         "SaveFiles chooses a folder; other methods are none of this");
    END_SET("calls (S-PLAT-721)")

    START_SET("responses (S-PLAT-722)")
    unsigned code = 9;
    NSDictionary *options = @{
      @"filters" : @[ @[ @"Text", @[ @[ @0, @"*.txt" ] ] ] ],
      @"current_filter" : @[ @"Other", @[ @[ @0, @"*.x" ] ] ],
      @"files" :
          @[ [NSData dataWithBytes:"a.txt\0" length:6], [NSData dataWithBytes:"../b\0" length:5] ]
    };
    NSDictionary *request = @{@"Choices" : @[ @{ @"ID" : @"enc" }, @{ @"ID" : @"ro" } ]};
    NSDictionary *results = GWPortalResultsFromReply(
        @{
          @"Result" : @"OK",
          @"Paths" : @[ @"/tmp/a b" ],
          @"CurrentFilter" : @1,
          @"Choices" : @{ @"ro" : @"false", @"enc" : @"utf8" }
        },
        @"OpenFile", options, request, &code);
    PASS(code == 0 && [[results objectForKey:@"uris"] isEqual:@[ @"file:///tmp/a%20b" ]],
         "a choice answers 0 with the URIs");
    PASS(([[results objectForKey:@"choices"]
             isEqual:(@[ @[ @"enc", @"utf8" ], @[ @"ro", @"false" ] ])]),
         "the choices in the order of the call");
    PASS(([[results objectForKey:@"current_filter"] isEqual:(@[ @"Other", @[ @[ @0, @"*.x" ] ] ])]),
         "the current filter in the portal's own shape");
    results = GWPortalResultsFromReply(
        @{@"Result" : @"OK",
          @"Paths" : @[ @"/srv" ]},
        @"SaveFiles", options, @{}, &code);
    PASS(code == 0 && [[results objectForKey:@"uris"] isEqual:@[ @"file:///srv/a.txt" ]],
         "SaveFiles: the named files in the folder, a name with a slash dropped");
    results =
        GWPortalResultsFromReply(@{ @"Result" : @"Cancel" }, @"OpenFile", options, @{}, &code);
    PASS(code == 1 && [results isEqual:@{
           @"uris" : @[]
         }],
         "a cancel answers 1 with no URIs, but with the list a caller reads");
    END_SET("responses (S-PLAT-722)")

    START_SET("the service on the bus (S-PLAT-720 to S-PLAT-725)")
    NSString *address = nil;
    NSTask *bus = StartBus(&address);
    Presenter *presenter = [[[Presenter alloc] init] autorelease];
    GWFileChooserPortal *portal =
        [[[GWFileChooserPortal alloc] initWithPresenter:presenter] autorelease];
    GWFileChooserPortal *second =
        [[[GWFileChooserPortal alloc] initWithPresenter:presenter] autorelease];
    Caller *caller = [[[Caller alloc] init] autorelease];

    if (bus == nil) {
      SKIP("no bus daemon to test with")
    }
    PASS([portal registerAtAddress:address], "the portal registers its name");
    PASS(![second registerAtAddress:address],
         "a second portal finds the name taken and leaves it to its owner");
    caller->address = address;
    caller->found = [NSMutableDictionary dictionary];
    [NSThread detachNewThreadSelector:@selector(run) toTarget:caller withObject:nil];
    RunUntil(40, ^BOOL {
      return caller->done;
    });
    PASS(caller->done, "the calling program is answered throughout");
    NSDictionary *found = caller->found;
    NSDictionary *open = [found objectForKey:@"open"];
    PASS([[found objectForKey:@"version"] intValue] == 4, "the FileChooser version is 4");
    NSString *expected =
        [NSString stringWithFormat:@"/org/freedesktop/portal/desktop/request/%@/t1",
                                   [[caller->unique substringFromIndex:1]
                                       stringByReplacingOccurrencesOfString:@"."
                                                                 withString:@"_"]];
    PASS([[found objectForKey:@"openHandle"] isEqual:expected],
         "the handle is the path the caller predicts from its name and token");
    PASS([[open objectForKey:@"code"] intValue] == 0 &&
             ([[open objectForKey:@"uris"]
                 isEqual:(@[ @"file:///tmp/a%20b.txt", @"file:///tmp/c.txt" ])]) &&
             [[open objectForKey:@"uris-signature"] isEqual:@"as"],
         "OpenFile answers 0 and the URIs in the Response");
    PASS([[open objectForKey:@"choices"] isEqual:@[ @"enc=latin1" ]] &&
             [[open objectForKey:@"choices-signature"] isEqual:@"a(ss)"] &&
             [[open objectForKey:@"current_filter"] isEqual:@[ @"Images" ]] &&
             [[open objectForKey:@"current_filter-signature"] isEqual:@"(sa(us))"],
         "with the choices and the current filter, typed as the interface says");
    {
      NSDictionary *shown = [[presenter shown] firstObject];
      PASS([[shown objectForKey:@"Mode"] isEqual:@"Open"] &&
               [[shown objectForKey:@"AllowsMultiple"] boolValue] &&
               [[[shown objectForKey:@"Filters"] valueForKey:@"Name"]
                   isEqual:(@[ @"Text", @"Images" ])] &&
               [[shown objectForKey:@"ParentWindow"] unsignedLongValue] == 0x2a00007,
           "the presenter gets the panel request of the call");
    }
    PASS([[[found objectForKey:@"save"] objectForKey:@"code"] intValue] == 1 &&
             [[[found objectForKey:@"save"] objectForKey:@"uris"] isEqual:@[]] &&
             [[[found objectForKey:@"save"] objectForKey:@"uris-signature"] isEqual:@"as"],
         "a cancelled SaveFile answers 1 with an empty URI list");
    PASS([[[found objectForKey:@"saveFiles"] objectForKey:@"uris"]
             isEqual:(@[ @"file:///tmp/out%20dir/one.txt", @"file:///tmp/out%20dir/two.txt" ])],
         "SaveFiles answers the files in the chosen folder");
    PASS([[found objectForKey:@"closeAnswered"] boolValue] &&
             [[found objectForKey:@"closedSilently"] boolValue] &&
             [[presenter dismissed] count] == 1,
         "Close of a request closes its panel and no Response follows");
    PASS([[found objectForKey:@"badArgumentsRefused"] boolValue],
         "a call without its arguments gets an error");
    [portal unregister];
    PASS(!NameHasOwner(address, GWPortalBusName), "the name is given up on unregister");
    [bus terminate];
    [bus waitUntilExit];
    END_SET("the service on the bus (S-PLAT-720 to S-PLAT-725)")
  }
  return 0;
}
