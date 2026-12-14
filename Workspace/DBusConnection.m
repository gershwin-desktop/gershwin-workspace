/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */


#import "DBusConnection.h"
#import <dbus/dbus.h>
#import <sys/select.h>
#import <unistd.h>

// Use typedef to avoid naming conflicts
typedef struct DBusConnection DBusConnectionStruct;

// C callback for libdbus message filter
static DBusHandlerResult dbusMessageFilterHandler(DBusConnection *connection,
                                                   DBusMessage *message,
                                                   void *user_data)
{
    @autoreleasepool {
        GNUDBusConnection *self = (__bridge GNUDBusConnection *)user_data;
        if (self) {
            int msgType = dbus_message_get_type(message);
            
            // Only handle method calls
            if (msgType == DBUS_MESSAGE_TYPE_METHOD_CALL) {
                const char *path = dbus_message_get_path(message);
                const char *interface = dbus_message_get_interface(message);
                const char *member = dbus_message_get_member(message);
                NSDebugLog(@"DBusConnection: Filter handler invoked for %s.%s on %s", 
                      interface ? interface : "(null)", 
                      member ? member : "(null)", 
                      path ? path : "(null)");
                
                // Check if we have a handler for this path/interface
                if (path && interface) {
                    NSString *pathStr = [NSString stringWithUTF8String:path];
                    NSString *interfaceStr = [NSString stringWithUTF8String:interface];
                    NSString *key = [NSString stringWithFormat:@"%@:%@", pathStr, interfaceStr];
                    
                    id handler = [self.messageHandlers objectForKey:key];
                    if (handler) {
                        [self handleIncomingMessage:message];
                        return DBUS_HANDLER_RESULT_HANDLED;
                    }
                }
            }
        }
    }
    return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
}

// C callback for libdbus object path message handler (not currently used)
static DBusHandlerResult dbusObjectPathMessageHandler(DBusConnection *connection,
                                                       DBusMessage *message,
                                                       void *user_data)
{
    @autoreleasepool {
        GNUDBusConnection *self = (__bridge GNUDBusConnection *)user_data;
        if (self) {
            
            [self handleIncomingMessage:message];
            // Return HANDLED to prevent the default handler from sending UnknownObject error
            return DBUS_HANDLER_RESULT_HANDLED;
        }
    }
    return DBUS_HANDLER_RESULT_NOT_YET_HANDLED;
}

@implementation GNUDBusConnection

+ (GNUDBusConnection *)sessionBus
{
    static GNUDBusConnection *sharedSessionBus = nil;
    @synchronized(self) {
        if (!sharedSessionBus) {
            sharedSessionBus = [[GNUDBusConnection alloc] init];
            [sharedSessionBus connect];
        }
    }
    return sharedSessionBus;
}

- (id)init
{
    self = [super init];
    if (self) {
        self.connection = NULL;
        self.connected = NO;
        self.messageHandlers = [[NSMutableDictionary alloc] init];
    }
    return self;
}

- (BOOL)connect
{
    DBusError error;
    dbus_error_init(&error);
    
    // Initialize threads for libdbus to be safe when multiple threads access the same connection
    dbus_threads_init_default();
    
    self.connection = dbus_bus_get(DBUS_BUS_SESSION, &error);
    if (dbus_error_is_set(&error)) {
        dbus_error_free(&error);
        return NO;
    }
    
    if (!self.connection) {
        return NO;
    }
    
    // Add a message filter to intercept incoming method calls
    if (!dbus_connection_add_filter((DBusConnectionStruct *)self.connection,
                                    dbusMessageFilterHandler,
                                    (__bridge void *)self,
                                    NULL)) {
        dbus_connection_unref((DBusConnectionStruct *)self.connection);
        self.connection = NULL;
        return NO;
    }
    
    
    self.connected = YES;
    // NSLog(@"DBusConnection: Successfully connected to session bus");
    return YES;
}

- (void)disconnect
{
    if (self.messageHandle != nil) {
        [[NSNotificationCenter defaultCenter] removeObserver:self
                                                        name:NSFileHandleDataAvailableNotification
                                                      object:self.messageHandle];
        self.messageHandle = nil;
    }
    if (self.connection) {
        dbus_connection_unref((DBusConnectionStruct *)self.connection);
        self.connection = NULL;
    }
    self.connected = NO;
}

- (BOOL)isConnected
{
    return self.connected;
}

- (BOOL)registerService:(NSString *)serviceName
{
    if (!self.connected || !self.connection) {
        return NO;
    }
    
    DBusError error;
    dbus_error_init(&error);
    
    int result = dbus_bus_request_name((DBusConnectionStruct *)self.connection, 
                                      [serviceName UTF8String],
                                      DBUS_NAME_FLAG_REPLACE_EXISTING | DBUS_NAME_FLAG_ALLOW_REPLACEMENT,
                                      &error);
    
    if (dbus_error_is_set(&error)) {
        dbus_error_free(&error);
        return NO;
    }
    
    if (result != DBUS_REQUEST_NAME_REPLY_PRIMARY_OWNER && 
        result != DBUS_REQUEST_NAME_REPLY_ALREADY_OWNER) {
        
        return NO;
    }
    
    if (result == DBUS_REQUEST_NAME_REPLY_ALREADY_OWNER) {
        // NSLog(@"DBusConnection: Already owner of service: %@", serviceName);
    } else {
        // NSLog(@"DBusConnection: Successfully registered service: %@", serviceName);
    }
    return YES;
}

- (BOOL)registerObjectPath:(NSString *)objectPath 
                 interface:(NSString *)interfaceName 
                   handler:(id)handler
{
    if (!self.connected || !self.connection) {
        return NO;
    }
    
    // Store the handler for this object path
    NSString *key = [NSString stringWithFormat:@"%@:%@", objectPath, interfaceName];
    [self.messageHandlers setObject:handler forKey:key];
    
    // Register with libdbus so it knows to route messages to us
    // We use a C callback function that will call our handleIncomingMessage
    DBusObjectPathVTable vtable = {
        .unregister_function = NULL,
        .message_function = dbusObjectPathMessageHandler
    };
    
    DBusError error;
    dbus_error_init(&error);
    
    if (!dbus_connection_try_register_object_path((DBusConnectionStruct *)self.connection,
                                                   [objectPath UTF8String],
                                                   &vtable,
                                                   (__bridge void *)self,
                                                   &error)) {
        if (dbus_error_is_set(&error)) {
            dbus_error_free(&error);
        }
        return NO;
    }
    
    return YES;
}

- (void)processMessages
{
    if (!self.connected || !self.connection) {
        return;
    }
    
    @try {
        // Process pending messages with timeout
        dbus_connection_read_write_dispatch((DBusConnectionStruct *)self.connection, 0);
        
        // Check for incoming messages
        DBusMessage *message;
        while ((message = dbus_connection_pop_message((DBusConnectionStruct *)self.connection)) != NULL) {
            // Recheck connection validity in case it closed during processing
            if (!self.connected || !self.connection) {
                dbus_message_unref(message);
                break;
            }
            [self handleIncomingMessage:message];
            dbus_message_unref(message);
        }
        /* The replies are only queued: with nothing polling, they would
         * otherwise wait for the next message to arrive. */
        if (self.connected && self.connection) {
            dbus_connection_flush((DBusConnectionStruct *)self.connection);
        }
    }
    @catch (NSException *exception) {
    }
}

- (void)watchForMessages
{
    int fd;

    if (self.messageHandle != nil) {
        return;
    }
    fd = [self getFileDescriptor];
    if (fd < 0) {
        return;
    }
    self.messageHandle = [[[NSFileHandle alloc] initWithFileDescriptor:fd
                                                         closeOnDealloc:NO] autorelease];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(messagesDidArrive:)
                                                 name:NSFileHandleDataAvailableNotification
                                               object:self.messageHandle];
    [self.messageHandle waitForDataInBackgroundAndNotify];
    /* What arrived before the watch began. */
    [self processMessages];
}

- (void)messagesDidArrive:(NSNotification *)notification
{
    [self processMessages];
    if (self.connected) {
        [self.messageHandle waitForDataInBackgroundAndNotify];
    }
}

- (void *)rawConnection
{
    return (void *)self.connection;
}

- (int)getFileDescriptor
{
    if (!self.connected || !self.connection) {
        return -1;
    }
    
    @try {
        // Get the Unix file descriptor from the DBus connection
        int fd = -1;
        if (dbus_connection_get_unix_fd((DBusConnectionStruct *)self.connection, &fd)) {
            // NSLog(@"DBusConnection: Got file descriptor: %d", fd);
            // Validate file descriptor
            if (fd < 0) {
                return -1;
            }
            return fd;
        } else {
            return -1;
        }
    } @catch (NSException *exception) {
        return -1;
    }
}

- (void)handleIncomingMessage:(DBusMessage*)message
{
    if (!message) return;
    
    const char *path = dbus_message_get_path(message);
    const char *interface = dbus_message_get_interface(message);
    const char *method = dbus_message_get_member(message);
    
    if (!path || !interface || !method) {
        return;
    }
    
    NSString *pathStr = [NSString stringWithUTF8String:path];
    NSString *interfaceStr = [NSString stringWithUTF8String:interface];
    NSString *methodStr = [NSString stringWithUTF8String:method];
    
    // NSLog(@"DBusConnection: Received method call: %@.%@ on %@", interfaceStr, methodStr, pathStr);
    
    // Handle introspection requests
    if ([interfaceStr isEqualToString:@"org.freedesktop.DBus.Introspectable"] && 
        [methodStr isEqualToString:@"Introspect"]) {
        [self handleIntrospectRequest:message];
        return;
    }
    
    // Handle Peer interface requests
    if ([interfaceStr isEqualToString:@"org.freedesktop.DBus.Peer"]) {
        if ([methodStr isEqualToString:@"Ping"]) {
            DBusMessage *reply = dbus_message_new_method_return(message);
            if (reply) {
                dbus_connection_send((DBusConnectionStruct *)self.connection, reply, NULL);
                dbus_message_unref(reply);
            }
            return;
        } else if ([methodStr isEqualToString:@"GetMachineId"]) {
            char *uuid = dbus_get_local_machine_id();
            if (uuid) {
                DBusMessage *reply = dbus_message_new_method_return(message);
                if (reply) {
                    dbus_message_append_args(reply, DBUS_TYPE_STRING, &uuid, DBUS_TYPE_INVALID);
                    dbus_connection_send((DBusConnectionStruct *)self.connection, reply, NULL);
                    dbus_message_unref(reply);
                }
                dbus_free(uuid);
            }
            return;
        }
    }
    
    // Find and call the appropriate handler
    NSString *key = [NSString stringWithFormat:@"%@:%@", pathStr, interfaceStr];
    id handler = [self.messageHandlers objectForKey:key];
    
    if (handler && [handler respondsToSelector:@selector(handleDBusMethodCall:)]) {
        NSDictionary *callInfo = @{
            @"message": [NSValue valueWithPointer:message],
            @"path": pathStr,
            @"interface": interfaceStr,
            @"method": methodStr
        };
        [handler performSelector:@selector(handleDBusMethodCall:) withObject:callInfo];
    } else {
        // Only log unhandled methods for debugging rare cases
        if (![interfaceStr isEqualToString:@"org.freedesktop.DBus.Properties"]) {
            // NSLog(@"DBusConnection: No handler found for %@.%@ on %@", interfaceStr, methodStr, pathStr);
        }
    }
}

- (void)handleIntrospectRequest:(DBusMessage*)message
{
    const char *path = dbus_message_get_path(message);
    NSString *pathStr = [NSString stringWithUTF8String:path];
    
    NSString *introspectionXML = [self getIntrospectionXMLForPath:pathStr];
    
    DBusMessage *reply = dbus_message_new_method_return(message);
    if (reply) {
        const char *xmlStr = [introspectionXML UTF8String];
        dbus_message_append_args(reply, DBUS_TYPE_STRING, &xmlStr, DBUS_TYPE_INVALID);
        
        dbus_connection_send((DBusConnectionStruct *)self.connection, reply, NULL);
        dbus_message_unref(reply);
        
        // NSLog(@"DBusConnection: Sent introspection XML for path %s", path);
    }
}

- (NSString *)getIntrospectionXMLForPath:(NSString *)path
{
    if ([path isEqualToString:@"/com/canonical/AppMenu/Registrar"]) {
        return @"<!DOCTYPE node PUBLIC \"-//freedesktop//DTD D-BUS Object Introspection 1.0//EN\"\n"
               @"\"http://www.freedesktop.org/standards/dbus/1.0/introspect.dtd\">\n"
               @"<node>\n"
               @"  <interface name=\"org.freedesktop.DBus.Introspectable\">\n"
               @"    <method name=\"Introspect\">\n"
               @"      <arg name=\"xml_data\" type=\"s\" direction=\"out\"/>\n"
               @"    </method>\n"
               @"  </interface>\n"
               @"</node>";
    }

    // This is needed so that applications know we implement the FileManager1 interface
    if ([path isEqualToString:@"/org/freedesktop/FileManager1"]) {
        return @"<!DOCTYPE node PUBLIC \"-//freedesktop//DTD D-BUS Object Introspection 1.0//EN\"\n"
               @"\"http://www.freedesktop.org/standards/dbus/1.0/introspect.dtd\">\n"
               @"<node name=\"/org/freedesktop/FileManager1\">\n"
               @"  <interface name=\"org.freedesktop.DBus.Introspectable\">\n"
               @"    <method name=\"Introspect\">\n"
               @"      <arg name=\"xml_data\" type=\"s\" direction=\"out\"/>\n"
               @"    </method>\n"
               @"  </interface>\n"
               @"  <interface name=\"org.freedesktop.DBus.Peer\">\n"
               @"    <method name=\"Ping\"/>\n"
               @"    <method name=\"GetMachineId\">\n"
               @"      <arg name=\"machine_uuid\" type=\"s\" direction=\"out\"/>\n"
               @"    </method>\n"
               @"  </interface>\n"
               @"  <interface name=\"org.freedesktop.FileManager1\">\n"
               @"    <method name=\"ShowFolders\">\n"
               @"      <arg name=\"URIs\" type=\"as\" direction=\"in\"/>\n"
               @"      <arg name=\"StartupId\" type=\"s\" direction=\"in\"/>\n"
               @"    </method>\n"
               @"    <method name=\"ShowItems\">\n"
               @"      <arg name=\"URIs\" type=\"as\" direction=\"in\"/>\n"
               @"      <arg name=\"StartupId\" type=\"s\" direction=\"in\"/>\n"
               @"    </method>\n"
               @"    <method name=\"ShowItemProperties\">\n"
               @"      <arg name=\"URIs\" type=\"as\" direction=\"in\"/>\n"
               @"      <arg name=\"StartupId\" type=\"s\" direction=\"in\"/>\n"
               @"    </method>\n"
               @"  </interface>\n"
               @"</node>";
    }
    
    return @"<!DOCTYPE node PUBLIC \"-//freedesktop//DTD D-BUS Object Introspection 1.0//EN\"\n"
           @"\"http://www.freedesktop.org/standards/dbus/1.0/introspect.dtd\">\n"
           @"<node>\n"
           @"</node>";
}

- (void *)connection
{
    return _connection;
}

@end
