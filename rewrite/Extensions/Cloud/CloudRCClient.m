/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "CloudRCClient.h"
#import "GWLocalization.h"

NSString *const CloudRCErrorDomain = @"CloudRCErrorDomain";
NSString *const CloudRCSettingsURLKey = @"URL";
NSString *const CloudRCSettingsUserKey = @"User";
NSString *const CloudRCSettingsPasswordKey = @"Password";
NSString *const CloudRCFolderKey = @"gershwin_folder";

/* Answers to quick questions (lists, adding a storage) come at once from a
 * daemon on this computer; the ones that reach a server get longer. */
static const NSTimeInterval CloudRCQuickTimeout = 5.0;
static const NSTimeInterval CloudRCServerTimeout = 60.0;
static const NSInteger CloudRCStatusOK = 200;
static const NSInteger CloudRCStatusUnauthorized = 401;
/* More than any backend asks; a loop beyond would be rclone going round. */
static const int CloudRCMaxQuestions = 30;

/* rclone 1.60 makes a folder named "." (written "\uFF0E") at the top of
 * each Windows share it uploads a file to; 1.61 does not. */
static const CloudStorageKindInfo CloudStorageKindTable[] = {
  { CloudStorageGoogleDrive, @"Google Drive", @"drive", nil, nil, nil, YES, 0, 0 },
  { CloudStorageOneDrive, @"OneDrive", @"onedrive", nil, nil, nil, YES, 0, 0 },
  { CloudStorageDropbox, @"Dropbox", @"dropbox", nil, nil, nil, YES, 0, 0 },
  { CloudStorageBox, @"Box", @"box", nil, nil, nil, YES, 0, 0 },
  { CloudStoragePCloud, @"pCloud", @"pcloud", nil, nil, nil, YES, 0, 0 },
  { CloudStorageYandex, @"Yandex Disk", @"yandex", nil, nil, nil, YES, 0, 0 },
  { CloudStorageZoho, @"Zoho WorkDrive", @"zoho",
    GWLocalizedNoop(@"Region:", @"cloud storage field label"), nil, nil, YES, 0, 0 },
  { CloudStorageMega, @"Mega", @"mega", nil,
    GWLocalizedNoop(@"Email:", @"cloud storage field label"),
    GWLocalizedNoop(@"Password:", @"cloud storage field label"), NO, 0, 0 },
  { CloudStorageProton, @"Proton Drive", @"protondrive", nil, @"Email:", @"Password:", NO, 0, 0 },
  { CloudStorageNextcloud, @"Nextcloud", @"webdav",
    GWLocalizedNoop(@"Server:", @"cloud storage field label"),
    GWLocalizedNoop(@"User:", @"cloud storage field label"), @"Password:", NO, 1, 0 },
  { CloudStorageOwnCloud, @"ownCloud", @"webdav", @"Server:", @"User:", @"Password:", NO, 1, 0 },
  { CloudStorageWebDAV, @"WebDAV", @"webdav", @"Server:", @"User:", @"Password:", NO, 1, 0 },
  { CloudStorageSeafile, @"Seafile", @"seafile", @"Server:", @"User:", @"Password:", NO, 1, 0 },
  { CloudStorageSFTP, @"SFTP", @"sftp", @"Server:", @"User:", @"Password:", NO, 2, 0 },
  { CloudStorageSMB, GWLocalizedNoop(@"Windows Share (SMB)", @"cloud storage kind"), @"smb",
    GWLocalizedNoop(@"Share:", @"cloud storage field label"), @"User:", @"Password:", NO, 2,
    1061000 },
  { CloudStorageFTP, @"FTP", @"ftp", @"Server:", @"User:", @"Password:", NO, 2, 0 },
  { CloudStorageB2, @"Backblaze B2", @"b2",
    GWLocalizedNoop(@"Bucket:", @"cloud storage field label"),
    GWLocalizedNoop(@"Key ID:", @"cloud storage field label"),
    GWLocalizedNoop(@"Application Key:", @"cloud storage field label"), NO, 3, 0 },
  { CloudStorageAmazonS3, @"Amazon S3", @"s3",
    @"Region:", GWLocalizedNoop(@"Access Key:", @"cloud storage field label"),
    GWLocalizedNoop(@"Secret Key:", @"cloud storage field label"), NO, 3, 0 },
  { CloudStorageWasabi, @"Wasabi", @"s3", @"Region:", @"Access Key:", @"Secret Key:", NO, 3, 0 },
  { CloudStorageCloudflareR2, @"Cloudflare R2", @"s3",
    GWLocalizedNoop(@"Account ID:", @"cloud storage field label"),
    @"Access Key:", @"Secret Key:", NO, 3, 0 },
  { CloudStorageMinIO, @"MinIO", @"s3", @"Server:", @"Access Key:", @"Secret Key:", NO, 3, 0 },
  { CloudStorageS3, GWLocalizedNoop(@"S3-Compatible", @"cloud storage kind"), @"s3",
    @"Server:", @"Access Key:", @"Secret Key:", NO, 3, 0 },
};

/* What the top of a storage holds when rclone cannot put a file there (a
 * copy there would stay in its cache), so that one of them must be given
 * after the server: the parameter it goes to, and the whole sentence that
 * asks for it, with the server for its %@. */
typedef struct {
  NSString *parameter;
  NSString *missing;
} CloudRCContainer;

static BOOL CloudRCContainerOf(CloudStorageKind kind, CloudRCContainer *container)
{
  switch (kind) {
    case CloudStorageS3:
    case CloudStorageAmazonS3:
    case CloudStorageWasabi:
    case CloudStorageCloudflareR2:
    case CloudStorageMinIO:
      *container = (CloudRCContainer){
        CloudRCFolderKey, GWLocalized(@"Add the bucket after a slash, as in %@/photos: the top of "
                                      @"an account holds only its buckets, which take no files.",
                                      @"cloud storage refusal: server")
      };
      return YES;
    case CloudStorageSeafile:
      *container = (CloudRCContainer){
        @"library", GWLocalized(@"Add the library after a slash, as in %@/My Library: the top of "
                                @"an account holds only its libraries, which take no files.",
                                @"cloud storage refusal: server")
      };
      return YES;
    default:
      return NO;
  }
}

static NSError *CloudRCError(NSInteger code, NSString *message)
{
  NSDictionary *info = [NSDictionary dictionaryWithObject:message forKey:NSLocalizedDescriptionKey];
  return [NSError errorWithDomain:CloudRCErrorDomain code:code userInfo:info];
}

const CloudStorageKindInfo *CloudStorageKinds(NSUInteger *count)
{
  *count = sizeof(CloudStorageKindTable) / sizeof(CloudStorageKindTable[0]);
  return CloudStorageKindTable;
}

const CloudStorageKindInfo *CloudStorageKindInfoFor(CloudStorageKind kind)
{
  NSUInteger count;
  const CloudStorageKindInfo *kinds = CloudStorageKinds(&count);
  NSUInteger i;

  for (i = 0; i < count; i++) {
    if (kinds[i].kind == kind) {
      return &kinds[i];
    }
  }
  return NULL;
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

/* "host", "host:port/folder", "scheme://host:port/folder/" or the Windows
 * way, "\\\\host\\folder" -> host, port and folder (nil when not given). */
static void CloudRCSplitServer(NSString *server, NSString **host, NSString **port,
                               NSString **folder)
{
  NSRange scheme;
  NSRange slash;
  NSRange colon;

  server = [server stringByReplacingOccurrencesOfString:@"\\" withString:@"/"];
  scheme = [server rangeOfString:@"://"];
  if (scheme.location != NSNotFound) {
    server = [server substringFromIndex:NSMaxRange(scheme)];
  }
  while ([server hasPrefix:@"/"]) {
    server = [server substringFromIndex:1];
  }
  slash = [server rangeOfString:@"/"];
  *folder = nil;
  if (slash.location != NSNotFound) {
    NSString *rest = [[server substringFromIndex:NSMaxRange(slash)]
        stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/"]];

    *folder = [rest length] > 0 ? rest : nil;
    server = [server substringToIndex:slash.location];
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

/* The address of a server split by CloudRCSplitServer, without its folder.
 * Servers people run themselves are often reached without TLS, so a scheme
 * given stays. */
static NSString *CloudRCServerURL(NSString *server, NSString *host, NSString *port)
{
  NSString *url =
      [([server hasPrefix:@"http://"] ? @"http://" : @"https://") stringByAppendingString:host];

  return [port length] > 0 ? [url stringByAppendingFormat:@":%@", port] : url;
}

NSDictionary *CloudRCRemoteParameters(CloudStorageKind kind, NSString *server, NSString *user,
                                      NSString *password, NSString **type)
{
  NSMutableDictionary *params = [NSMutableDictionary dictionary];
  NSString *host = nil;
  NSString *port = nil;
  NSString *folder = nil;

  server =
      [server stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  if (CloudStorageKindInfoFor(kind)->serverLabel != nil && [server length] == 0) {
    return nil;
  }
  *type = CloudStorageKindInfoFor(kind)->backend;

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
    case CloudStorageSMB: {
      /* Windows writes the domain before the user: OFFICE\ann. */
      NSRange backslash = user != nil ? [user rangeOfString:@"\\"] : NSMakeRange(NSNotFound, 0);

      CloudRCSplitServer(server, &host, &port, &folder);
      [params setObject:host forKey:@"host"];
      if ([port length] > 0) {
        [params setObject:port forKey:@"port"];
      }
      if (kind == CloudStorageSMB && folder != nil) {
        [params setObject:folder forKey:CloudRCFolderKey];
      }
      if (kind == CloudStorageSMB && backslash.location != NSNotFound) {
        [params setObject:[user substringToIndex:backslash.location] forKey:@"domain"];
        user = [user substringFromIndex:NSMaxRange(backslash)];
      }
      if ([user length] > 0) {
        [params setObject:user forKey:@"user"];
      }
      if ([password length] > 0) {
        [params setObject:password forKey:@"pass"];
      }
      break;
    }
    case CloudStorageS3:
    case CloudStorageAmazonS3:
    case CloudStorageWasabi:
    case CloudStorageCloudflareR2:
    case CloudStorageMinIO: {
      CloudRCSplitServer(server, &host, &port, &folder);
      if (folder != nil) {
        [params setObject:folder forKey:CloudRCFolderKey];
      }
      if (kind == CloudStorageAmazonS3) {
        [params setObject:@"AWS" forKey:@"provider"];
        [params setObject:host forKey:@"region"];
      }
      else if (kind == CloudStorageWasabi) {
        [params setObject:@"Wasabi" forKey:@"provider"];
        [params setObject:host forKey:@"region"];
        [params setObject:[NSString stringWithFormat:@"https://s3.%@.wasabisys.com", host]
                   forKey:@"endpoint"];
      }
      else if (kind == CloudStorageCloudflareR2) {
        [params setObject:@"Cloudflare" forKey:@"provider"];
        [params setObject:@"auto" forKey:@"region"];
        [params setObject:[NSString stringWithFormat:@"https://%@.r2.cloudflarestorage.com", host]
                   forKey:@"endpoint"];
      }
      else {
        [params setObject:(kind == CloudStorageMinIO ? @"Minio" : @"Other") forKey:@"provider"];
        [params setObject:CloudRCServerURL(server, host, port) forKey:@"endpoint"];
      }
      [params setObject:user != nil ? user : @"" forKey:@"access_key_id"];
      [params setObject:password != nil ? password : @"" forKey:@"secret_access_key"];
      break;
    }
    case CloudStorageGoogleDrive:
      /* rclone's other scopes see only files it made itself. */
      [params setObject:@"drive" forKey:@"scope"];
      break;
    case CloudStorageB2:
      [params setObject:server forKey:CloudRCFolderKey];
      [params setObject:user != nil ? user : @"" forKey:@"account"];
      [params setObject:password != nil ? password : @"" forKey:@"key"];
      break;
    case CloudStorageSeafile:
      CloudRCSplitServer(server, &host, &port, &folder);
      [params setObject:CloudRCServerURL(server, host, port) forKey:@"url"];
      if (folder != nil) {
        [params setObject:folder forKey:@"library"];
      }
      [params setObject:user != nil ? user : @"" forKey:@"user"];
      [params setObject:password != nil ? password : @"" forKey:@"pass"];
      break;
    case CloudStorageZoho:
      /* Each region signs in at its own address, as accounts.zoho.eu. */
      [params setObject:[server lowercaseString] forKey:@"region"];
      break;
    case CloudStorageProton:
      [params setObject:user != nil ? user : @"" forKey:@"username"];
      [params setObject:password != nil ? password : @"" forKey:@"password"];
      break;
    case CloudStorageMega:
      [params setObject:user != nil ? user : @"" forKey:@"user"];
      [params setObject:password != nil ? password : @"" forKey:@"pass"];
      break;
    case CloudStorageOneDrive:
    case CloudStorageDropbox:
    case CloudStorageYandex:
    case CloudStoragePCloud:
    case CloudStorageBox:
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
      *error = CloudRCError(0, connectionError != nil
                                   ? [connectionError localizedDescription]
                                   : GWLocalized(@"Cloud Storage is not running.", @"error"));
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
        message = GWLocalized(@"Cloud Storage did not accept the stored password. "
                              @"Turn it off and on again in the Sharing preferences.",
                              @"error");
      }
      if (![message isKindOfClass:[NSString class]] || [message length] == 0) {
        message = [NSString
            stringWithFormat:GWLocalized(@"Cloud Storage answered with status %ld.", @"error"),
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

- (NSSet *)backends:(NSError **)error
{
  NSDictionary *answer = [self call:@"config/providers"
                             params:nil
                            timeout:CloudRCQuickTimeout
                              error:error];
  NSArray *providers = [answer objectForKey:@"providers"];
  NSMutableSet *backends = [NSMutableSet set];
  NSEnumerator *providerEnum;
  NSDictionary *provider;

  if (answer == nil) {
    return nil;
  }
  if (![providers isKindOfClass:[NSArray class]]) {
    return backends;
  }
  providerEnum = [providers objectEnumerator];
  while ((provider = [providerEnum nextObject]) != nil) {
    NSString *backend = [provider objectForKey:@"Name"];

    if ([backend isKindOfClass:[NSString class]]) {
      [backends addObject:backend];
    }
  }
  return backends;
}

- (NSArray *)availableKinds:(NSError **)error
{
  NSSet *backends = [self backends:error];
  NSDictionary *version;
  NSArray *decomposed;
  unsigned long installed = 0;
  NSMutableArray *kinds = [NSMutableArray array];
  const CloudStorageKindInfo *table;
  NSUInteger count;
  NSUInteger i;

  if (backends == nil) {
    return nil;
  }
  version = [self call:@"core/version" params:nil timeout:CloudRCQuickTimeout error:error];
  if (version == nil) {
    return nil;
  }
  decomposed = [version objectForKey:@"decomposed"];
  if ([decomposed isKindOfClass:[NSArray class]] && [decomposed count] >= 3) {
    installed = [[decomposed objectAtIndex:0] unsignedLongValue] * 1000000 +
                [[decomposed objectAtIndex:1] unsignedLongValue] * 1000 +
                [[decomposed objectAtIndex:2] unsignedLongValue];
  }
  table = CloudStorageKinds(&count);
  for (i = 0; i < count; i++) {
    if ([backends containsObject:table[i].backend] && installed >= table[i].minimumRclone) {
      [kinds addObject:[NSNumber numberWithInt:table[i].kind]];
    }
  }
  return kinds;
}

- (BOOL)checkNewRemoteName:(NSString *)name error:(NSError **)error
{
  NSArray *existing;

  if (!CloudRCIsValidRemoteName(name)) {
    if (error != NULL) {
      *error = CloudRCError(0, @"A name can have letters, digits, spaces and the "
                               @"characters _ . + @ -, and cannot start with a space or a hyphen.");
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
          0,
          [NSString stringWithFormat:GWLocalized(@"There already is a cloud storage named \"%@\".",
                                                 @"error"),
                                     name]);
    }
    return NO;
  }
  return YES;
}

- (BOOL)checkServer:(NSString *)server ofKind:(CloudStorageKind)kind error:(NSError **)error
{
  NSString *type = nil;
  NSDictionary *parameters = CloudRCRemoteParameters(kind, server, nil, nil, &type);
  CloudRCContainer container;

  if (parameters == nil) {
    if (error != NULL) {
      NSString *label = GWLocalizedKey(CloudStorageKindInfoFor(kind)->serverLabel);

      *error = CloudRCError(
          0, [NSString stringWithFormat:GWLocalized(@"Fill in the field \"%@\".",
                                                    @"cloud storage refusal: field label"),
                                        [label stringByTrimmingCharactersInSet:
                                                   [NSCharacterSet
                                                       characterSetWithCharactersInString:@": "]]]);
    }
    return NO;
  }
  if (kind == CloudStorageSMB && [parameters objectForKey:CloudRCFolderKey] == nil) {
    if (error != NULL) {
      *error = CloudRCError(
          0, GWLocalized(@"Add the share to the server, as in nas.local/share: the top of "
                         @"a Windows server holds only its shares, which take no files.",
                         @"cloud storage refusal"));
    }
    return NO;
  }
  if (CloudRCContainerOf(kind, &container) &&
      [parameters objectForKey:container.parameter] == nil) {
    if (error != NULL) {
      NSString *top = [[server
          stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]]
          stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/"]];

      *error = CloudRCError(0, [NSString stringWithFormat:container.missing, top]);
    }
    return NO;
  }
  return YES;
}

- (BOOL)addRemote:(NSString *)name
             kind:(CloudStorageKind)kind
           server:(NSString *)server
             user:(NSString *)user
         password:(NSString *)password
            error:(NSError **)error
{
  return [self addRemote:name
                    kind:kind
                  server:server
                    user:user
                password:password
                settings:nil
                   error:error];
}

- (BOOL)addRemote:(NSString *)name
             kind:(CloudStorageKind)kind
           server:(NSString *)server
             user:(NSString *)user
         password:(NSString *)password
         settings:(NSDictionary *)settings
            error:(NSError **)error
{
  NSString *type = nil;
  NSDictionary *parameters = CloudRCRemoteParameters(kind, server, user, password, &type);
  NSMutableDictionary *allParameters;
  NSMutableDictionary *opt;
  NSDictionary *answer;
  NSError *problem = nil;
  int asked;

  if (![self checkNewRemoteName:name error:error]) {
    return NO;
  }
  if (![self checkServer:server ofKind:kind error:error]) {
    return NO;
  }
  allParameters = [NSMutableDictionary dictionaryWithDictionary:parameters];
  if (settings != nil) {
    [allParameters addEntriesFromDictionary:settings];
  }
  opt = [NSMutableDictionary dictionaryWithObjectsAndKeys:[NSNumber numberWithBool:YES], @"obscure",
                                                          [NSNumber numberWithBool:YES],
                                                          @"nonInteractive", nil];
  answer = [self call:@"config/create"
               params:[NSDictionary dictionaryWithObjectsAndKeys:name, @"name", type, @"type",
                                                                 allParameters, @"parameters", opt,
                                                                 @"opt", nil]
              timeout:CloudRCServerTimeout
                error:error];
  if (answer == nil) {
    return NO;
  }

  /* Told not to ask, rclone still stops at each question of its setup and
   * returns it; after a sign-in, the backends ask some (the first being
   * whether to sign in again, which the daemon would do in a browser of
   * its own). */
  for (asked = 0;; asked++) {
    NSString *state = [answer objectForKey:@"State"];
    NSString *complaint = [answer objectForKey:@"Error"];
    NSDictionary *option = [answer objectForKey:@"Option"];
    NSString *question;
    NSString *result;

    if (![state isKindOfClass:[NSString class]] || [state length] == 0) {
      return YES;
    }
    if ([complaint isKindOfClass:[NSString class]] && [complaint length] > 0) {
      problem = CloudRCError(0, complaint);
      break;
    }
    if (asked == CloudRCMaxQuestions || ![option isKindOfClass:[NSDictionary class]]) {
      problem = CloudRCError(0, @"rclone did not finish setting up the storage.");
      break;
    }
    question = [option objectForKey:@"Name"];
    result = [option objectForKey:@"ValueStr"];
    if ([question isEqual:@"config_refresh_token"]) {
      result = @"false";
    }
    [opt setObject:[NSNumber numberWithBool:YES] forKey:@"continue"];
    [opt setObject:state forKey:@"state"];
    [opt setObject:[result isKindOfClass:[NSString class]] ? result : @"" forKey:@"result"];
    answer = [self call:@"config/create"
                 params:[NSDictionary dictionaryWithObjectsAndKeys:name, @"name", type, @"type",
                                                                   [NSDictionary dictionary],
                                                                   @"parameters", opt, @"opt", nil]
                timeout:CloudRCServerTimeout
                  error:&problem];
    if (answer == nil) {
      break;
    }
  }

  /* The first call stored the storage already. */
  [self removeRemote:name error:NULL];
  if (error != NULL) {
    *error = problem;
  }
  return NO;
}

- (BOOL)removeRemote:(NSString *)name error:(NSError **)error
{
  return [self call:@"config/delete"
              params:[NSDictionary dictionaryWithObject:name forKey:@"name"]
             timeout:CloudRCQuickTimeout
               error:error] != nil;
}

/* "name:" or, for a storage with a folder, "name:folder". */
- (NSString *)fsOfRemote:(NSString *)name error:(NSError **)error
{
  NSDictionary *settings = [self call:@"config/get"
                               params:[NSDictionary dictionaryWithObject:name forKey:@"name"]
                              timeout:CloudRCQuickTimeout
                                error:error];
  NSString *folder = [settings objectForKey:CloudRCFolderKey];

  if (settings == nil) {
    return nil;
  }
  return [NSString
      stringWithFormat:@"%@:%@", name, [folder isKindOfClass:[NSString class]] ? folder : @""];
}

- (BOOL)checkRemote:(NSString *)name error:(NSError **)error
{
  NSString *remoteFs = [self fsOfRemote:name error:error];

  if (remoteFs == nil) {
    return NO;
  }
  return
      [self call:@"operations/list"
           params:[NSDictionary dictionaryWithObjectsAndKeys:remoteFs, @"fs", @"", @"remote", nil]
          timeout:CloudRCServerTimeout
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

    NSRange colon = [remoteFs isKindOfClass:[NSString class]] ? [remoteFs rangeOfString:@":"]
                                                              : NSMakeRange(NSNotFound, 0);

    if (colon.location != NSNotFound && [folder isKindOfClass:[NSString class]]) {
      [mounts setObject:folder forKey:[remoteFs substringToIndex:colon.location]];
    }
  }
  return mounts;
}

- (BOOL)mountRemote:(NSString *)name at:(NSString *)folder error:(NSError **)error
{
  NSString *remoteFs = [self fsOfRemote:name error:error];
  NSDictionary *params;

  if (remoteFs == nil) {
    return NO;
  }
  /* Without a write cache, programs that write a file in place (most
   * editors) fail on a cloud mount. */
  params =
      [NSDictionary dictionaryWithObjectsAndKeys:remoteFs, @"fs", folder, @"mountPoint",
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
