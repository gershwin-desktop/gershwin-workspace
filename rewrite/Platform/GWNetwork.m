/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The pure half of the network (Network.md part 1): services and hosts,
 * the merge of the sources, the round planner, server addresses and the
 * Network folder. */

#import "GWNetwork.h"
#import "GWLocalization.h"

#include <unistd.h>

NSString *GWNetworkSchemeOfProtocol(GWNetworkProtocol protocol)
{
  switch (protocol) {
    case GWNetworkProtocolSMB:
      return @"smb";
    case GWNetworkProtocolSFTP:
      return @"sftp";
    case GWNetworkProtocolWebDAVS:
      return @"davs";
    case GWNetworkProtocolWebDAV:
      return @"dav";
    case GWNetworkProtocolPrinting:
      return @"ipp";
    case GWNetworkProtocolDeviceInfo:
      return @"device-info";
  }
  return @"smb";
}

BOOL GWNetworkProtocolIsFileService(GWNetworkProtocol protocol)
{
  return protocol <= GWNetworkProtocolWebDAV;
}

/* Words that name a storage box or a server, in a model or a host name. */
static BOOL NamesServer(NSString *text)
{
  NSString *lower = [text lowercaseString];
  for (NSString *word in @[
         @"server", @"nas", @"xserve", @"rackmac", @"storage", @"diskstation", @"readynas",
         @"synology", @"qnap", @"truenas", @"freenas", @"timecapsule", @"filer"
       ]) {
    if ([lower rangeOfString:word].location != NSNotFound) {
      return YES;
    }
  }
  return NO;
}

GWNetworkDeviceKind GWNetworkDeviceKindFor(NSString *name, NSString *model, BOOL sharesFiles,
                                           BOOL prints)
{
  if (prints && !sharesFiles) {
    return GWNetworkDevicePrinter;
  }
  if ((model != nil && NamesServer(model)) || (name != nil && NamesServer(name))) {
    return GWNetworkDeviceFileServer;
  }
  return GWNetworkDeviceComputer;
}

NSString *GWNetworkHostKey(NSString *name)
{
  NSString *key = [name lowercaseString];

  while ([key hasSuffix:@"."]) {
    key = [key substringToIndex:[key length] - 1];
  }
  if ([key hasSuffix:@".local"]) {
    key = [key substringToIndex:[key length] - 6];
  }
  return key;
}

static BOOL Same(id a, id b)
{
  return (a == nil && b == nil) || [a isEqual:b];
}

#pragma mark Services

@implementation GWNetworkService

+ (instancetype)serviceWithName:(NSString *)name
                           host:(NSString *)host
                        address:(NSString *)address
                       protocol:(GWNetworkProtocol)protocol
                           port:(NSInteger)port
                         source:(GWNetworkSource)source
{
  GWNetworkService *service = [[self alloc] init];
  service->_name = [name copy];
  service->_host = [host copy];
  service->_address = [address copy];
  service->_protocol = protocol;
  service->_port = port;
  service->_source = source;
  return service;
}

- (instancetype)serviceWithModel:(NSString *)model workgroup:(NSString *)workgroup
{
  GWNetworkService *service = [GWNetworkService serviceWithName:_name
                                                           host:_host
                                                        address:_address
                                                       protocol:_protocol
                                                           port:_port
                                                         source:_source];
  service->_model = [model copy];
  service->_workgroup = [workgroup copy];
  return service;
}

- (id)copyWithZone:(NSZone *)zone
{
  return self;
}

- (BOOL)isEqual:(id)other
{
  GWNetworkService *service = other;

  if (![other isKindOfClass:[GWNetworkService class]]) {
    return NO;
  }
  return Same(_name, service.name) && Same(_host, service.host) &&
         Same(_address, service.address) && _protocol == service.protocol &&
         _port == service.port && _source == service.source;
}

- (NSUInteger)hash
{
  return [_name hash] ^ (NSUInteger)_protocol;
}

- (NSString *)URLString
{
  /* S-NET-303: SMB by the address, since NetBIOS and .local names do not
   * resolve everywhere; the others keep the name for their key checks. */
  NSString *where = (_protocol == GWNetworkProtocolSMB && _address != nil)
                        ? _address
                        : (_host ?: (_address ?: _name));
  NSString *url =
      [NSString stringWithFormat:@"%@://%@", GWNetworkSchemeOfProtocol(_protocol), where];

  if (_port > 0) {
    url = [url stringByAppendingFormat:@":%ld", (long)_port];
  }
  return url;
}

@end

#pragma mark Hosts

@interface GWNetworkHost ()
@property (nonatomic, copy) NSString *name;
@property (nonatomic, copy) NSString *host;
@property (nonatomic, copy) NSString *address;
@property (nonatomic) GWNetworkSource sources;
@property (nonatomic, copy) NSArray *services;
@property (nonatomic, copy) NSString *model;
@property (nonatomic, copy) NSString *workgroup;
@property (nonatomic) BOOL prints;
@end

@implementation GWNetworkHost

- (GWNetworkService *)preferredService
{
  return [_services firstObject];
}

- (GWNetworkDeviceKind)deviceKind
{
  return GWNetworkDeviceKindFor(_name, _model, [_services count] > 0, _prints);
}

@end

/* Which source names a host best (S-NET-007): mDNS, WS-Discovery, NetBIOS,
 * the cache. */
static NSInteger NameRank(GWNetworkSource source)
{
  if (source & GWNetworkSourceMDNS) {
    return 0;
  }
  if (source & GWNetworkSourceWSDiscovery) {
    return 1;
  }
  if (source & GWNetworkSourceNetBIOS) {
    return 2;
  }
  return 3;
}

@implementation GWNetworkHostList {
  NSArray *_localAddresses;
  NSString *_localKey;
  NSMutableArray *_services;
}

- (instancetype)initWithLocalAddresses:(NSArray *)addresses localName:(NSString *)name
{
  self = [super init];
  if (self != nil) {
    _localAddresses = [addresses copy] ?: @[];
    _localKey = name != nil ? GWNetworkHostKey(name) : nil;
    _services = [NSMutableArray array];
  }
  return self;
}

- (BOOL)isLocal:(GWNetworkService *)service
{
  if (service.address != nil && [_localAddresses containsObject:service.address]) {
    return YES;
  }
  if (_localKey == nil) {
    return NO;
  }
  return [GWNetworkHostKey(service.name) isEqual:_localKey] ||
         (service.host != nil && [GWNetworkHostKey(service.host) isEqual:_localKey]);
}

- (BOOL)addService:(GWNetworkService *)service
{
  if (service == nil || [self isLocal:service] || [_services containsObject:service]) {
    return NO;
  }
  [_services addObject:service];
  return YES;
}

- (BOOL)removeService:(GWNetworkService *)service
{
  NSUInteger before = [_services count];

  [_services removeObject:service];
  return [_services count] != before;
}

- (BOOL)replaceServicesOfSource:(GWNetworkSource)source with:(NSArray *)services
{
  /* Removing and adding back the same findings is no change. */
  NSSet *before = [NSSet setWithArray:_services];
  NSMutableArray *kept = [NSMutableArray array];

  for (GWNetworkService *service in _services) {
    if ((service.source & source) == 0) {
      [kept addObject:service];
    }
  }
  [_services setArray:kept];
  for (GWNetworkService *service in services) {
    [self addService:service];
  }
  return ![[NSSet setWithArray:_services] isEqual:before];
}

/* Two findings are one host when they share an address or a name key. */
static BOOL Matches(NSMutableArray *group, GWNetworkService *service)
{
  for (GWNetworkService *member in group) {
    if (member.address != nil && [member.address isEqual:service.address]) {
      return YES;
    }
    NSArray *mine = @[ member.name ?: @"", member.host ?: @"" ];
    NSArray *theirs = @[ service.name ?: @"", service.host ?: @"" ];
    for (NSString *a in mine) {
      for (NSString *b in theirs) {
        if ([a length] > 0 && [GWNetworkHostKey(a) isEqual:GWNetworkHostKey(b)]) {
          return YES;
        }
      }
    }
  }
  return NO;
}

- (NSArray *)hosts
{
  NSMutableArray *groups = [NSMutableArray array];
  NSMutableArray *hosts = [NSMutableArray array];

  for (GWNetworkService *service in _services) {
    NSMutableArray *found = nil;
    for (NSMutableArray *group in groups) {
      if (Matches(group, service)) {
        found = group;
        break;
      }
    }
    if (found == nil) {
      found = [NSMutableArray array];
      [groups addObject:found];
    }
    [found addObject:service];
  }
  for (NSArray *group in groups) {
    GWNetworkHost *host = [[GWNetworkHost alloc] init];
    GWNetworkService *namer = nil;
    NSMutableDictionary *byProtocol = [NSMutableDictionary dictionary];
    GWNetworkSource sources = 0;
    for (GWNetworkService *service in group) {
      sources |= service.source;
      if (namer == nil || NameRank(service.source) < NameRank(namer.source)) {
        namer = service;
      }
      if (host.address == nil && service.address != nil) {
        host.address = service.address;
      }
      if (host.host == nil && service.host != nil) {
        host.host = service.host;
      }
      if (host.model == nil && service.model != nil) {
        host.model = service.model;
      }
      if (host.workgroup == nil && service.workgroup != nil) {
        host.workgroup = service.workgroup;
      }
      if (service.protocol == GWNetworkProtocolPrinting) {
        host.prints = YES;
      }
    }
    /* One service per protocol, the best named one, carrying what the
     * group knows of the address and the DNS name. */
    for (GWNetworkService *service in group) {
      GWNetworkService *held = [byProtocol objectForKey:@(service.protocol)];
      if (!GWNetworkProtocolIsFileService(service.protocol)) {
        continue;
      }
      if (held == nil || NameRank(service.source) < NameRank(held.source)) {
        [byProtocol setObject:service forKey:@(service.protocol)];
      }
    }
    NSMutableArray *services = [NSMutableArray array];
    for (NSNumber *protocol in
         [[byProtocol allKeys] sortedArrayUsingSelector:@selector(compare:)]) {
      GWNetworkService *service = [byProtocol objectForKey:protocol];
      [services addObject:[GWNetworkService serviceWithName:namer.name
                                                       host:service.host ?: host.host
                                                    address:service.address ?: host.address
                                                   protocol:service.protocol
                                                       port:service.port
                                                     source:service.source]];
    }
    /* A host that only describes itself is no server (S-NET-111). */
    if ([services count] == 0 && !host.prints) {
      continue;
    }
    host.name = namer.name ?: (host.address ?: @"");
    host.sources = sources;
    host.services = services;
    [hosts addObject:host];
  }
  [hosts sortUsingComparator:^NSComparisonResult(GWNetworkHost *a, GWNetworkHost *b) {
    return [a.name caseInsensitiveCompare:b.name];
  }];
  return hosts;
}

@end

#pragma mark Rounds (S-NET-005)

@implementation GWSMBRoundPlanner {
  NSTimeInterval _lastStart;
  BOOL _started;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _minimumSpacing = 45;
    _period = 300;
  }
  return self;
}

- (NSTimeInterval)requestAt:(NSTimeInterval)now
{
  if (_pending) {
    return -1;
  }
  _pending = YES;
  if (_started && now - _lastStart < _minimumSpacing) {
    return _lastStart + _minimumSpacing;
  }
  return now;
}

- (void)roundStartedAt:(NSTimeInterval)now
{
  _pending = NO;
  _started = YES;
  _lastStart = now;
}

- (NSTimeInterval)nextPeriodicRound
{
  return _lastStart + _period;
}

@end

#pragma mark Server addresses (S-NET-202, S-NET-203)

@implementation GWServerAddress {
  NSString *_displayName; /* the name discovery gave the host */
}

static BOOL Unsafe(NSString *value, BOOL allowSlash)
{
  /* S-NET-203: refused, never escaped. */
  NSMutableCharacterSet *bad = [NSMutableCharacterSet controlCharacterSet];
  [bad addCharactersInString:@"\"'`\\,"];
  if (!allowSlash) {
    [bad addCharactersInString:@"/"];
  }
  return [value rangeOfCharacterFromSet:bad].location != NSNotFound || [value hasPrefix:@"-"];
}

static void Fail(NSString **error, NSString *message)
{
  if (error != NULL) {
    *error = message;
  }
}

+ (instancetype)addressWithString:(NSString *)text error:(NSString **)error
{
  static NSDictionary *schemes;
  NSString *rest =
      [text stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  NSString *scheme = @"smb";
  NSRange separator = [rest rangeOfString:@"://"];
  GWServerAddress *address = [[GWServerAddress alloc] init];
  NSRange slash, at, colon;
  NSString *authority;

  if (schemes == nil) {
    schemes = @{
      @"smb" : @(GWNetworkProtocolSMB),
      @"cifs" : @(GWNetworkProtocolSMB),
      @"sftp" : @(GWNetworkProtocolSFTP),
      @"ssh" : @(GWNetworkProtocolSFTP),
      @"dav" : @(GWNetworkProtocolWebDAV),
      @"http" : @(GWNetworkProtocolWebDAV),
      @"webdav" : @(GWNetworkProtocolWebDAV),
      @"davs" : @(GWNetworkProtocolWebDAVS),
      @"https" : @(GWNetworkProtocolWebDAVS),
      @"webdavs" : @(GWNetworkProtocolWebDAVS)
    };
  }
  if (separator.location != NSNotFound) {
    scheme = [[rest substringToIndex:separator.location] lowercaseString];
    rest = [rest substringFromIndex:NSMaxRange(separator)];
  }
  if ([schemes objectForKey:scheme] == nil) {
    Fail(error,
         [NSString stringWithFormat:GWLocalized(@"Servers of the kind \"%@\" are not supported.",
                                                @"address refusal"),
                                    scheme]);
    return nil;
  }
  address->_protocol = [[schemes objectForKey:scheme] integerValue];
  slash = [rest rangeOfString:@"/"];
  authority = slash.location == NSNotFound ? rest : [rest substringToIndex:slash.location];
  address->_path = slash.location == NSNotFound ? @"" : [rest substringFromIndex:slash.location];
  while ([address->_path hasSuffix:@"/"]) {
    address->_path = [address->_path substringToIndex:[address->_path length] - 1];
  }
  at = [authority rangeOfString:@"@" options:NSBackwardsSearch];
  if (at.location != NSNotFound) {
    NSString *user = [authority substringToIndex:at.location];
    if ([user rangeOfString:@":"].location != NSNotFound) {
      /* It would be kept with the recent servers. */
      Fail(error, GWLocalized(@"Type the password when asked for it, not in the address.",
                              @"address refusal"));
      return nil;
    }
    address->_user = [user stringByRemovingPercentEncoding] ?: user;
    authority = [authority substringFromIndex:NSMaxRange(at)];
  }
  NSString *port = nil;
  if ([authority hasPrefix:@"["]) {
    /* An IPv6 host: its colons are not the port's. */
    NSRange close = [authority rangeOfString:@"]"];
    NSString *after =
        close.location == NSNotFound ? nil : [authority substringFromIndex:NSMaxRange(close)];
    if (close.location == NSNotFound || ([after length] > 0 && ![after hasPrefix:@":"])) {
      Fail(error, GWLocalized(@"The address contains characters that cannot be used.",
                              @"address refusal"));
      return nil;
    }
    port = [after length] > 0 ? [after substringFromIndex:1] : nil;
    authority = [authority substringWithRange:NSMakeRange(1, close.location - 1)];
  }
  else {
    colon = [authority rangeOfString:@":" options:NSBackwardsSearch];
    if (colon.location != NSNotFound) {
      port = [authority substringFromIndex:NSMaxRange(colon)];
      authority = [authority substringToIndex:colon.location];
    }
  }
  if ([port length] > 0) {
    NSScanner *scanner = [NSScanner scannerWithString:port];
    NSInteger value = 0;
    if (![scanner scanInteger:&value] || ![scanner isAtEnd] || value <= 0 || value > 65535 ||
        [port hasPrefix:@"+"] || [port hasPrefix:@"-"]) {
      Fail(error, GWLocalized(@"The port of the address is not valid.", @"address refusal"));
      return nil;
    }
    address->_port = value;
  }
  address->_host = authority;
  if ([address->_host length] == 0) {
    Fail(error, GWLocalized(@"The address names no server.", @"address refusal"));
    return nil;
  }
  if (Unsafe(address->_host, NO) || (address->_user != nil && Unsafe(address->_user, NO)) ||
      Unsafe(address->_path, YES) || [address->_host rangeOfString:@" "].location != NSNotFound) {
    Fail(error,
         GWLocalized(@"The address contains characters that cannot be used.", @"address refusal"));
    return nil;
  }
  return address;
}

+ (instancetype)addressWithService:(GWNetworkService *)service
{
  GWServerAddress *address = [[GWServerAddress alloc] init];

  address->_protocol = service.protocol;
  address->_host = [service.host ?: (service.address ?: service.name) copy];
  address->_address = [service.address copy];
  address->_port = service.port;
  address->_path = @"";
  address->_displayName = [service.name copy];
  return address;
}

- (NSString *)share
{
  NSArray *parts = [_path pathComponents];
  for (NSString *part in parts) {
    if (![part isEqual:@"/"]) {
      return part;
    }
  }
  return nil;
}

- (GWServerAddress *)copyWithUser:(NSString *)user path:(NSString *)path
{
  GWServerAddress *address = [[GWServerAddress alloc] init];

  address->_protocol = _protocol;
  address->_user = [user copy];
  address->_host = [_host copy];
  address->_address = [_address copy];
  address->_port = _port;
  address->_path = [path copy];
  address->_displayName = [_displayName copy];
  return address;
}

- (instancetype)addressWithShare:(NSString *)share
{
  return [self copyWithUser:_user path:[@"/" stringByAppendingString:share]];
}

- (instancetype)addressWithUser:(NSString *)user
{
  return [self copyWithUser:user path:_path];
}

- (instancetype)addressNamed:(NSString *)name reachedAt:(NSString *)ipv4
{
  GWServerAddress *address = [self copyWithUser:_user path:_path];
  address->_address = [ipv4 copy];
  address->_displayName = [name copy];
  return address;
}

- (NSString *)URLString
{
  NSMutableString *url =
      [NSMutableString stringWithFormat:@"%@://", GWNetworkSchemeOfProtocol(_protocol)];

  if (_user != nil) {
    [url appendFormat:@"%@@", _user];
  }
  [url appendString:[_host rangeOfString:@":"].location != NSNotFound
                        ? [NSString stringWithFormat:@"[%@]", _host]
                        : _host];
  if (_port > 0) {
    [url appendFormat:@":%ld", (long)_port];
  }
  [url appendString:_path];
  return url;
}

- (NSString *)displayName
{
  if ([_path length] > 0 && ![_path isEqual:@"/"]) {
    return [_path lastPathComponent];
  }
  return _displayName ?: _host;
}

- (NSString *)serverName
{
  /* The port each protocol listens on unless told otherwise. */
  static const NSInteger defaults[] = { 445, 22, 443, 80 };
  NSString *name = _displayName ?: _host;

  if (_port <= 0 || (_protocol <= GWNetworkProtocolWebDAV && _port == defaults[_protocol])) {
    return name;
  }
  return [NSString
      stringWithFormat:[name rangeOfString:@":"].location != NSNotFound ? @"[%@]:%ld" : @"%@:%ld",
                       name, (long)_port];
}

@end

#pragma mark Links (S-NET-206)

GWLinkRoute GWRouteOfLink(NSString *link, NSString **text, NSString **error)
{
  NSString *trimmed =
      [link stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
  GWServerAddress *address;

  if (text != NULL) {
    *text = nil;
  }
  if ([trimmed rangeOfString:@"sftp://" options:NSAnchoredSearch | NSCaseInsensitiveSearch]
          .length == 0) {
    return GWLinkRouteElsewhere;
  }
  address = [GWServerAddress addressWithString:trimmed error:error];
  if (address == nil) {
    return GWLinkRouteRefused;
  }
  if (text != NULL) {
    /* A folder named with a slash after it is shown as the link has it. */
    BOOL slash = [address.path length] > 0 && [trimmed hasSuffix:@"/"];
    *text = slash ? [[address URLString] stringByAppendingString:@"/"] : [address URLString];
  }
  return GWLinkRouteConnectDialog;
}

#pragma mark The Network folder (S-NET-101 to S-NET-103, S-NET-111, S-NET-112)

NSString *const GWNetworkHostsDidChangeNotification = @"GWNetworkHostsDidChange";

/* What one entry stands for. */
@interface GWNetworkEntry : NSObject
@property (nonatomic) GWNetworkEntryKind entryKind;
@property (nonatomic) GWNetworkDeviceKind device;
@property (nonatomic, copy) NSArray *services; /* URLs, preferred first */
@property (nonatomic, copy) NSString *address;
@property (nonatomic, copy) NSString *URL; /* a share's */
@end

@implementation GWNetworkEntry

- (BOOL)isEqual:(id)other
{
  GWNetworkEntry *entry = other;
  return [other isKindOfClass:[GWNetworkEntry class]] && _entryKind == entry.entryKind &&
         _device == entry.device && Same(_services, entry.services) &&
         Same(_address, entry.address) && Same(_URL, entry.URL);
}

- (NSUInteger)hash
{
  return (NSUInteger)_entryKind ^ [_URL hash];
}

@end

@implementation GWNetworkFolder {
  /* Standardized path -> GWNetworkEntry. */
  NSMutableDictionary *_entries;
}

- (instancetype)initWithPath:(NSString *)path
{
  self = [super init];
  if (self != nil) {
    _path = [[path stringByStandardizingPath] copy];
    _entries = [NSMutableDictionary dictionary];
  }
  return self;
}

+ (instancetype)sharedFolder
{
  static GWNetworkFolder *shared;
  if (shared == nil) {
    shared = [[GWNetworkFolder alloc] initWithPath:[self defaultPath]];
  }
  return shared;
}

+ (NSString *)defaultPath
{
  return [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"WorkspaceNext-%u/Network",
                                                                (unsigned)getuid()]];
}

static NSString *EntryName(NSString *title)
{
  /* Not a colon: GNUstep reads "a:" at the start of a path as a drive. */
  NSString *name = [title stringByReplacingOccurrencesOfString:@"/" withString:@"-"];
  if ([name length] == 0 || [name hasPrefix:@"."]) {
    name = [@"_" stringByAppendingString:name ?: @""];
  }
  return name;
}

static GWNetworkEntry *HostEntry(GWNetworkHost *host)
{
  GWNetworkEntry *entry = [[GWNetworkEntry alloc] init];
  NSMutableArray *urls = [NSMutableArray array];
  for (GWNetworkService *service in host.services) {
    [urls addObject:[service URLString]];
  }
  entry.entryKind = GWNetworkEntryHost;
  entry.device = [host deviceKind];
  entry.services = urls;
  entry.address = host.address;
  return entry;
}

/* Makes the folders of wanted (path -> entry) exist under parent, removes
 * the entries of that kind that are not wanted any more, and records them.
 * Folders hold no file of their own; an unchanged one is left alone. */
- (BOOL)makeEntries:(NSDictionary *)wanted under:(NSString *)parent kinds:(NSArray *)kinds
{
  NSFileManager *files = [NSFileManager defaultManager];
  BOOL changed = NO;

  [files createDirectoryAtPath:parent withIntermediateDirectories:YES attributes:nil error:NULL];
  for (NSString *path in [_entries allKeys]) {
    GWNetworkEntry *entry = [_entries objectForKey:path];
    if (![[path stringByDeletingLastPathComponent] isEqual:parent] ||
        ![kinds containsObject:@(entry.entryKind)] || [wanted objectForKey:path] != nil) {
      continue;
    }
    [self forgetEntriesUnder:path];
    [files removeItemAtPath:path error:NULL];
    changed = YES;
  }
  for (NSString *path in wanted) {
    GWNetworkEntry *entry = [wanted objectForKey:path];
    GWNetworkEntry *held = [_entries objectForKey:path];
    BOOL folder = NO;
    BOOL repaint = held == nil || held.entryKind != entry.entryKind || held.device != entry.device;
    if (![held isEqual:entry]) {
      [_entries setObject:entry forKey:path];
      changed = YES;
    }
    if (![files fileExistsAtPath:path isDirectory:&folder] || !folder) {
      [files removeItemAtPath:path error:NULL];
      [files createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:NULL];
      changed = YES;
      repaint = YES;
    }
    if (repaint) {
      [self paintEntry:path];
    }
  }
  return changed;
}

/* The name the toolkit looks for in a folder for the folder's picture. */
static NSString *const FolderPictureName = @".dir.tiff";

- (void)paintEntry:(NSString *)path
{
  GWNetworkEntry *entry = [_entries objectForKey:path];
  NSData *picture = _pictureProvider != nil ? _pictureProvider(entry.entryKind, entry.device) : nil;
  NSString *file = [path stringByAppendingPathComponent:FolderPictureName];

  if (picture != nil) {
    [picture writeToFile:file atomically:YES];
  }
  else {
    [[NSFileManager defaultManager] removeItemAtPath:file error:NULL];
  }
}

- (void)forgetEntriesUnder:(NSString *)path
{
  NSString *prefix = [path stringByAppendingString:@"/"];
  for (NSString *key in [_entries allKeys]) {
    if ([key isEqual:path] || [key hasPrefix:prefix]) {
      [_entries removeObjectForKey:key];
    }
  }
}

- (BOOL)showHosts:(NSArray *)hosts
{
  NSFileManager *files = [NSFileManager defaultManager];
  NSMutableDictionary *top = [NSMutableDictionary dictionary];
  NSMutableDictionary *groups = [NSMutableDictionary dictionary];
  BOOL changed;

  [files createDirectoryAtPath:_path withIntermediateDirectories:YES attributes:nil error:NULL];
  for (GWNetworkHost *host in hosts) {
    NSString *group = [host.workgroup uppercaseString];
    [top setObject:HostEntry(host)
            forKey:[_path stringByAppendingPathComponent:EntryName(host.name)]];
    if ([group length] > 0) {
      NSMutableArray *members = [groups objectForKey:group];
      if (members == nil) {
        members = [NSMutableArray array];
        [groups setObject:members forKey:group];
      }
      [members addObject:host];
    }
  }
  /* S-NET-102: one workgroup holds every server anyway; a folder for each
   * is worth showing only once there are several. */
  if ([groups count] < 2) {
    [groups removeAllObjects];
  }
  for (NSString *group in groups) {
    GWNetworkEntry *entry = [[GWNetworkEntry alloc] init];
    entry.entryKind = GWNetworkEntryWorkgroup;
    NSString *path = [_path stringByAppendingPathComponent:EntryName(group)];
    /* A server named like its workgroup keeps its place. */
    if ([top objectForKey:path] == nil) {
      [top setObject:entry forKey:path];
    }
  }
  changed = [self makeEntries:top
                        under:_path
                        kinds:@[ @(GWNetworkEntryHost), @(GWNetworkEntryWorkgroup) ]];
  for (NSString *group in groups) {
    NSString *folder = [_path stringByAppendingPathComponent:EntryName(group)];
    NSMutableDictionary *members = [NSMutableDictionary dictionary];
    if ([[_entries objectForKey:folder] entryKind] != GWNetworkEntryWorkgroup) {
      continue;
    }
    for (GWNetworkHost *host in [groups objectForKey:group]) {
      [members setObject:HostEntry(host)
                  forKey:[folder stringByAppendingPathComponent:EntryName(host.name)]];
    }
    changed = [self makeEntries:members under:folder kinds:@[ @(GWNetworkEntryHost) ]] || changed;
  }
  /* Anything else in the folder (an earlier session's entries) goes. */
  for (NSString *name in [files contentsOfDirectoryAtPath:_path error:NULL]) {
    NSString *path = [_path stringByAppendingPathComponent:name];
    if ([_entries objectForKey:path] == nil) {
      [files removeItemAtPath:path error:NULL];
      changed = YES;
    }
  }
  return changed;
}

- (BOOL)showShares:(NSArray *)names ofHost:(NSString *)host
{
  NSString *standard = [host stringByStandardizingPath];
  GWNetworkEntry *server = [_entries objectForKey:standard];
  NSMutableDictionary *wanted = [NSMutableDictionary dictionary];

  if (server.entryKind != GWNetworkEntryHost) {
    return NO;
  }
  for (NSString *name in names) {
    GWServerAddress *address = nil;
    GWNetworkEntry *entry = [[GWNetworkEntry alloc] init];
    NSString *url = [name hasPrefix:@"sftp://"] ? name : nil;
    NSString *title = name;
    if (url != nil) {
      /* The home folder of an SFTP server, named after its server. */
      address = [GWServerAddress addressWithString:url error:NULL];
      title = GWLocalized(@"Home", @"the home folder of an SFTP server");
    }
    else {
      for (NSString *service in server.services) {
        if ([service hasPrefix:@"smb://"]) {
          url = [NSString stringWithFormat:@"%@/%@", service, name];
          break;
        }
      }
    }
    if (url == nil || (address == nil && [url hasPrefix:@"sftp://"])) {
      continue;
    }
    entry.entryKind = GWNetworkEntryShare;
    entry.address = server.address;
    entry.URL = url;
    [wanted setObject:entry forKey:[standard stringByAppendingPathComponent:EntryName(title)]];
  }
  return [self makeEntries:wanted under:standard kinds:@[ @(GWNetworkEntryShare) ]];
}

- (GWNetworkEntry *)entryAtPath:(NSString *)path
{
  return path != nil ? [_entries objectForKey:[path stringByStandardizingPath]] : nil;
}

- (BOOL)isEntry:(NSString *)path
{
  return [self entryAtPath:path] != nil;
}

- (GWNetworkEntryKind)kindOfEntry:(NSString *)path
{
  return [[self entryAtPath:path] entryKind];
}

- (GWNetworkDeviceKind)deviceKindOfEntry:(NSString *)path
{
  GWNetworkEntry *entry = [self entryAtPath:path];
  return entry.entryKind == GWNetworkEntryHost ? entry.device : GWNetworkDeviceComputer;
}

- (NSString *)hostOfEntry:(NSString *)path
{
  NSString *standard = [path stringByStandardizingPath];
  switch ([self kindOfEntry:standard]) {
    case GWNetworkEntryHost:
      return standard;
    case GWNetworkEntryShare:
      return [standard stringByDeletingLastPathComponent];
    default:
      return nil;
  }
}

- (NSArray *)hostEntries
{
  NSMutableArray *hosts = [NSMutableArray array];
  for (NSString *path in _entries) {
    if ([[path stringByDeletingLastPathComponent] isEqual:_path] &&
        [[_entries objectForKey:path] entryKind] == GWNetworkEntryHost) {
      [hosts addObject:path];
    }
  }
  [hosts sortUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
    return [[a lastPathComponent] caseInsensitiveCompare:[b lastPathComponent]];
  }];
  return hosts;
}

- (NSString *)addressOfEntry:(NSString *)path
{
  return [[self entryAtPath:[self hostOfEntry:path]] address];
}

- (NSArray *)servicesOfEntry:(NSString *)path
{
  NSString *host = [self hostOfEntry:path];
  return host != nil ? [[self entryAtPath:host] services] : nil;
}

- (NSString *)URLOfShare:(NSString *)path
{
  GWNetworkEntry *entry = [self entryAtPath:path];
  return entry.entryKind == GWNetworkEntryShare ? entry.URL : nil;
}

@end
