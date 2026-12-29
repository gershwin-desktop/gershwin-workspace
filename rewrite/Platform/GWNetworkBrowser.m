/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Discovery (S-NET-001 to S-NET-009), written from the NSNetServiceBrowser
 * and NSNetService reference, the Avahi client documentation and connect(2).
 * The browser thread owns the merged list; probe rounds block, so each runs
 * on a thread of its own and hands its findings back. */

#import "GWNetwork.h"
#import "NBNSProbe.h"
#import "WSDiscoveryProbe.h"

#import <AppKit/NSApplication.h> /* the modal run loop modes */

#if !defined(_WIN32)
#include <arpa/inet.h>
#include <errno.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <sys/select.h>
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>
#endif

static NSInteger DefaultPort(GWNetworkProtocol protocol)
{
  switch (protocol) {
    case GWNetworkProtocolSMB:
      return 445;
    case GWNetworkProtocolSFTP:
      return 22;
    case GWNetworkProtocolWebDAVS:
      return 443;
    case GWNetworkProtocolWebDAV:
      return 80;
    case GWNetworkProtocolPrinting:
      return 631;
    case GWNetworkProtocolDeviceInfo:
      return 0;
  }
  return 445;
}

/* S-NET-002: does anything accept a connection at address and port within
 * a second?  Non-blocking, so a silent host cannot stall the caller. */
static BOOL Answers(NSString *address, NSInteger port)
{
#if defined(_WIN32)
  return NO;
#else
  struct sockaddr_in target;
  int fd, flags, error = 0;
  socklen_t length = sizeof(error);
  fd_set writable;
  struct timeval timeout = { 1, 0 };
  BOOL answered = NO;

  memset(&target, 0, sizeof(target));
  target.sin_family = AF_INET;
  target.sin_port = htons((uint16_t)port);
  if (address == nil || inet_pton(AF_INET, [address UTF8String], &target.sin_addr) != 1) {
    return NO;
  }
  fd = socket(AF_INET, SOCK_STREAM, 0);
  if (fd < 0) {
    return NO;
  }
  flags = fcntl(fd, F_GETFL, 0);
  fcntl(fd, F_SETFL, flags | O_NONBLOCK);
  if (connect(fd, (struct sockaddr *)&target, sizeof(target)) == 0) {
    answered = YES;
  }
  else if (errno == EINPROGRESS) {
    FD_ZERO(&writable);
    FD_SET(fd, &writable);
    if (select(fd + 1, NULL, &writable, NULL, &timeout) > 0 &&
        getsockopt(fd, SOL_SOCKET, SO_ERROR, &error, &length) == 0 && error == 0) {
      answered = YES;
    }
  }
  close(fd);
  return answered;
#endif
}

static NSArray *MainModes(void)
{
  return @[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode, NSEventTrackingRunLoopMode ];
}

static NSDictionary *ProtocolsByType(void)
{
  return @{
    @"_smb._tcp." : @(GWNetworkProtocolSMB),
    @"_sftp-ssh._tcp." : @(GWNetworkProtocolSFTP),
    @"_webdavs._tcp." : @(GWNetworkProtocolWebDAVS),
    @"_webdav._tcp." : @(GWNetworkProtocolWebDAV),
    /* S-NET-111: what a host is, for its picture. */
    @"_ipp._tcp." : @(GWNetworkProtocolPrinting),
    @"_printer._tcp." : @(GWNetworkProtocolPrinting),
    @"_device-info._tcp." : @(GWNetworkProtocolDeviceInfo)
  };
}

@interface GWNetworkBrowser () <NSNetServiceBrowserDelegate, NSNetServiceDelegate>
@end

@implementation GWNetworkBrowser {
  void (^_handler)(NSArray *hosts);
  NSThread *_thread;
  NSPort *_port;
  NSTimeInterval _delay;
  volatile BOOL _stopped;

  /* Touched on the browser thread only. */
  GWNetworkHostList *_list;
  GWSMBRoundPlanner *_planner;
  NSMutableArray *_browsers;
  NSMutableArray *_resolving;
  NSMutableDictionary *_found; /* "type/name" -> GWNetworkService */
  NSTimer *_roundTimer;
  BOOL _roundRunning;
  BOOL _firstRoundDone;
}

- (instancetype)initWithHandler:(void (^)(NSArray *hosts))handler
{
  self = [super init];
  if (self != nil) {
    _handler = [handler copy];
    _planner = [[GWSMBRoundPlanner alloc] init];
    _browsers = [NSMutableArray array];
    _resolving = [NSMutableArray array];
    _found = [NSMutableDictionary dictionary];
  }
  return self;
}

+ (BOOL)mDNSAvailable
{
#if defined(_WIN32)
  return NO;
#else
  NSArray *sockets = nil;
#if defined(GS_USE_AVAHI) && GS_USE_AVAHI
  /* S-NET-004: the Avahi backend aborts the process when it browses
   * without its daemon, so the daemon must be listening first. */
  sockets = @[ @"/run/avahi-daemon/socket", @"/var/run/avahi-daemon/socket" ];
#elif defined(GS_USE_MDNS) && GS_USE_MDNS
  sockets = @[ @"/var/run/mdnsd", @"/var/run/mDNSResponder", @"/run/mdnsd" ];
#endif
  if (NSClassFromString(@"NSNetServiceBrowser") == Nil) {
    return NO;
  }
  for (NSString *path in sockets) {
    struct sockaddr_un address;
    int fd = socket(AF_UNIX, SOCK_STREAM, 0);
    BOOL listening;
    if (fd < 0) {
      continue;
    }
    memset(&address, 0, sizeof(address));
    address.sun_family = AF_UNIX;
    strncpy(address.sun_path, [path fileSystemRepresentation], sizeof(address.sun_path) - 1);
    listening = connect(fd, (struct sockaddr *)&address, sizeof(address)) == 0;
    close(fd);
    if (listening) {
      return YES;
    }
  }
  return NO;
#endif
}

#pragma mark Thread (S-NET-001)

- (void)startAfterDelay:(NSTimeInterval)delay
{
  if (_thread != nil) {
    return;
  }
  _delay = delay;
  _thread = [[NSThread alloc] initWithTarget:self selector:@selector(threadMain) object:nil];
  [_thread setName:@"GWNetworkBrowser"];
  [_thread start];
}

- (void)stop
{
  _stopped = YES;
  if (_thread != nil && _port != nil) {
    [self performSelector:@selector(stopOnThread) onThread:_thread withObject:nil waitUntilDone:NO];
  }
}

- (void)stopOnThread
{
  for (NSNetServiceBrowser *browser in _browsers) {
    [browser stop];
  }
  [_browsers removeAllObjects];
  [_roundTimer invalidate];
  _roundTimer = nil;
}

- (void)threadMain
{
  @autoreleasepool {
    NSRunLoop *loop = [NSRunLoop currentRunLoop];
    /* A run loop with no source returns at once; the port keeps it. */
    _port = [NSPort port];
    [loop addPort:_port forMode:NSDefaultRunLoopMode];
    _list =
        [[GWNetworkHostList alloc] initWithLocalAddresses:[NBNSProbe localIPv4Addresses]
                                                localName:[[NSProcessInfo processInfo] hostName]];
    [NSTimer scheduledTimerWithTimeInterval:_delay
                                     target:self
                                   selector:@selector(begin:)
                                   userInfo:nil
                                    repeats:NO];
    while (!_stopped) {
      @autoreleasepool {
        /* -stop wakes the loop with a message to this thread: no need to
         * look at the flag every few seconds (S-DOCK-072). */
        [loop runMode:NSDefaultRunLoopMode beforeDate:[NSDate distantFuture]];
      }
    }
    [self stopOnThread];
    [loop removePort:_port forMode:NSDefaultRunLoopMode];
  }
}

- (void)begin:(NSTimer *)timer
{
  /* S-NET-002: the remembered hosts first, checked on a thread of their
   * own, then mDNS and the first round. */
  NSArray *cached = [self cachedServices];
  if ([cached count] > 0) {
    [NSThread detachNewThreadSelector:@selector(checkCached:) toTarget:self withObject:cached];
  }
  [self startMDNSIfAvailable];
  [self requestRound];
}

- (void)publish
{
  NSArray *hosts = [_list hosts];
  [self saveCache:hosts];
  if (_handler != nil && !_stopped) {
    [self performSelectorOnMainThread:@selector(deliver:)
                           withObject:hosts
                        waitUntilDone:NO
                                modes:MainModes()];
  }
}

- (void)deliver:(NSArray *)hosts
{
  if (!_stopped) {
    _handler(hosts);
  }
}

#pragma mark The cache (S-NET-002)

- (NSArray *)cachedServices
{
  NSArray *stored = _cachePath != nil ? [NSArray arrayWithContentsOfFile:_cachePath] : nil;
  NSMutableArray *services = [NSMutableArray array];

  for (NSDictionary *entry in stored) {
    if (![entry isKindOfClass:[NSDictionary class]] || [entry objectForKey:@"address"] == nil) {
      continue;
    }
    [services
        addObject:[GWNetworkService serviceWithName:[entry objectForKey:@"name"]
                                               host:[entry objectForKey:@"host"]
                                            address:[entry objectForKey:@"address"]
                                           protocol:[[entry objectForKey:@"protocol"] integerValue]
                                               port:[[entry objectForKey:@"port"] integerValue]
                                             source:GWNetworkSourceCache]];
  }
  return services;
}

- (void)saveCache:(NSArray *)hosts
{
  NSMutableArray *entries = [NSMutableArray array];

  if (_cachePath == nil) {
    return;
  }
  for (GWNetworkHost *host in hosts) {
    for (GWNetworkService *service in host.services) {
      NSMutableDictionary *entry = [NSMutableDictionary dictionary];
      if (service.address == nil) {
        continue;
      }
      [entry setObject:host.name forKey:@"name"];
      [entry setObject:service.address forKey:@"address"];
      [entry setObject:@(service.protocol) forKey:@"protocol"];
      [entry setObject:@(service.port) forKey:@"port"];
      if (service.host != nil) {
        [entry setObject:service.host forKey:@"host"];
      }
      [entries addObject:entry];
    }
  }
  [[NSFileManager defaultManager]
            createDirectoryAtPath:[_cachePath stringByDeletingLastPathComponent]
      withIntermediateDirectories:YES
                       attributes:nil
                            error:NULL];
  [entries writeToFile:_cachePath atomically:YES];
}

- (void)checkCached:(NSArray *)services
{
  @autoreleasepool {
    NSMutableArray *alive = [NSMutableArray array];
    for (GWNetworkService *service in services) {
      if (_stopped) {
        return;
      }
      if (Answers(service.address,
                  service.port > 0 ? service.port : DefaultPort(service.protocol))) {
        [alive addObject:service];
      }
    }
    [self performSelector:@selector(cachedChecked:)
                 onThread:_thread
               withObject:alive
            waitUntilDone:NO];
  }
}

- (void)cachedChecked:(NSArray *)alive
{
  /* Once a round has run, its findings are the truth. */
  if (!_firstRoundDone && [_list replaceServicesOfSource:GWNetworkSourceCache with:alive]) {
    [self publish];
  }
}

#pragma mark mDNS (S-NET-003, S-NET-004)

- (void)startMDNSIfAvailable
{
  if ([_browsers count] > 0 || ![[self class] mDNSAvailable]) {
    return;
  }
  for (NSString *type in ProtocolsByType()) {
    @try {
      NSNetServiceBrowser *browser = [[NSNetServiceBrowser alloc] init];
      [browser setDelegate:self];
      [browser scheduleInRunLoop:[NSRunLoop currentRunLoop] forMode:NSDefaultRunLoopMode];
      [browser searchForServicesOfType:type inDomain:@"local."];
      [_browsers addObject:browser];
    }
    @catch (NSException *exception) {
      /* The daemon went away between the check and the call. */
      NSLog(@"WorkspaceNext: mDNS browsing failed: %@", [exception reason]);
    }
  }
}

static NSString *FoundKey(NSNetService *service)
{
  return [NSString stringWithFormat:@"%@/%@", [service type], [service name]];
}

- (void)netServiceBrowser:(NSNetServiceBrowser *)browser
           didFindService:(NSNetService *)service
               moreComing:(BOOL)moreComing
{
  [service setDelegate:self];
  [_resolving addObject:service];
  @try {
    [service scheduleInRunLoop:[NSRunLoop currentRunLoop] forMode:NSDefaultRunLoopMode];
    [service resolveWithTimeout:5];
  }
  @catch (NSException *exception) {
    [_resolving removeObject:service];
  }
  /* S-NET-005: hosts that never announce show up in the round that an
   * announcement asks for. */
  [self requestRound];
}

- (void)netServiceBrowser:(NSNetServiceBrowser *)browser
         didRemoveService:(NSNetService *)service
               moreComing:(BOOL)moreComing
{
  GWNetworkService *found = [_found objectForKey:FoundKey(service)];
  if (found != nil) {
    [_found removeObjectForKey:FoundKey(service)];
    if ([_list removeService:found]) {
      [self publish];
    }
  }
}

static NSString *IPv4Of(NSArray *addresses)
{
#if !defined(_WIN32)
  for (NSData *data in addresses) {
    const struct sockaddr *address = [data bytes];
    if ([data length] >= sizeof(struct sockaddr_in) && address->sa_family == AF_INET) {
      char text[INET_ADDRSTRLEN];
      const struct sockaddr_in *v4 = (const struct sockaddr_in *)address;
      if (inet_ntop(AF_INET, &v4->sin_addr, text, sizeof(text)) != NULL) {
        return [NSString stringWithUTF8String:text];
      }
    }
  }
#endif
  return nil;
}

/* The model a host's device description names (its "model" TXT key). */
static NSString *ModelOf(NSNetService *service)
{
  NSData *record = [service TXTRecordData];
  NSData *model = record != nil
                      ? [[NSNetService dictionaryFromTXTRecordData:record] objectForKey:@"model"]
                      : nil;
  if (![model isKindOfClass:[NSData class]] || [model length] == 0) {
    return nil;
  }
  return [[NSString alloc] initWithData:model encoding:NSUTF8StringEncoding];
}

- (void)netServiceDidResolveAddress:(NSNetService *)service
{
  NSNumber *protocol = [ProtocolsByType() objectForKey:[service type]];
  NSInteger port = [service port];
  GWNetworkService *found;

  [_resolving removeObject:service];
  if (protocol == nil) {
    return;
  }
  if (port == DefaultPort([protocol integerValue])) {
    port = 0;
  }
  found = [GWNetworkService serviceWithName:[service name]
                                       host:[service hostName]
                                    address:IPv4Of([service addresses])
                                   protocol:[protocol integerValue]
                                       port:port
                                     source:GWNetworkSourceMDNS];
  if ([protocol integerValue] == GWNetworkProtocolDeviceInfo) {
    found = [found serviceWithModel:ModelOf(service) workgroup:nil];
  }
  [_found setObject:found forKey:FoundKey(service)];
  /* S-NET-008: dropped by the list when it is this machine. */
  if ([_list addService:found]) {
    [self publish];
  }
}

- (void)netService:(NSNetService *)service didNotResolve:(NSDictionary *)errors
{
  [_resolving removeObject:service];
}

#pragma mark SMB rounds (S-NET-003, S-NET-005, S-NET-006)

- (void)requestRound
{
  NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
  NSTimeInterval when = [_planner requestAt:now];

  if (when < 0) {
    return;
  }
  [_roundTimer invalidate];
  _roundTimer = [NSTimer scheduledTimerWithTimeInterval:MAX(0.0, when - now)
                                                 target:self
                                               selector:@selector(startRound:)
                                               userInfo:nil
                                                repeats:NO];
}

- (void)startRound:(NSTimer *)timer
{
  _roundTimer = nil;
  if (_roundRunning) {
    /* Still busy: the next one waits its turn. */
    [_planner roundStartedAt:[NSDate timeIntervalSinceReferenceDate]];
    [self requestRound];
    return;
  }
  [_planner roundStartedAt:[NSDate timeIntervalSinceReferenceDate]];
  _roundRunning = YES;
  /* S-NET-004: a daemon started since the last round is used now. */
  [self startMDNSIfAvailable];
  [NSThread detachNewThreadSelector:@selector(runRound) toTarget:self withObject:nil];
}

- (void)runRound
{
  @autoreleasepool {
    NSMutableArray *services = [NSMutableArray array];
    NSMutableSet *seen = [NSMutableSet set];

    for (NSDictionary *device in [WSDiscoveryProbe probeComputerDevicesWithTimeout:2.0]) {
      NSString *address = [device objectForKey:@"address"];
      NSString *name = [device objectForKey:@"name"] ?: address;
      if (address == nil || _stopped) {
        continue;
      }
      [seen addObject:address];
      [services addObject:[[GWNetworkService serviceWithName:name
                                                        host:nil
                                                     address:address
                                                    protocol:GWNetworkProtocolSMB
                                                        port:0
                                                      source:GWNetworkSourceWSDiscovery]
                              serviceWithModel:nil
                                     workgroup:[device objectForKey:@"workgroup"]]];
    }
    for (NSString *address in [NBNSProbe broadcastQueriedHostsWithTimeout:2.0]) {
      NSDictionary *summary;
      if (_stopped || [seen containsObject:address] || [NBNSProbe isLocalIPv4Address:address]) {
        continue;
      }
      summary = [NBNSProbe summaryOfNodeStatus:[NBNSProbe nodeStatusOfHost:address timeout:1.0]];
      /* Only hosts that offer file sharing are servers. */
      if (![[summary objectForKey:@"server"] boolValue]) {
        continue;
      }
      [services addObject:[[GWNetworkService serviceWithName:[summary objectForKey:@"name"]
                                                        host:nil
                                                     address:address
                                                    protocol:GWNetworkProtocolSMB
                                                        port:0
                                                      source:GWNetworkSourceNetBIOS]
                              serviceWithModel:nil
                                     workgroup:[summary objectForKey:@"workgroup"]]];
    }
    if (!_stopped) {
      [self performSelector:@selector(roundFinished:)
                   onThread:_thread
                 withObject:services
              waitUntilDone:NO];
    }
  }
}

- (void)roundFinished:(NSArray *)services
{
  BOOL changed = [_list replaceServicesOfSource:GWNetworkSourceSMBRound with:services];

  _roundRunning = NO;
  if (!_firstRoundDone) {
    _firstRoundDone = YES;
    changed = [_list replaceServicesOfSource:GWNetworkSourceCache with:@[]] || changed;
  }
  if (changed) {
    [self publish];
  }
  /* S-NET-005: the periodic round. */
  if (_roundTimer == nil && !_planner.pending) {
    NSTimeInterval wait = [_planner nextPeriodicRound] - [NSDate timeIntervalSinceReferenceDate];
    _roundTimer = [NSTimer scheduledTimerWithTimeInterval:MAX(1.0, wait)
                                                   target:self
                                                 selector:@selector(periodicRound:)
                                                 userInfo:nil
                                                  repeats:NO];
  }
}

- (void)periodicRound:(NSTimer *)timer
{
  _roundTimer = nil;
  [self requestRound];
}

@end
