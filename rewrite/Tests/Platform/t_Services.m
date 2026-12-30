/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The FileManager1 URIs and calls, the launcher entry signal and the
 * Distributed Objects registrations (S-PLAT-701 to S-PLAT-707).  The bus
 * tests run a private session bus and call it with dbus-send, or the bus
 * library where dbus-send cannot express an argument. */

#import "GWServices.h"
#import "Testing.h"
#import <AppKit/NSApplication.h>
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

@interface Recorder : NSObject <GWFileManagerDelegate>
@property (nonatomic, retain) NSMutableArray *calls;
@end

@implementation Recorder
- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _calls = [[NSMutableArray alloc] init];
  }
  return self;
}
- (void)showFolders:(NSArray *)paths
{
  [_calls addObject:@[ @"folders", paths ]];
}
- (void)showItems:(NSDictionary *)itemsByParent
{
  [_calls addObject:@[ @"items", itemsByParent ]];
}
- (void)showItemProperties:(NSArray *)paths
{
  [_calls addObject:@[ @"properties", paths ]];
}
- (void)launcherEntry:(NSString *)uri didUpdate:(NSDictionary *)properties
{
  [_calls addObject:@[ @"launcher", uri, properties ]];
}
- (NSString *)ping
{
  return @"pong";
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

/* The environment for the system's bus tools. They need the system's
 * libdbus; where libminibus stands in for it in the GNUstep library path,
 * dbus-daemon cannot start, so they run without that path. */
static NSMutableDictionary *SystemToolEnvironment(void)
{
  NSMutableDictionary *environment =
      [[[[NSProcessInfo processInfo] environment] mutableCopy] autorelease];

  [environment removeObjectForKey:@"LD_LIBRARY_PATH"];
  return environment;
}

/* Runs a bus tool against address while serving the run loop; answers
 * its output, and its status through status. */
static NSString *Call(NSString *address, NSString *tool, NSArray *arguments, int *status)
{
  NSTask *task = [[[NSTask alloc] init] autorelease];
  NSPipe *pipe = [NSPipe pipe];
  NSMutableDictionary *environment = SystemToolEnvironment();
  NSData *data;

  [environment setObject:address forKey:@"DBUS_SESSION_BUS_ADDRESS"];
  [task setEnvironment:environment];
  [task setLaunchPath:tool];
  [task setArguments:arguments];
  [task setStandardOutput:pipe];
  [task setStandardError:pipe];
  [task launch];
  RunUntil(5, ^BOOL {
    return ![task isRunning];
  });
  data = [[pipe fileHandleForReading] readDataToEndOfFile];
  [task waitUntilExit];
  if (status != NULL) {
    *status = [task terminationStatus];
  }
  return [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease];
}

/* One a{sv} entry of a launcher entry update. */
static void AppendProperty(DBusMessageIter *array, const char *key, int type, const char *signature,
                           const void *value)
{
  DBusMessageIter entry, variant;

  dbus_message_iter_open_container(array, DBUS_TYPE_DICT_ENTRY, NULL, &entry);
  dbus_message_iter_append_basic(&entry, DBUS_TYPE_STRING, &key);
  dbus_message_iter_open_container(&entry, DBUS_TYPE_VARIANT, signature, &variant);
  dbus_message_iter_append_basic(&variant, type, value);
  dbus_message_iter_close_container(&entry, &variant);
  dbus_message_iter_close_container(array, &entry);
}

/* Sends the launcher entry signal with the bus library itself: dbus-send
 * cannot build its a{sv} argument. */
static BOOL EmitLauncherEntry(NSString *address)
{
  DBusConnection *connection = dbus_connection_open_private([address UTF8String], NULL);
  DBusMessage *message;
  DBusMessageIter arguments, array;
  const char *uri = "application://textedit.desktop";
  dbus_int64_t count = 5;
  dbus_bool_t visible = TRUE;
  double progress = 0.25;
  BOOL sent;

  if (connection == NULL) {
    return NO;
  }
  if (!dbus_bus_register(connection, NULL)) {
    dbus_connection_close(connection);
    dbus_connection_unref(connection);
    return NO;
  }
  message = dbus_message_new_signal("/com/canonical/unity/launcherentry/1",
                                    "com.canonical.Unity.LauncherEntry", "Update");
  dbus_message_iter_init_append(message, &arguments);
  dbus_message_iter_append_basic(&arguments, DBUS_TYPE_STRING, &uri);
  dbus_message_iter_open_container(&arguments, DBUS_TYPE_ARRAY, "{sv}", &array);
  AppendProperty(&array, "count", DBUS_TYPE_INT64, "x", &count);
  AppendProperty(&array, "count-visible", DBUS_TYPE_BOOLEAN, "b", &visible);
  AppendProperty(&array, "progress", DBUS_TYPE_DOUBLE, "d", &progress);
  dbus_message_iter_close_container(&arguments, &array);
  sent = dbus_connection_send(connection, message, NULL);
  dbus_connection_flush(connection);
  dbus_message_unref(message);
  dbus_connection_close(connection);
  dbus_connection_unref(connection);
  return sent;
}

static NSTask *bus;

/* A private session bus; its address, or nil. */
static NSString *StartBus(void)
{
  NSPipe *pipe = [NSPipe pipe];
  NSData *line;
  NSString *address;

  if (![[NSFileManager defaultManager] isExecutableFileAtPath:SystemTool(@"dbus-daemon")]) {
    return nil;
  }
  bus = [[NSTask alloc] init];
  [bus setEnvironment:SystemToolEnvironment()];
  [bus setLaunchPath:SystemTool(@"dbus-daemon")];
  [bus setArguments:@[ @"--session", @"--nofork", @"--print-address=1" ]];
  [bus setStandardOutput:pipe];
  [bus launch];
  line = [[pipe fileHandleForReading] availableData];
  address = [[[NSString alloc] initWithData:line encoding:NSUTF8StringEncoding] autorelease];
  address =
      [address stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  return [address length] > 0 ? address : nil;
}

int main(void)
{
  @autoreleasepool {
    NSString *folder = [NSTemporaryDirectory()
        stringByAppendingPathComponent:[@"gwplat-"
                                           stringByAppendingString:[[NSProcessInfo processInfo]
                                                                       globallyUniqueString]]];
    NSString *file = [folder stringByAppendingPathComponent:@"a b.txt"];
    Recorder *recorder = [[Recorder alloc] init];

    [[NSFileManager defaultManager] createDirectoryAtPath:folder
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:NULL];
    [@"x" writeToFile:file atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    folder = [folder stringByStandardizingPath];
    file = [folder stringByAppendingPathComponent:@"a b.txt"];

    START_SET("URIs (S-PLAT-701)")
    PASS([GWPathFromFileURI(@"file:///tmp/a%20b", nil) isEqual:@"/tmp/a b"],
         "file:///path, percent-decoded");
    PASS([GWPathFromFileURI(@"file://localhost/tmp", nil) isEqual:@"/tmp"] &&
             [GWPathFromFileURI(@"file://LocalHost/tmp", nil) isEqual:@"/tmp"],
         "file://localhost/path");
    PASS([GWPathFromFileURI(@"file://myhost/tmp", @"myhost") isEqual:@"/tmp"],
         "file://host/path with this machine's name");
    PASS(GWPathFromFileURI(@"file://elsewhere/tmp", @"myhost") == nil, "another host is ignored");
    PASS([GWPathFromFileURI(@"file:/tmp/x", nil) isEqual:@"/tmp/x"], "the older file:/path");
    PASS([GWPathFromFileURI(@"/tmp/y", nil) isEqual:@"/tmp/y"], "a bare absolute path");
    PASS(GWPathFromFileURI(@"http://x/y", nil) == nil && GWPathFromFileURI(@"tmp/y", nil) == nil,
         "anything else is no path");
    PASS([GWPathFromFileURI(@"file:///tmp/caf%C3%A9", nil) isEqual:@"/tmp/café"],
         "escapes are bytes, read as UTF-8");
    PASS(GWPathFromFileURI(@"file:///tmp/caf%E9", nil) != nil,
         "a name that is not UTF-8 is read in the C encoding");
    /* S-SHELL-160: the text the Open in Workspace service is handed. */
    PASS(([GWPathsFromServiceText(@"  /tmp/a b\n", nil) isEqual:@[ @"/tmp/a b" ]]),
         "a selected path is taken without the blanks around it");
    PASS(([GWPathsFromServiceText(@"/tmp/x\r\nfile:///tmp/y%20z\n\n/tmp/x", nil)
             isEqual:(@[ @"/tmp/x", @"/tmp/y z" ])]),
         "one path or file URL a line, each once");
    PASS(([GWPathsFromServiceText(@"~", nil) isEqual:@[ NSHomeDirectory() ]]),
         "a path from the home folder is expanded");
    PASS([GWPathsFromServiceText(@"tmp/x\nhttp://host/x\n", nil) count] == 0 &&
             [GWPathsFromServiceText(nil, nil) count] == 0,
         "relative paths, other links and no text name nothing");
    PASS(([[GWItemsByParent(@[ @"/a/x", @"/b/y", @"/a/z" ]) objectForKey:@"/a"]
             isEqual:@[ @"/a/x", @"/a/z" ]]),
         "items are grouped by parent folder in the order given");
    PASS(([[GWFileManagerService
             existingPathsForURIs:@[ @"file:///nonexistent-gw", folder, file, @42 ]
                  directoriesOnly:YES] isEqual:@[ folder ]]),
         "missing items are skipped, and only directories for ShowFolders");
    PASS(([[GWFileManagerService existingPathsForURIs:@[ folder, file ]
                                      directoriesOnly:NO] isEqual:(@[ folder, file ])]),
         "any existing item otherwise");
    END_SET("URIs (S-PLAT-701)")

    START_SET("Distributed Objects (S-PLAT-704, S-PLAT-707)")
    {
      NSString *name = [NSString stringWithFormat:@"GWPlatformTest%d", getpid()];
      NSConnection *vended;
      PASS([GWServices vendTestObject:recorder name:name arguments:@[ @"Workspace" ]] == nil,
           "the test protocol is not vended without -d");
      vended = [GWServices vendTestObject:recorder name:name arguments:@[ @"Workspace", @"-d" ]];
      PASS(vended != nil, "and is with it");
      PASS([[vended requestModes] containsObject:NSModalPanelRunLoopMode],
           "the connection is served while a modal panel runs");
      PASS([GWServices vendObject:recorder name:name] == nil, "a name is vended once");
      [vended invalidate];
    }
    END_SET("Distributed Objects (S-PLAT-704, S-PLAT-707)")

    START_SET("the bus service (S-PLAT-701 to S-PLAT-703, S-PLAT-706)")
    {
      NSString *address = StartBus();
      GWFileManagerService *service =
          [[[GWFileManagerService alloc] initWithDelegate:recorder] autorelease];
      NSString *output;
      int status = -1;

      if (address == nil) {
        PASS(NO, "a private session bus starts");
      }
      else if (![service registerAtAddress:address]) {
        PASS(NO, "the service registers (built without the bus library?)");
      }
      else {
        NSArray *call = @[
          @"--session", @"--print-reply", @"--reply-timeout=4000",
          @"--dest=org.freedesktop.FileManager1", @"/org/freedesktop/FileManager1"
        ];
        NSString *uri =
            [@"file://" stringByAppendingString:
                            [file stringByAddingPercentEscapesUsingEncoding:NSUTF8StringEncoding]];

        PASS(YES, "the service registers its name on the bus");
        [[recorder calls] removeAllObjects];
        output =
            Call(address, SystemTool(@"dbus-send"), [call arrayByAddingObjectsFromArray:@[
                   @"org.freedesktop.FileManager1.ShowFolders",
                   [NSString stringWithFormat:@"array:string:file://%@,/nonexistent-gw", folder],
                   @"string:startup-id"
                 ]],
                 &status);
        PASS(status == 0 && [output rangeOfString:@"method return"].location != NSNotFound,
             "ShowFolders is answered with an empty success");
        RunUntil(2, ^BOOL {
          return [[recorder calls] count] > 0;
        });
        PASS(([[[recorder calls] lastObject] isEqual:(@[ @"folders", @[ folder ] ])]),
             "after the reply, the existing directories are shown");

        [[recorder calls] removeAllObjects];
        Call(address, SystemTool(@"dbus-send"), [call arrayByAddingObjectsFromArray:@[
               @"org.freedesktop.FileManager1.ShowItems",
               [@"array:string:" stringByAppendingString:uri], @"string:"
             ]],
             &status);
        RunUntil(2, ^BOOL {
          return [[recorder calls] count] > 0;
        });
        PASS(status == 0 &&
                 ([[[recorder calls] lastObject] isEqual:(@[ @"items",
                                                             @{folder : @[ file ]} ])]),
             "ShowItems groups the items by their folder");

        [[recorder calls] removeAllObjects];
        Call(address, SystemTool(@"dbus-send"), [call arrayByAddingObjectsFromArray:@[
               @"org.freedesktop.FileManager1.ShowItemProperties",
               [@"array:string:" stringByAppendingString:file], @"string:"
             ]],
             &status);
        RunUntil(2, ^BOOL {
          return [[recorder calls] count] > 0;
        });
        PASS(status == 0 &&
                 ([[[recorder calls] lastObject] isEqual:(@[ @"properties", @[ file ] ])]),
             "ShowItemProperties opens the Info of existing items");

        output = Call(address, SystemTool(@"dbus-send"), [call arrayByAddingObjectsFromArray:@[
                        @"org.freedesktop.FileManager1.ShowFolders", @"string:wrong"
                      ]],
                      &status);
        PASS(status != 0 &&
                 [output rangeOfString:@"org.freedesktop.DBus.Error.InvalidArgs"].location !=
                     NSNotFound,
             "wrong arguments get the standard invalid-arguments error");
        output = Call(address, SystemTool(@"dbus-send"), [call arrayByAddingObjectsFromArray:@[
                        @"org.freedesktop.FileManager1.Frobnicate", @"string:x"
                      ]],
                      &status);
        PASS(status != 0 &&
                 [output rangeOfString:@"org.freedesktop.DBus.Error.UnknownMethod"].location !=
                     NSNotFound,
             "an unknown method gets the standard unknown-method error");

        [[recorder calls] removeAllObjects];
        PASS(EmitLauncherEntry(address), "a launcher entry update is sent");
        RunUntil(2, ^BOOL {
          return [[recorder calls] count] > 0;
        });
        {
          NSArray *update = [[recorder calls] lastObject];
          NSDictionary *properties = [update lastObject];
          PASS([[update objectAtIndex:1] isEqual:@"application://textedit.desktop"] &&
                   [[properties objectForKey:@"count"] intValue] == 5 &&
                   [[properties objectForKey:@"count-visible"] boolValue] &&
                   [[properties objectForKey:@"progress"] doubleValue] == 0.25,
               "a launcher entry update reaches the delegate with its properties");
        }
        {
          /* The earlier Workspace still running holds the name. */
          GWFileManagerService *second =
              [[[GWFileManagerService alloc] initWithDelegate:recorder] autorelease];
          PASS(![second registerAtAddress:address],
               "a second service finds the name taken, does not register and goes on");
        }
        [service unregister];
      }
      if (bus != nil) {
        [bus terminate];
        [bus waitUntilExit];
        [bus release];
      }
    }
    END_SET("the bus service (S-PLAT-701 to S-PLAT-703, S-PLAT-706)")

    [[NSFileManager defaultManager] removeItemAtPath:folder error:NULL];
    [recorder release];
  }
  return 0;
}
