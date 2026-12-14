/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "CloudRCClient.h"

NSString *const CloudRCErrorDomain = @"CloudRCErrorDomain";
NSString *const CloudRCSettingsURLKey = @"URL";
NSString *const CloudRCSettingsUserKey = @"User";
NSString *const CloudRCSettingsPasswordKey = @"Password";

/* Answers to quick questions (lists, adding a storage) come at once from a
 * daemon on this computer; the ones that reach a server get longer. */
static const NSTimeInterval CloudRCQuickTimeout = 5.0;
static const NSTimeInterval CloudRCServerTimeout = 60.0;
static const NSInteger CloudRCStatusOK = 200;
static const NSInteger CloudRCStatusUnauthorized = 401;

static NSError *CloudRCError(NSInteger code, NSString *message)
{
  NSDictionary *info = [NSDictionary dictionaryWithObject:message forKey:NSLocalizedDescriptionKey];
  return [NSError errorWithDomain:CloudRCErrorDomain code:code userInfo:info];
}

BOOL CloudRCIsValidRemoteName(NSString *name)
{
  NSCharacterSet *allowed = [NSCharacterSet
      characterSetWithCharactersInString:@"abcdefghijklmnopqrstuvwxyz"
                                         @"ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789 _.+@-"];

  if ([name length] == 0 || [name hasPrefix:@" "] || [name hasPrefix:@"-"] ||
      [name hasSuffix:@" "]) {
    return NO;
  }
  return [[name stringByTrimmingCharactersInSet:allowed] length] == 0;
}

/* "host", "host:port" or "scheme://host:port/..." -> host and port. */
static void CloudRCSplitHost(NSString *server, NSString **host, NSString **port)
{
  NSRange scheme = [server rangeOfString:@"://"];
  NSRange colon;

  if (scheme.location != NSNotFound) {
    server = [server substringFromIndex:NSMaxRange(scheme)];
  }
  if ([server rangeOfString:@"/"].location != NSNotFound) {
    server = [server substringToIndex:[server rangeOfString:@"/"].location];
  }
  colon = [server rangeOfString:@":" options:NSBackwardsSearch];
  if (colon.location != NSNotFound) {
    *host = [server substringToIndex:colon.location];
    *port = [server substringFromIndex:NSMaxRange(colon)];
  }
  else {
    *host = server;
    *port = nil;
  }
}

NSDictionary *CloudRCRemoteParameters(CloudStorageKind kind, NSString *server, NSString *user,
                                      NSString *password, NSString **type)
{
  NSMutableDictionary *params = [NSMutableDictionary dictionary];
  NSString *host = nil;
  NSString *port = nil;

  server =
      [server stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  if ([server length] == 0) {
    return nil;
  }

  switch (kind) {
    case CloudStorageWebDAV:
    case CloudStorageNextcloud:
    case CloudStorageOwnCloud: {
      NSString *url = server;

      if ([url rangeOfString:@"://"].location == NSNotFound) {
        url = [@"https://" stringByAppendingString:url];
      }
      while ([url hasSuffix:@"/"]) {
        url = [url substringToIndex:[url length] - 1];
      }
      /* People know the address of their server, not where on it the files
       * of their account are served. */
      if (kind == CloudStorageNextcloud &&
          [url rangeOfString:@"/remote.php/"].location == NSNotFound && [user length] > 0) {
        url = [url stringByAppendingFormat:@"/remote.php/dav/files/%@", user];
      }
      else if (kind == CloudStorageOwnCloud &&
               [url rangeOfString:@"/remote.php/"].location == NSNotFound) {
        url = [url stringByAppendingString:@"/remote.php/webdav"];
      }
      *type = @"webdav";
      [params setObject:url forKey:@"url"];
      if (kind == CloudStorageNextcloud) {
        [params setObject:@"nextcloud" forKey:@"vendor"];
      }
      else if (kind == CloudStorageOwnCloud) {
        [params setObject:@"owncloud" forKey:@"vendor"];
      }
      else {
        [params setObject:@"other" forKey:@"vendor"];
      }
      if ([user length] > 0) {
        [params setObject:user forKey:@"user"];
      }
      if ([password length] > 0) {
        [params setObject:password forKey:@"pass"];
      }
      break;
    }
    case CloudStorageSFTP:
    case CloudStorageFTP:
      CloudRCSplitHost(server, &host, &port);
      *type = (kind == CloudStorageSFTP) ? @"sftp" : @"ftp";
      [params setObject:host forKey:@"host"];
      if ([port length] > 0) {
        [params setObject:port forKey:@"port"];
      }
      if ([user length] > 0) {
        [params setObject:user forKey:@"user"];
      }
      if ([password length] > 0) {
        [params setObject:password forKey:@"pass"];
      }
      break;
    case CloudStorageS3:
      *type = @"s3";
      [params setObject:@"Other" forKey:@"provider"];
      [params setObject:([server rangeOfString:@"://"].location == NSNotFound
                             ? [@"https://" stringByAppendingString:server]
                             : server)
                 forKey:@"endpoint"];
      [params setObject:user != nil ? user : @"" forKey:@"access_key_id"];
      [params setObject:password != nil ? password : @"" forKey:@"secret_access_key"];
      break;
  }
  return params;
}

@implementation CloudRCClient

+ (NSString *)defaultSettingsPath
{
  return [NSHomeDirectory() stringByAppendingPathComponent:@".config/rclone/gershwin-rc.plist"];
}

+ (instancetype)clientWithSettingsAtPath:(NSString *)path
{
  NSDictionary *settings = [NSDictionary dictionaryWithContentsOfFile:path];
  NSString *url = [settings objectForKey:CloudRCSettingsURLKey];
  NSString *user = [settings objectForKey:CloudRCSettingsUserKey];
  NSString *password = [settings objectForKey:CloudRCSettingsPasswordKey];

  if (![url isKindOfClass:[NSString class]] || ![user isKindOfClass:[NSString class]] ||
      ![password isKindOfClass:[NSString class]] || [NSURL URLWithString:url] == nil) {
    return nil;
  }
  return [[[self alloc] initWithURL:[NSURL URLWithString:url] user:user
                           password:password] autorelease];
}

- (instancetype)initWithURL:(NSURL *)url user:(NSString *)user password:(NSString *)password
{
  self = [super init];
  if (self != nil) {
    NSString *pair = [NSString stringWithFormat:@"%@:%@", user, password];
    NSData *data = [pair dataUsingEncoding:NSUTF8StringEncoding];

    _baseURL = [url retain];
    _authorization =
        [[@"Basic " stringByAppendingString:[data base64EncodedStringWithOptions:0]] retain];
  }
  return self;
}

- (void)dealloc
{
  [_baseURL release];
  [_authorization release];
  [super dealloc];
}

- (NSURL *)baseURL
{
  return _baseURL;
}

- (NSDictionary *)call:(NSString *)method
                params:(NSDictionary *)params
               timeout:(NSTimeInterval)timeout
                 error:(NSError **)error
{
  NSURL *url = [NSURL URLWithString:method relativeToURL:_baseURL];
  NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
  NSHTTPURLResponse *response = nil;
  NSError *connectionError = nil;
  NSData *body;
  NSData *answer;
  id json;

  body = [NSJSONSerialization dataWithJSONObject:params != nil ? params : [NSDictionary dictionary]
                                         options:0
                                           error:NULL];
  [request setHTTPMethod:@"POST"];
  [request setHTTPBody:body];
  [request setTimeoutInterval:timeout];
  [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
  [request setValue:_authorization forHTTPHeaderField:@"Authorization"];

  answer = [NSURLConnection sendSynchronousRequest:request
                                 returningResponse:(NSURLResponse **)&response
                                             error:&connectionError];
  if (answer == nil || response == nil) {
    if (error != NULL) {
      *error = CloudRCError(0, connectionError != nil ? [connectionError localizedDescription]
                                                      : @"Cloud Storage is not running.");
    }
    return nil;
  }

  json = [answer length] > 0 ? [NSJSONSerialization JSONObjectWithData:answer options:0 error:NULL]
                             : nil;
  if ([response statusCode] != CloudRCStatusOK) {
    if (error != NULL) {
      NSString *message = nil;

      if ([json isKindOfClass:[NSDictionary class]]) {
        message = [json objectForKey:@"error"];
      }
      if ([response statusCode] == CloudRCStatusUnauthorized) {
        message = @"Cloud Storage did not accept the stored password. "
                  @"Turn it off and on again in the Sharing preferences.";
      }
      if (![message isKindOfClass:[NSString class]] || [message length] == 0) {
        message = [NSString stringWithFormat:@"Cloud Storage answered with status %ld.",
                                             (long)[response statusCode]];
      }
      *error = CloudRCError([response statusCode], message);
    }
    return nil;
  }
  if (![json isKindOfClass:[NSDictionary class]]) {
    if (error != NULL) {
      *error = CloudRCError(0, @"Cloud Storage gave an answer that could not be read.");
    }
    return nil;
  }
  return json;
}

- (BOOL)isRunning
{
  return [self call:@"rc/noop" params:nil timeout:1.0 error:NULL] != nil;
}

- (NSArray *)remotes:(NSError **)error
{
  NSDictionary *answer = [self call:@"config/listremotes"
                             params:nil
                            timeout:CloudRCQuickTimeout
                              error:error];
  NSArray *remotes = [answer objectForKey:@"remotes"];

  if (answer == nil) {
    return nil;
  }
  /* rclone answers null rather than [] when nothing is set up. */
  if (![remotes isKindOfClass:[NSArray class]]) {
    return [NSArray array];
  }
  return [remotes sortedArrayUsingSelector:@selector(caseInsensitiveCompare:)];
}

- (BOOL)addRemote:(NSString *)name
             kind:(CloudStorageKind)kind
           server:(NSString *)server
             user:(NSString *)user
         password:(NSString *)password
            error:(NSError **)error
{
  NSString *type = nil;
  NSDictionary *parameters = CloudRCRemoteParameters(kind, server, user, password, &type);
  NSArray *existing;
  NSDictionary *params;

  if (!CloudRCIsValidRemoteName(name)) {
    if (error != NULL) {
      *error = CloudRCError(0, @"A name can have letters, digits, spaces and the "
                               @"characters _ . + @ -, and cannot start with a space or a hyphen.");
    }
    return NO;
  }
  if (parameters == nil) {
    if (error != NULL) {
      *error = CloudRCError(0, @"Enter the address of the server.");
    }
    return NO;
  }
  existing = [self remotes:error];
  if (existing == nil) {
    return NO;
  }
  /* config/create quietly replaces a storage of the same name. */
  if ([existing containsObject:name]) {
    if (error != NULL) {
      *error = CloudRCError(
          0, [NSString stringWithFormat:@"There already is a cloud storage named \"%@\".", name]);
    }
    return NO;
  }

  params = [NSDictionary
      dictionaryWithObjectsAndKeys:name, @"name", type, @"type", parameters, @"parameters",
                                   [NSDictionary
                                       dictionaryWithObjectsAndKeys:[NSNumber numberWithBool:YES],
                                                                    @"obscure",
                                                                    [NSNumber numberWithBool:YES],
                                                                    @"nonInteractive", nil],
                                   @"opt", nil];
  return [self call:@"config/create" params:params timeout:CloudRCQuickTimeout error:error] != nil;
}

- (BOOL)removeRemote:(NSString *)name error:(NSError **)error
{
  return [self call:@"config/delete"
              params:[NSDictionary dictionaryWithObject:name forKey:@"name"]
             timeout:CloudRCQuickTimeout
               error:error] != nil;
}

- (BOOL)checkRemote:(NSString *)name error:(NSError **)error
{
  NSDictionary *params = [NSDictionary
      dictionaryWithObjectsAndKeys:[name stringByAppendingString:@":"], @"fs", @"", @"remote", nil];

  return [self call:@"operations/list" params:params timeout:CloudRCServerTimeout
               error:error] != nil;
}

- (NSDictionary *)mounts:(NSError **)error
{
  NSDictionary *answer = [self call:@"mount/listmounts"
                             params:nil
                            timeout:CloudRCQuickTimeout
                              error:error];
  NSArray *points = [answer objectForKey:@"mountPoints"];
  NSMutableDictionary *mounts = [NSMutableDictionary dictionary];
  NSEnumerator *pointEnum;
  NSDictionary *point;

  if (answer == nil) {
    return nil;
  }
  if (![points isKindOfClass:[NSArray class]]) {
    return mounts;
  }
  pointEnum = [points objectEnumerator];
  while ((point = [pointEnum nextObject]) != nil) {
    NSString *remoteFs = [point objectForKey:@"Fs"];
    NSString *folder = [point objectForKey:@"MountPoint"];

    if ([remoteFs isKindOfClass:[NSString class]] && [remoteFs hasSuffix:@":"] &&
        [folder isKindOfClass:[NSString class]]) {
      [mounts setObject:folder forKey:[remoteFs substringToIndex:[remoteFs length] - 1]];
    }
  }
  return mounts;
}

- (BOOL)mountRemote:(NSString *)name at:(NSString *)folder error:(NSError **)error
{
  /* Without a write cache, programs that write a file in place (most
   * editors) fail on a cloud mount. */
  NSDictionary *params =
      [NSDictionary dictionaryWithObjectsAndKeys:[name stringByAppendingString:@":"], @"fs", folder,
                                                 @"mountPoint",
                                                 [NSDictionary dictionaryWithObject:@"writes"
                                                                             forKey:@"CacheMode"],
                                                 @"vfsOpt", nil];

  return [self call:@"mount/mount" params:params timeout:CloudRCServerTimeout error:error] != nil;
}

- (BOOL)unmountFolder:(NSString *)folder error:(NSError **)error
{
  return [self call:@"mount/unmount"
              params:[NSDictionary dictionaryWithObject:folder forKey:@"mountPoint"]
             timeout:CloudRCServerTimeout
               error:error] != nil;
}

@end
