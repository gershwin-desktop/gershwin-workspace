/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Network quirks that need a small set-up of their own: a mount that ends
 * with its server process (Q-C-0226) and the cached hosts shown first
 * only when they still answer (Q-C-0234, S-NET-002).  Everything stays in
 * a temporary folder and on the loopback address. */

#import "GWNetwork.h"
#import "Testing.h"
#include <arpa/inet.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <unistd.h>

static NSMutableArray *commands;
static BOOL HandlerRan;
static NSArray *HandlerHosts;

/* A server process that runs until it is ended. */
@interface QuirkProcess : NSObject <GWNetworkProcess> {
  NSCondition *_ended;
  BOOL _running;
}
@property (nonatomic) BOOL terminated;
@end

@implementation QuirkProcess
- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _ended = [[NSCondition alloc] init];
    _running = YES;
  }
  return self;
}
- (void)dealloc
{
  [_ended release];
  [super dealloc];
}
- (BOOL)isRunning
{
  BOOL running;
  [_ended lock];
  running = _running;
  [_ended unlock];
  return running;
}
- (void)terminate
{
  self.terminated = YES;
  [_ended lock];
  _running = NO;
  [_ended broadcast];
  [_ended unlock];
}
- (void)waitUntilExit
{
  [_ended lock];
  while (_running) {
    [_ended wait];
  }
  [_ended unlock];
}
@end

static QuirkProcess *server;

static GWNetworkMounter *SMBMounter(NSString *root)
{
  GWNetworkMounter *mounter = [[[GWNetworkMounter alloc] initWithSystem:GWSystemLinux] autorelease];
  mounter.runner = [[^int(NSString *tool, NSArray *arguments, NSString *input,
                          NSTimeInterval deadline, NSString **output) {
    [commands addObject:[@[ [tool lastPathComponent] ] arrayByAddingObjectsFromArray:arguments]];
    if (output != NULL) {
      *output = @"";
    }
    return 0;
  } copy] autorelease];
  mounter.toolLocator = [[^NSString *(NSString *name) {
    return [@"/usr/bin" stringByAppendingPathComponent:name];
  } copy] autorelease];
  mounter.tableReader = [[^NSArray *(void) {
    return @[];
  } copy] autorelease];
  mounter.mountProbe = [[^BOOL(NSString *path) {
    return YES;
  } copy] autorelease];
  mounter.starter = [[^id<GWNetworkProcess>(NSString *tool, NSArray *arguments,
                                            NSDictionary *environment, NSString *outputFile) {
    [server release];
    server = [[QuirkProcess alloc] init];
    return server;
  } copy] autorelease];
  mounter.mountFolder = [root stringByAppendingPathComponent:@"Volumes"];
  mounter.configurationFolder = [root stringByAppendingPathComponent:@"SMB"];
  mounter.knownHostsFile = [root stringByAppendingPathComponent:@"known_hosts"];
  return mounter;
}

/* A loopback listener; port 0 asks for a free one. */
static int Listener(uint16_t *port)
{
  struct sockaddr_in address;
  socklen_t length = sizeof(address);
  int fd = socket(AF_INET, SOCK_STREAM, 0);

  memset(&address, 0, sizeof(address));
  address.sin_family = AF_INET;
  address.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
  if (fd < 0 || bind(fd, (struct sockaddr *)&address, sizeof(address)) != 0 || listen(fd, 8) != 0 ||
      getsockname(fd, (struct sockaddr *)&address, &length) != 0) {
    return -1;
  }
  *port = ntohs(address.sin_port);
  return fd;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *files = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_NetQuirkC-%d", (int)getpid()]];

  [files createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:NULL];
  commands = [NSMutableArray array];

  START_SET("Q-C-0226 a server mount ends with its process, no cleanup tool, rmdir only")
  GWNetworkMounter *mounter = SMBMounter(root);
  GWServerAddress *smb = [GWServerAddress addressWithString:@"smb://nas/Music" error:NULL];
  NSString *point = [mounter mountPointFor:smb];
  NSString *opened = nil;
  NSString *error = nil;
  GWMountResult result = [mounter mount:smb
                                   user:nil
                               password:nil
                                  guest:YES
                             mountPoint:&opened
                                  error:&error];
  PASS(result == GWMountDone, "the share mounts");
  [commands removeAllObjects];
  PASS([mounter unmountPath:point error:&error] && server.terminated,
       "unmounting ends the server process");
  PASS([commands count] == 0, "no unmount tool is run, which could hang on a busy mount");
  PASS(![files fileExistsAtPath:point], "the empty mount folder is removed");

  result = [mounter mount:smb user:nil password:nil guest:YES mountPoint:&opened error:&error];
  PASS(result == GWMountDone, "mounted again");
  NSString *kept = [point stringByAppendingPathComponent:@"left-over"];
  [@"x" writeToFile:kept atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  [mounter unmountPath:point error:&error];
  /* The watcher thread removes the folder too, with rmdir only. */
  usleep(200000);
  PASS([files fileExistsAtPath:kept], "a folder that is not empty is left alone");
  END_SET("Q-C-0226 a server mount ends with its process, no cleanup tool, rmdir only")

  START_SET("Q-C-0234 S-NET-002 cached hosts are shown only while they answer")
  uint16_t livePort = 0, deadPort = 0;
  int live = Listener(&livePort);
  int dead = Listener(&deadPort);
  PASS(live >= 0 && dead >= 0, "two loopback ports");
  close(dead);
  NSString *cache = [root stringByAppendingPathComponent:@"cache.plist"];
  NSArray *entries = @[
    @{@"name" : @"quirk-alive",
      @"address" : @"127.0.0.1",
      @"protocol" : @0,
      @"port" : @(livePort)},
    @{@"name" : @"quirk-gone",
      @"address" : @"127.0.0.1",
      @"protocol" : @0,
      @"port" : @(deadPort)}
  ];
  [entries writeToFile:cache atomically:NO];
  GWNetworkBrowser *browser = [[[GWNetworkBrowser alloc] initWithHandler:^(NSArray *hosts) {
    HandlerHosts = [hosts retain];
    HandlerRan = YES;
  }] autorelease];
  browser.cachePath = cache;
  /* The long delay keeps real discovery away; the cache check is what the
   * start would run first, called here by itself. */
  [browser startAfterDelay:600];
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow:3];
  while ([until timeIntervalSinceNow] > 0 && [browser valueForKey:@"thread"] == nil) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  }
  [NSThread
      detachNewThreadSelector:NSSelectorFromString(@"checkCached:")
                     toTarget:browser
                   withObject:[browser performSelector:NSSelectorFromString(@"cachedServices")]];
  until = [NSDate dateWithTimeIntervalSinceNow:5];
  while (!HandlerRan && [until timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  }
  NSMutableArray *names = [NSMutableArray array];
  for (GWNetworkHost *host in HandlerHosts) {
    [names addObject:host.name];
  }
  PASS([names isEqual:@[ @"quirk-alive" ]], "only the cached host that still answers is shown");
  [browser stop];
  close(live);
  END_SET("Q-C-0234 S-NET-002 cached hosts are shown only while they answer")

  [files removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
