/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The network rules that need no network (Network.md part 1): the merge of
 * the sources, the round planner, server addresses, the Network folder,
 * the mount commands with an injected runner, and the wire formats of the
 * reused probes.  Nothing is sent and nothing is mounted. */

#import "GWNetwork.h"
#import "NBNSProbe.h"
#import "Testing.h"
#import "WSDiscoveryProbe.h"
#include <unistd.h>

static GWNetworkService *Service(NSString *name, NSString *host, NSString *address,
                                 GWNetworkProtocol protocol, GWNetworkSource source)
{
  return [GWNetworkService serviceWithName:name
                                      host:host
                                   address:address
                                  protocol:protocol
                                      port:0
                                    source:source];
}

/* What the injected runner was asked, and what it answers by tool name. */
static NSMutableArray *commands;
static NSMutableArray *inputs;
static NSMutableArray *deadlines; /* what each run was allowed, in seconds */
static NSMutableDictionary *answers; /* tool name -> array of @[status, output], used in turn */

static GWNetworkRunner Runner(void)
{
  return [[^int(NSString *tool, NSArray *arguments, NSString *input, NSTimeInterval deadline,
                NSString **output) {
    NSMutableArray *queue = [answers objectForKey:[tool lastPathComponent]];
    NSArray *answer = [queue count] > 0 ? [[[queue objectAtIndex:0] retain] autorelease] : nil;
    if ([queue count] > 1) {
      [queue removeObjectAtIndex:0];
    }
    [commands addObject:[@[ [tool lastPathComponent] ] arrayByAddingObjectsFromArray:arguments]];
    [inputs addObject:input ?: @""];
    [deadlines addObject:[NSNumber numberWithDouble:deadline]];
    if (output != NULL) {
      *output = answer != nil ? [answer objectAtIndex:1] : @"";
    }
    return answer != nil ? [[answer objectAtIndex:0] intValue] : 0;
  } copy] autorelease];
}

static void Answer(NSString *tool, NSArray *list)
{
  [answers setObject:[[list mutableCopy] autorelease] forKey:tool];
}

static NSString *Joined(NSUInteger index)
{
  return index < [commands count] ? [[commands objectAtIndex:index] componentsJoinedByString:@" "]
                                  : nil;
}

static GWNetworkMounter *Mounter(GWSystem system, NSString *root, NSArray *table)
{
  GWNetworkMounter *mounter = [[[GWNetworkMounter alloc] initWithSystem:system] autorelease];
  mounter.runner = Runner();
  mounter.toolLocator = [[^NSString *(NSString *name) {
    /* The ssh client is only there for the tests that answer for it
     * (S-NET-404), so the others see the sshfs runs alone. */
    if (([name isEqual:@"smbclient"] || [name isEqual:@"ssh"]) &&
        [answers objectForKey:name] == nil) {
      return nil;
    }
    return [@"/usr/bin" stringByAppendingPathComponent:name];
  } copy] autorelease];
  mounter.tableReader = [[^NSArray *(void) {
    return table;
  } copy] autorelease];
  mounter.mountFolder = [root stringByAppendingPathComponent:@"Volumes"];
  mounter.knownHostsFile = [root stringByAppendingPathComponent:@"known_hosts"];
  return mounter;
}

/* smbnetfs in the foreground: running until it is ended, or until the
 * test ends it as an unmount by another tool would. */
@interface FakeProcess : NSObject <GWNetworkProcess> {
  NSCondition *_ended;
  BOOL _running;
}
@property (nonatomic) BOOL terminated;
- (instancetype)initRunning:(BOOL)running;
@end

@implementation FakeProcess
- (instancetype)initRunning:(BOOL)running
{
  self = [super init];
  if (self != nil) {
    _ended = [[NSCondition alloc] init];
    _running = running;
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
- (void)end
{
  [_ended lock];
  _running = NO;
  [_ended broadcast];
  [_ended unlock];
}
- (void)terminate
{
  self.terminated = YES;
  [self end];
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

/* What the injected starter was given, and what it found in the private
 * folder when smbnetfs would have read it. */
static NSArray *started;
static NSDictionary *startedEnvironment;
static NSString *startedConfiguration;
static NSString *startedSMBConf;
static NSUInteger startedModes[3]; /* the folder, .smb, smbnetfs.conf */
static FakeProcess *process;
static BOOL processRuns;         /* NO: it ends at once */
static NSString *processSays;    /* written to its output */
static NSUInteger probesUntilUp; /* 0: never up */
static NSUInteger probes;

static NSUInteger Mode(NSString *path)
{
  return [[[[NSFileManager defaultManager] attributesOfItemAtPath:path error:NULL]
      objectForKey:NSFilePosixPermissions] unsignedIntegerValue];
}

static void FakeSMB(GWNetworkMounter *mounter)
{
  mounter.starter = [[^id<GWNetworkProcess>(NSString *tool, NSArray *arguments,
                                            NSDictionary *environment, NSString *outputFile) {
    NSString *home = [environment objectForKey:@"HOME"];
    NSString *smb = [home stringByAppendingPathComponent:@".smb"];
    [started release];
    started = [[@[ [tool lastPathComponent] ] arrayByAddingObjectsFromArray:arguments] retain];
    [startedEnvironment release];
    startedEnvironment = [environment copy];
    [startedConfiguration release];
    startedConfiguration = [[NSString alloc]
        initWithContentsOfFile:[smb stringByAppendingPathComponent:@"smbnetfs.conf"]
                      encoding:NSUTF8StringEncoding
                         error:NULL];
    [startedSMBConf release];
    startedSMBConf =
        [[NSString alloc] initWithContentsOfFile:[smb stringByAppendingPathComponent:@"smb.conf"]
                                        encoding:NSUTF8StringEncoding
                                           error:NULL];
    startedModes[0] = Mode(home);
    startedModes[1] = Mode(smb);
    startedModes[2] = Mode([smb stringByAppendingPathComponent:@"smbnetfs.conf"]);
    [processSays writeToFile:outputFile atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    [process release];
    process = [[FakeProcess alloc] initRunning:processRuns];
    return process;
  } copy] autorelease];
  mounter.mountProbe = [[^BOOL(NSString *path) {
    probes++;
    return probesUntilUp > 0 && probes >= probesUntilUp;
  } copy] autorelease];
  mounter.configurationFolder = [[mounter.mountFolder stringByDeletingLastPathComponent]
      stringByAppendingPathComponent:@"SMB"];
}

static void ResetSMB(NSUInteger upAfter, BOOL runs, NSString *says)
{
  [commands removeAllObjects];
  [inputs removeAllObjects];
  [answers removeAllObjects];
  [started release];
  started = nil;
  probes = 0;
  probesUntilUp = upAfter;
  processRuns = runs;
  processSays = says;
}

static BOOL Gone(NSString *path)
{
  return ![[NSFileManager defaultManager] fileExistsAtPath:path];
}

/* A fake ssh client and server for S-NET-404: what each ssh -Q query
 * lists; sshfs writes the next of serverSays to ssh's log and fails, or
 * mounts when none is left.  The ssh_command of each sshfs run is kept. */
static NSDictionary *sshLists;
static NSMutableArray *serverSays;
static NSMutableArray *sshCommands;
static NSUInteger sshCalls;

static NSString *SSHCommand(NSArray *arguments);

static GWNetworkRunner FakeServer(void)
{
  return [[^int(NSString *tool, NSArray *arguments, NSString *input, NSTimeInterval deadline,
                NSString **output) {
    if (output != NULL) {
      *output = @"";
    }
    if ([[tool lastPathComponent] isEqual:@"ssh"]) {
      sshCalls++;
      if ([arguments count] == 2 && [[arguments objectAtIndex:0] isEqual:@"-Q"]) {
        NSString *list = [sshLists objectForKey:[arguments objectAtIndex:1]];
        if (output != NULL) {
          *output = list ?: @"";
        }
        return list != nil ? 0 : 255;
      }
      return [arguments containsObject:@"-G"] ? 0 : 255;
    }
    if (![[tool lastPathComponent] isEqual:@"sshfs"]) {
      return 0;
    }
    NSString *command = SSHCommand(arguments);
    NSArray *words = [command componentsSeparatedByString:@" "];
    NSUInteger at = [words indexOfObject:@"-E"];
    [sshCommands addObject:command ?: @""];
    if ([serverSays count] == 0) {
      return 0;
    }
    if (at != NSNotFound) {
      [[serverSays objectAtIndex:0] writeToFile:[words objectAtIndex:at + 1]
                                     atomically:NO
                                       encoding:NSUTF8StringEncoding
                                          error:NULL];
    }
    [serverSays removeObjectAtIndex:0];
    if (output != NULL) {
      *output = @"read: Connection reset by peer\n";
    }
    return 1;
  } copy] autorelease];
}

/* A fake sshfs for S-NET-503: it fails as sshfs does, saying only "read:
 * Connection reset by peer", and writes sshLogSays to the log its ssh
 * command was given with -E, as ssh would. */
static NSString *sshLogSays;
static NSString *sshLogUsed;

static GWNetworkRunner FakeSSHFS(void)
{
  return [[^int(NSString *tool, NSArray *arguments, NSString *input, NSTimeInterval deadline,
                NSString **output) {
    if (output != NULL) {
      *output = @"";
    }
    if (![[tool lastPathComponent] isEqual:@"sshfs"]) {
      return 255;
    }
    for (NSString *argument in arguments) {
      NSArray *words = [argument componentsSeparatedByString:@" "];
      NSUInteger at = [words indexOfObject:@"-E"];
      if ([argument hasPrefix:@"ssh_command="] && at != NSNotFound && at + 1 < [words count]) {
        [sshLogUsed release];
        sshLogUsed = [[words objectAtIndex:at + 1] retain];
        [sshLogSays writeToFile:sshLogUsed atomically:NO encoding:NSUTF8StringEncoding error:NULL];
      }
    }
    if (output != NULL) {
      *output = @"read: Connection reset by peer\n";
    }
    return 1;
  } copy] autorelease];
}

/* The ssh_command option sshfs is given, nil when none. */
static NSString *SSHCommand(NSArray *arguments)
{
  for (NSString *argument in arguments) {
    if ([argument hasPrefix:@"ssh_command="]) {
      return [argument substringFromIndex:[@"ssh_command=" length]];
    }
  }
  return nil;
}

int main(void)
{
  @autoreleasepool {
    NSFileManager *files = [NSFileManager defaultManager];
    NSString *root = [NSTemporaryDirectory()
        stringByAppendingPathComponent:[NSString stringWithFormat:@"t_Network-%d", (int)getpid()]];
    [files createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:NULL];
    commands = [NSMutableArray array];
    inputs = [NSMutableArray array];
    deadlines = [NSMutableArray array];
    answers = [NSMutableDictionary dictionary];
    __block NSString *error = nil;

    START_SET("S-NET-007 to S-NET-009 merging the sources")
    PASS([GWNetworkHostKey(@"NAS.local.") isEqual:@"nas"] &&
             [GWNetworkHostKey(@"Nas") isEqual:@"nas"],
         "names compare without case, trailing dot and .local");
    GWNetworkHostList *list =
        [[[GWNetworkHostList alloc] initWithLocalAddresses:@[ @"10.0.0.5" ]
                                                 localName:@"thisbox"] autorelease];
    PASS([list addService:Service(@"NAS", nil, @"10.0.0.9", GWNetworkProtocolSMB,
                                  GWNetworkSourceNetBIOS)],
         "a NetBIOS finding adds a host");
    PASS([list addService:Service(@"Living Room NAS", @"nas.local", @"10.0.0.9",
                                  GWNetworkProtocolSFTP, GWNetworkSourceMDNS)],
         "an mDNS service of the same address joins it");
    PASS([[list hosts] count] == 1, "one server is one host");
    GWNetworkHost *host = [[list hosts] firstObject];
    PASS([host.name isEqual:@"Living Room NAS"], "the mDNS name wins");
    PASS([host.services count] == 2 && [host preferredService].protocol == GWNetworkProtocolSMB,
         "both services are listed, SMB preferred (S-NET-104)");
    PASS([list addService:Service(@"nas", nil, nil, GWNetworkProtocolWebDAV,
                                  GWNetworkSourceWSDiscovery)] &&
             [[list hosts] count] == 1,
         "a name in another spelling and case matches the same host (Q-C-0221)");
    PASS(![list addService:Service(@"NAS", nil, @"10.0.0.9", GWNetworkProtocolSMB,
                                   GWNetworkSourceNetBIOS)],
         "the same finding again changes nothing");
    PASS(![list addService:Service(@"ThisBox", nil, @"10.0.0.77", GWNetworkProtocolSMB,
                                   GWNetworkSourceNetBIOS)] &&
             ![list addService:Service(@"other", nil, @"10.0.0.5", GWNetworkProtocolSMB,
                                       GWNetworkSourceWSDiscovery)],
         "the local machine is dropped by name and by address (S-NET-008)");
    [list addService:Service(@"PRINTERPC", nil, @"10.0.0.20", GWNetworkProtocolSMB,
                             GWNetworkSourceNetBIOS)];
    PASS([[list hosts] count] == 2 && [[[[list hosts] objectAtIndex:1] name] isEqual:@"PRINTERPC"],
         "hosts are sorted by name");
    PASS([list replaceServicesOfSource:GWNetworkSourceSMBRound with:@[]] &&
             [[list hosts] count] == 1,
         "a round that no longer finds a host removes it (S-NET-009)");
    PASS([[[list hosts] firstObject] services].count == 1,
         "a host found by mDNS stays, without the services only the round had");
    PASS([list removeService:Service(@"Living Room NAS", @"nas.local", @"10.0.0.9",
                                     GWNetworkProtocolSFTP, GWNetworkSourceMDNS)] &&
             [[list hosts] count] == 0,
         "a withdrawn announcement removes the last service");
    END_SET("S-NET-007 to S-NET-009 merging the sources")

    START_SET("S-NET-005 SMB rounds")
    GWSMBRoundPlanner *planner = [[[GWSMBRoundPlanner alloc] init] autorelease];
    PASS([planner requestAt:100] == 100, "the first request runs at once");
    PASS([planner requestAt:101] < 0, "a second request while one is pending is coalesced");
    [planner roundStartedAt:100];
    PASS(!planner.pending, "the round started");
    PASS([planner requestAt:120] == 145, "rounds start at least 45 seconds apart");
    [planner roundStartedAt:145];
    PASS([planner requestAt:300] == 300, "a late request runs at once");
    [planner roundStartedAt:300];
    PASS([planner nextPeriodicRound] == 600, "rounds repeat every five minutes");
    END_SET("S-NET-005 SMB rounds")

    START_SET("S-NET-202, S-NET-203 server addresses")
    GWServerAddress *address = [GWServerAddress addressWithString:@"  fileserver/Media "
                                                            error:&error];
    PASS(address != nil && address.protocol == GWNetworkProtocolSMB &&
             [address.host isEqual:@"fileserver"] && [[address share] isEqual:@"Media"],
         "an address without a scheme is SMB, with its share");
    PASS([[address URLString] isEqual:@"smb://fileserver/Media"], "the address as kept");
    address = [GWServerAddress addressWithString:@"sftp://ada@pi.local:2222/home/ada" error:&error];
    PASS(address.protocol == GWNetworkProtocolSFTP && [address.user isEqual:@"ada"] &&
             address.port == 2222 && [address.path isEqual:@"/home/ada"],
         "user, port and path are read");
    PASS([GWServerAddress addressWithString:@"ssh://pi" error:NULL].protocol ==
                 GWNetworkProtocolSFTP &&
             [GWServerAddress addressWithString:@"https://dav.example.org/x" error:NULL].protocol ==
                 GWNetworkProtocolWebDAVS &&
             [GWServerAddress addressWithString:@"dav://h" error:NULL].protocol ==
                 GWNetworkProtocolWebDAV &&
             [GWServerAddress addressWithString:@"cifs://h/s" error:NULL].protocol ==
                 GWNetworkProtocolSMB,
         "the other schemes map to their protocols");
    error = nil;
    PASS([GWServerAddress addressWithString:@"afp://old" error:&error] == nil &&
             [error rangeOfString:@"afp"].location != NSNotFound,
         "an unsupported scheme is refused by name");
    PASS([GWServerAddress addressWithString:@"smb://ada:secret@h/s" error:&error] == nil,
         "a password in the address is refused");
    PASS([GWServerAddress addressWithString:@"smb://h/s\"x" error:NULL] == nil &&
             [GWServerAddress addressWithString:@"sftp://a,b@h" error:NULL] == nil &&
             [GWServerAddress addressWithString:@"sftp://-oProxyCommand=x" error:NULL] == nil &&
             [GWServerAddress addressWithString:@"smb://h/a\\b" error:NULL] == nil,
         "quotes, commas, a leading dash and backslashes are refused, not escaped");
    PASS([GWServerAddress addressWithString:@"smb://" error:NULL] == nil, "a host is required");
    {
      /* S-NET-205: the cases of an sftp link from another program. */
      GWServerAddress *link = [GWServerAddress addressWithString:@"sftp://Android.local:2222"
                                                           error:NULL];
      PASS(link != nil && [link.host isEqual:@"Android.local"] && link.port == 2222 &&
               link.user == nil && [link.path length] == 0,
           "host and port are read, no user and no path");
      link = [GWServerAddress addressWithString:@"sftp://simon@mini.local/Users/simon" error:NULL];
      PASS([link.host isEqual:@"mini.local"] && [link.user isEqual:@"simon"] && link.port == 0 &&
               [link.path isEqual:@"/Users/simon"] &&
               [[link URLString] isEqual:@"sftp://simon@mini.local/Users/simon"],
           "user, no port, path, and the text round trip");
      link = [GWServerAddress addressWithString:@"  SFTP://box.local:22/\n" error:NULL];
      PASS([link.host isEqual:@"box.local"] && [link.path length] == 0,
           "scheme case and surrounding spaces and a bare slash are no path");
      link = [GWServerAddress addressWithString:@"sftp://me%40corp@h.local" error:NULL];
      PASS([link.user isEqual:@"me@corp"], "an escaped user is decoded");
      PASS([[link URLString] isEqual:@"sftp://me@corp@h.local"] &&
               [[GWServerAddress addressWithString:[link URLString]
                                             error:NULL].user isEqual:@"me@corp"],
           "and shown as it is, which reads back the same");
      link = [GWServerAddress addressWithString:@"sftp://u@[fe80::1]:2200" error:NULL];
      PASS([link.host isEqual:@"fe80::1"] && link.port == 2200 &&
               [[link URLString] isEqual:@"sftp://u@[fe80::1]:2200"],
           "an IPv6 host in brackets, its port, and the text");
      link = [GWServerAddress addressWithString:@"sftp://[fe80::1]" error:NULL];
      PASS([link.host isEqual:@"fe80::1"] && link.port == 0, "an IPv6 host without a port");
      PASS([GWServerAddress addressWithString:@"sftp://u@[fe80::1" error:NULL] == nil &&
               [GWServerAddress addressWithString:@"sftp://[]:22" error:NULL] == nil &&
               [GWServerAddress addressWithString:@"sftp://[fe80::1]x" error:NULL] == nil,
           "a bracket that does not close or leaves text behind is refused");
      PASS([GWServerAddress addressWithString:@"sftp://u:secret@h.local" error:NULL] == nil &&
               [GWServerAddress addressWithString:@"sftp://" error:NULL] == nil &&
               [GWServerAddress addressWithString:@"sftp://:22" error:NULL] == nil &&
               [GWServerAddress addressWithString:nil error:NULL] == nil,
           "a password, no host, an empty host and nil are refused");
      PASS([GWServerAddress addressWithString:@"sftp://h:0" error:NULL] == nil &&
               [GWServerAddress addressWithString:@"sftp://h:70000" error:NULL] == nil &&
               [GWServerAddress addressWithString:@"sftp://h:ab" error:NULL] == nil &&
               [GWServerAddress addressWithString:@"sftp://h:22ab" error:NULL] == nil &&
               [GWServerAddress addressWithString:@"sftp://h:65535" error:NULL].port == 65535 &&
               [GWServerAddress addressWithString:@"sftp://h:1" error:NULL].port == 1,
           "a port from 1 to 65535, digits only");
      PASS([[[GWServerAddress addressWithString:@"sftp://h:" error:NULL] host] isEqual:@"h"],
           "a colon with no port names none");
    }
    GWServerAddress *found =
        [GWServerAddress addressWithService:Service(@"NAS", @"nas.local", @"10.0.0.9",
                                                    GWNetworkProtocolSMB, GWNetworkSourceMDNS)];
    PASS([found.address isEqual:@"10.0.0.9"] && [[found displayName] isEqual:@"NAS"],
         "a found service connects by its address (S-NET-303)");
    PASS([[[found addressWithShare:@"Music"] URLString] isEqual:@"smb://nas.local/Music"] &&
             [[[found addressWithShare:@"Music"] displayName] isEqual:@"Music"],
         "a chosen share is added");
    END_SET("S-NET-202, S-NET-203 server addresses")

    START_SET("S-NET-206 sftp links handed to the application")
    NSString *text = nil;
    NSString *why = nil;
    PASS(GWRouteOfLink(@"sftp://ada@pi.local:2222", &text, &why) == GWLinkRouteConnectDialog &&
             [text isEqual:@"sftp://ada@pi.local:2222"],
         "an sftp link goes to the dialog with host, port and user");
    PASS(GWRouteOfLink(@" SFTP://pi.local/dir/ ", &text, NULL) == GWLinkRouteConnectDialog &&
             [text isEqual:@"sftp://pi.local/dir/"],
         "the scheme in any case, spaces around, a folder's slash kept");
    PASS(GWRouteOfLink(@"sftp://pi.local/", &text, NULL) == GWLinkRouteConnectDialog &&
             [text isEqual:@"sftp://pi.local"],
         "a bare slash is no path");
    why = nil;
    PASS(GWRouteOfLink(@"sftp://ada:secret@pi.local", &text, &why) == GWLinkRouteRefused &&
             text == nil &&
             [why isEqual:@"Type the password when asked for it, not in the address."],
         "a link with a password is refused, with the reason");
    PASS(GWRouteOfLink(@"sftp://", &text, &why) == GWLinkRouteRefused &&
             GWRouteOfLink(@"sftp://h:99999", &text, NULL) == GWLinkRouteRefused,
         "an sftp link that cannot be read is refused, not handed on");
    PASS(GWRouteOfLink(@"https://example.org", &text, NULL) == GWLinkRouteElsewhere &&
             GWRouteOfLink(@"ssh://pi", &text, NULL) == GWLinkRouteElsewhere &&
             GWRouteOfLink(@"/usr/bin", &text, NULL) == GWLinkRouteElsewhere &&
             GWRouteOfLink(nil, &text, NULL) == GWLinkRouteElsewhere,
         "other links and paths are not for the dialog");
    END_SET("S-NET-206 sftp links handed to the application")

    START_SET("S-NET-101 to S-NET-104 the Network folder")
    NSString *networkPath = [root stringByAppendingPathComponent:@"Network"];
    GWNetworkFolder *folder = [[[GWNetworkFolder alloc] initWithPath:networkPath] autorelease];
    GWNetworkHostList *shown =
        [[[GWNetworkHostList alloc] initWithLocalAddresses:@[] localName:@"me"] autorelease];
    BOOL folderShown = NO;
    [shown
        addService:Service(@"NAS", nil, @"10.0.0.9", GWNetworkProtocolSFTP, GWNetworkSourceMDNS)];
    [shown
        addService:Service(@"NAS", nil, @"10.0.0.9", GWNetworkProtocolSMB, GWNetworkSourceNetBIOS)];
    [shown
        addService:Service(@"a/b", nil, @"10.0.0.3", GWNetworkProtocolWebDAV, GWNetworkSourceMDNS)];
    PASS([folder showHosts:[shown hosts]], "the first hosts change the folder");
    NSArray *names = [[files contentsOfDirectoryAtPath:networkPath error:NULL]
        sortedArrayUsingSelector:@selector(compare:)];
    PASS([names isEqual:(@[ @"NAS", @"a-b" ])], "one entry per host, a slash becomes a hyphen");
    NSString *entry = [networkPath stringByAppendingPathComponent:@"NAS"];
    PASS([files fileExistsAtPath:entry isDirectory:&folderShown] && folderShown,
         "a server is a folder, which opens in the window (S-NET-112)");
    NSArray *services = [folder servicesOfEntry:entry];
    PASS([services count] == 2 && [[services firstObject] isEqual:@"smb://10.0.0.9"],
         "an entry records its services, preferred first");
    PASS([[folder addressOfEntry:entry] isEqual:@"10.0.0.9"], "and the address of its host");
    PASS([folder kindOfEntry:entry] == GWNetworkEntryHost, "and that it is a server");
    PASS([[folder hostEntries]
             isEqual:(@[ [networkPath stringByAppendingPathComponent:@"a-b"], entry ])],
         "the servers are listed by name, case ignored, for the sidebar");
    NSDate *written = [[files attributesOfItemAtPath:entry error:NULL] fileModificationDate];
    usleep(1100000);
    PASS(![folder showHosts:[shown hosts]] && [[[files attributesOfItemAtPath:entry error:NULL]
                                                  fileModificationDate] isEqual:written],
         "unchanged entries are not rewritten (S-NET-102)");
    [shown replaceServicesOfSource:GWNetworkSourceMDNS with:@[]];
    PASS([folder showHosts:[shown hosts]] &&
             [[files contentsOfDirectoryAtPath:networkPath error:NULL] isEqual:@[ @"NAS" ]],
         "a host that went away loses its entry");
    PASS([folder isEntry:entry] &&
             ![folder isEntry:[[networkPath stringByAppendingPathComponent:@"NAS"]
                                  stringByAppendingPathComponent:@"deeper"]] &&
             ![folder isEntry:networkPath],
         "only the servers, workgroups and shares are entries (S-NET-103)");
    NSString *stray = [root stringByAppendingPathComponent:@"stray"];
    [@"x" writeToFile:stray atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    PASS([folder servicesOfEntry:stray] == nil, "a file elsewhere is no entry");
    PASS([[GWNetworkFolder defaultPath] hasSuffix:@"/Network"], "the application's folder");
    END_SET("S-NET-101 to S-NET-104 the Network folder")

    START_SET("S-NET-111 servers are devices, not documents")
    PASS(GWNetworkDeviceKindFor(@"office-pc", nil, YES, NO) == GWNetworkDeviceComputer,
         "a server that says nothing of itself is a computer");
    PASS(GWNetworkDeviceKindFor(@"box", @"Xserve", YES, NO) == GWNetworkDeviceFileServer &&
             GWNetworkDeviceKindFor(@"DiskStation", nil, YES, NO) == GWNetworkDeviceFileServer &&
             GWNetworkDeviceKindFor(@"Storage NAS", nil, YES, NO) == GWNetworkDeviceFileServer,
         "a model or a name of a storage box or a server is a file server");
    PASS(GWNetworkDeviceKindFor(@"laser", nil, NO, YES) == GWNetworkDevicePrinter &&
             GWNetworkDeviceKindFor(@"laser", nil, YES, YES) == GWNetworkDeviceComputer,
         "a host that only prints is a printer; one that shares files is not");
    NSString *devices = [root stringByAppendingPathComponent:@"Devices"];
    GWNetworkFolder *pictured = [[[GWNetworkFolder alloc] initWithPath:devices] autorelease];
    pictured.pictureProvider = ^NSData *(GWNetworkEntryKind kind, GWNetworkDeviceKind device) {
      return [[NSString stringWithFormat:@"%d/%d", (int)kind, (int)device]
          dataUsingEncoding:NSUTF8StringEncoding];
    };
    GWNetworkHostList *kinds =
        [[[GWNetworkHostList alloc] initWithLocalAddresses:@[] localName:@"me"] autorelease];
    [kinds addService:[Service(@"Storage", nil, @"10.0.0.20", GWNetworkProtocolSMB,
                               GWNetworkSourceMDNS) serviceWithModel:nil
                                                           workgroup:@"home"]];
    [kinds addService:[Service(@"Storage", nil, @"10.0.0.20", GWNetworkProtocolDeviceInfo,
                               GWNetworkSourceMDNS) serviceWithModel:@"RackMac"
                                                           workgroup:nil]];
    [kinds addService:[Service(@"pc", nil, @"10.0.0.21", GWNetworkProtocolSMB,
                               GWNetworkSourceNetBIOS) serviceWithModel:nil
                                                              workgroup:@"OFFICE"]];
    [kinds addService:Service(@"laser", nil, @"10.0.0.22", GWNetworkProtocolPrinting,
                              GWNetworkSourceMDNS)];
    [kinds addService:Service(@"quiet", nil, @"10.0.0.23", GWNetworkProtocolDeviceInfo,
                              GWNetworkSourceMDNS)];
    [pictured showHosts:[kinds hosts]];
    NSString * (^Picture)(NSString *) = ^NSString *(NSString *name) {
      NSData *data =
          [NSData dataWithContentsOfFile:[[devices stringByAppendingPathComponent:name]
                                             stringByAppendingPathComponent:@".dir.tiff"]];
      return data != nil
                 ? [[[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] autorelease]
                 : nil;
    };
    PASS([Picture(@"Storage") isEqual:([NSString stringWithFormat:@"%d/%d", (int)GWNetworkEntryHost,
                                                                  (int)GWNetworkDeviceFileServer])],
         "a file server's folder wears the file server picture");
    PASS([Picture(@"pc") isEqual:([NSString stringWithFormat:@"%d/%d", (int)GWNetworkEntryHost,
                                                             (int)GWNetworkDeviceComputer])],
         "a computer's folder wears the computer picture");
    PASS([Picture(@"laser") isEqual:([NSString stringWithFormat:@"%d/%d", (int)GWNetworkEntryHost,
                                                                (int)GWNetworkDevicePrinter])],
         "a printer's folder wears the printer picture");
    PASS(![files fileExistsAtPath:[devices stringByAppendingPathComponent:@"quiet"]],
         "a host that only describes itself is no server");
    PASS([pictured kindOfEntry:[devices stringByAppendingPathComponent:@"HOME"]] ==
                 GWNetworkEntryWorkgroup &&
             [pictured kindOfEntry:[devices stringByAppendingPathComponent:@"OFFICE"]] ==
                 GWNetworkEntryWorkgroup &&
             [Picture(@"OFFICE")
                 isEqual:([NSString stringWithFormat:@"%d/%d", (int)GWNetworkEntryWorkgroup, 0])],
         "with two workgroups each is a network folder");
    PASS([pictured kindOfEntry:[[devices stringByAppendingPathComponent:@"OFFICE"]
                                   stringByAppendingPathComponent:@"pc"]] == GWNetworkEntryHost &&
             ![files fileExistsAtPath:[[devices stringByAppendingPathComponent:@"OFFICE"]
                                          stringByAppendingPathComponent:@"Storage"]],
         "which holds its own servers");
    [kinds replaceServicesOfSource:GWNetworkSourceNetBIOS with:@[]];
    [pictured showHosts:[kinds hosts]];
    PASS([pictured kindOfEntry:[devices stringByAppendingPathComponent:@"HOME"]] ==
                 GWNetworkEntryNone &&
             ![files fileExistsAtPath:[devices stringByAppendingPathComponent:@"HOME"]],
         "one workgroup is no folder of its own");
    /* S-NET-112 a server's shares. */
    NSString *storage = [devices stringByAppendingPathComponent:@"Storage"];
    PASS([pictured showShares:(@[ @"Public", @"Media" ]) ofHost:storage],
         "listing shares changes the server");
    NSString *share = [storage stringByAppendingPathComponent:@"Public"];
    PASS([pictured kindOfEntry:share] == GWNetworkEntryShare &&
             [[pictured URLOfShare:share] isEqual:@"smb://10.0.0.20/Public"] &&
             [[pictured hostOfEntry:share] isEqual:storage] &&
             [[pictured addressOfEntry:share] isEqual:@"10.0.0.20"],
         "a share is an entry of its server that connects to it");
    PASS([Picture(@"Storage/Public")
             isEqual:([NSString stringWithFormat:@"%d/%d", (int)GWNetworkEntryShare, 0])],
         "a share wears the share point picture");
    PASS(![pictured showShares:(@[ @"Public", @"Media" ]) ofHost:storage] &&
             [pictured showShares:@[ @"Media" ] ofHost:storage] && ![files fileExistsAtPath:share],
         "listed again, the same shares change nothing and a share that went is removed");
    [pictured showHosts:[kinds hosts]];
    PASS([pictured kindOfEntry:[storage stringByAppendingPathComponent:@"Media"]] ==
             GWNetworkEntryShare,
         "a new round keeps the shares of a server that stays");
    PASS(![pictured showShares:@[ @"x" ] ofHost:[devices stringByAppendingPathComponent:@"nope"]],
         "only a server has shares");
    END_SET("S-NET-111 servers are devices, not documents")

    START_SET("S-NET-301 to S-NET-304, S-NET-401 mounting")
    GWNetworkMounter *mounter = Mounter(GWSystemLinux, root, @[]);
    GWServerAddress *sftp = [GWServerAddress addressWithString:@"sftp://ada@pi.local/srv"
                                                         error:NULL];
    NSString *point = [mounter mountPointFor:sftp];
    PASS([point isEqual:[root stringByAppendingPathComponent:@"Volumes/srv on pi.local"]],
         "the mount folder is named after path and server (S-NET-302)");
    NSArray *arguments = [mounter sshfsArgumentsFor:sftp mountPoint:point withPassword:NO];
    NSString *joined = [arguments componentsJoinedByString:@" "];
    PASS([[arguments firstObject] isEqual:@"ada@pi.local:/srv"] && [arguments containsObject:point],
         "sshfs gets the remote and the mount point as words of their own");
    PASS([joined rangeOfString:@"StrictHostKeyChecking=accept-new"].location != NSNotFound &&
             [joined rangeOfString:@"BatchMode=yes"].location != NSNotFound &&
             [joined rangeOfString:[@"UserKnownHostsFile="
                                       stringByAppendingString:mounter.knownHostsFile]]
                     .location != NSNotFound,
         "the first attempt sends no password and records the host key");
    joined = [[mounter sshfsArgumentsFor:sftp mountPoint:point
                            withPassword:YES] componentsJoinedByString:@" "];
    PASS([joined rangeOfString:@"StrictHostKeyChecking=yes"].location != NSNotFound &&
             [joined rangeOfString:@"password_stdin"].location != NSNotFound &&
             [joined rangeOfString:@"BatchMode"].location == NSNotFound,
         "a password goes only to a server whose key is recorded (S-NET-401)");
    GWServerAddress *six = [GWServerAddress addressWithString:@"sftp://ada@[fe80::1]/srv"
                                                        error:NULL];
    PASS_EQUAL([[mounter sshfsArgumentsFor:six mountPoint:point withPassword:NO] firstObject],
               @"ada@[fe80::1]:/srv", "an IPv6 host reaches sshfs in brackets (S-NET-205)");
    GWNetworkMounter *bsd = Mounter(GWSystemFreeBSD, root, @[]);
    GWServerAddress *discovered =
        [GWServerAddress addressWithService:Service(@"pi", @"pi.local", @"10.0.0.7",
                                                    GWNetworkProtocolSFTP, GWNetworkSourceMDNS)];
    joined = [[bsd sshfsArgumentsFor:discovered mountPoint:point
                        withPassword:NO] componentsJoinedByString:@" "];
    PASS([joined hasPrefix:@"10.0.0.7:"] &&
             [joined rangeOfString:@"HostKeyAlias=pi.local"].location != NSNotFound,
         "the BSDs get the address of a .local host, the key stays the name's (S-NET-303)");

    [commands removeAllObjects];
    Answer(@"sshfs",
           @[ @[ @1, @"ada@pi.local: Permission denied (publickey,password)." ], @[ @0, @"" ] ]);
    NSString *mounted = nil;
    error = nil;
    GWMountResult result = [mounter mount:sftp
                                     user:nil
                                 password:nil
                                    guest:NO
                               mountPoint:&mounted
                                    error:&error];
    PASS(result == GWMountNeedsPassword, "a refused key login asks for a password");
    PASS(![files fileExistsAtPath:point], "the attempt leaves no folder behind (S-NET-502)");
    result = [mounter mount:sftp
                       user:@"ada"
                   password:@"pw"
                      guest:NO
                 mountPoint:&mounted
                      error:&error];
    PASS(result == GWMountDone && [mounted isEqual:point], "the second attempt mounts");
    PASS([[inputs lastObject] isEqual:@"pw\n"] &&
             [Joined([commands count] - 1) rangeOfString:@"pw"].location == NSNotFound,
         "the password is on standard input, never on the command line (S-NET-402)");
    [files removeItemAtPath:point error:NULL];

    Answer(
        @"sshfs", @[ @[
          @1,
          @"@@@ WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED! @@@\nHost key verification failed."
        ] ]);
    result = [mounter mount:sftp user:nil password:nil guest:NO mountPoint:&mounted error:&error];
    PASS(result == GWMountFailed && [error rangeOfString:@"identity"].location != NSNotFound,
         "a changed host key fails with a message saying so");
    Answer(@"sshfs", @[ @[ @-2, @"" ] ]);
    result = [mounter mount:sftp user:nil password:nil guest:NO mountPoint:&mounted error:&error];
    PASS(result == GWMountFailed && [error rangeOfString:@"did not answer"].location != NSNotFound,
         "a tool past its deadline fails the attempt (S-NET-307)");

    GWMountEntry *live = [[[GWMountEntry alloc] initWithMountPoint:@"/tmp/x/srv on pi.local"
                                                            device:@"ada@pi.local:/srv"
                                                    fileSystemType:@"fuse.sshfs"
                                                           options:@"rw"] autorelease];
    GWNetworkMounter *again = Mounter(GWSystemLinux, root, @[ live ]);
    [commands removeAllObjects];
    Answer(@"stat", @[ @[ @0, @"" ] ]);
    result = [again mount:sftp user:nil password:nil guest:NO mountPoint:&mounted error:&error];
    PASS([again existingMountOf:sftp] == live && result == GWMountDone &&
             [mounted isEqual:@"/tmp/x/srv on pi.local"] && [Joined(0) hasPrefix:@"stat"] &&
             [commands count] == 1,
         "a live mount of the server is reused (S-NET-304)");
    [commands removeAllObjects];
    Answer(@"stat", @[ @[ @-2, @"" ] ]);
    Answer(@"sshfs", @[ @[ @0, @"" ] ]);
    result = [again mount:sftp user:nil password:nil guest:NO mountPoint:&mounted error:&error];
    PASS([Joined(1) isEqual:@"fusermount3 -u /tmp/x/srv on pi.local"] && result == GWMountDone,
         "a dead mount is unmounted first, then mounted again");
    [files removeItemAtPath:[again mountPointFor:sftp] error:NULL];

    GWServerAddress *bare = [GWServerAddress addressWithString:@"smb://nas" error:NULL];
    PASS([mounter mount:bare user:nil password:nil guest:NO mountPoint:&mounted
                  error:&error] == GWMountNeedsShare,
         "an SMB address without a share asks for one (S-NET-204)");
    Answer(@"smbclient",
           @[ @[ @0, @"Disk|Music|\nDisk|Photos|family\nIPC|IPC$|IPC Service\nDisk|print$|\n" ] ]);
    PASS([[mounter sharesOfServer:bare] isEqual:(@[ @"Music", @"Photos" ])],
         "the share list keeps disk shares, not the hidden ones");
    END_SET("S-NET-301 to S-NET-304, S-NET-401 mounting")

    START_SET("S-NET-404 algorithms a server is limited to, after asking")
    NSString *kexLine = @"Unable to negotiate with 192.168.178.24 port 22: no matching key "
                        @"exchange method found. Their offer: diffie-hellman-group1-sha1,"
                        @"diffie-hellman-group14-sha1,kexguess2@matt.ucc.asn.au";
    NSString *cipherLine = @"Unable to negotiate with 192.168.178.24 port 22: no matching cipher "
                           @"found. Their offer: aes128-cbc,3des-cbc";
    NSDictionary *failure = [GWNetworkMounter
        negotiationFailureIn:
            [@"Warning: Permanently added '192.168.178.24' (RSA) to the list of known hosts.\n"
                stringByAppendingString:kexLine]];
    PASS([[failure objectForKey:@"option"] isEqual:@"KexAlgorithms"] &&
             [[failure objectForKey:@"query"] isEqual:@"kex"] &&
             [[failure objectForKey:@"offer"]
                 isEqual:(@[
                   @"diffie-hellman-group1-sha1", @"diffie-hellman-group14-sha1",
                   @"kexguess2@matt.ucc.asn.au"
                 ])] &&
             [[failure objectForKey:@"line"] isEqual:kexLine],
         "ssh's line on a key exchange gives the option and the server's offer");
    failure = [GWNetworkMounter
        negotiationFailureIn:@"Unable to negotiate with 10.0.0.1 port 2222: no matching host key "
                             @"type found. Their offer: ssh-rsa,ssh-dss\n"];
    PASS([[failure objectForKey:@"option"] isEqual:@"HostKeyAlgorithms"] &&
             [[failure objectForKey:@"offer"] isEqual:(@[ @"ssh-rsa", @"ssh-dss" ])],
         "and on a host key type");
    failure = [GWNetworkMounter negotiationFailureIn:cipherLine];
    PASS([[failure objectForKey:@"option"] isEqual:@"Ciphers"] &&
             [[failure objectForKey:@"offer"] isEqual:(@[ @"aes128-cbc", @"3des-cbc" ])],
         "and on a cipher");
    failure = [GWNetworkMounter
        negotiationFailureIn:@"Unable to negotiate with 10.0.0.1 port 22: no matching MAC found. "
                             @"Their offer: hmac-md5,hmac-sha1"];
    PASS([[failure objectForKey:@"option"] isEqual:@"MACs"] &&
             [[failure objectForKey:@"query"] isEqual:@"mac"] &&
             [[failure objectForKey:@"offer"] isEqual:(@[ @"hmac-md5", @"hmac-sha1" ])],
         "and on a MAC");
    failure = [GWNetworkMounter
        negotiationFailureIn:@"no matching cipher found: client aes128-ctr,aes256-ctr server "
                             @"aes128-cbc,3des-cbc"];
    PASS([[failure objectForKey:@"offer"] isEqual:(@[ @"aes128-cbc", @"3des-cbc" ])],
         "and in the words of clients before OpenSSH 7.0");
    PASS([GWNetworkMounter negotiationFailureIn:@"ada@h: Permission denied (publickey)."] == nil &&
             [GWNetworkMounter negotiationFailureIn:nil] == nil,
         "another reason is no failure to agree");

    PASS_EQUAL([GWNetworkMounter questionForServer:@"RitaSchlafzimmer.local"
                                        algorithms:@{
                                          @"KexAlgorithms" : @[ @"diffie-hellman-group14-sha1" ]
                                        }],
               @"The server \"RitaSchlafzimmer.local\" only supports the older key exchange "
               @"method diffie-hellman-group14-sha1, which is less secure.  Do you want to "
               @"connect using it?",
               "one algorithm is asked about by name");
    NSDictionary *several = @{
      @"Ciphers" : @[ @"aes128-cbc", @"3des-cbc" ],
      @"KexAlgorithms" : @[ @"diffie-hellman-group1-sha1" ]
    };
    PASS_EQUAL([GWNetworkMounter questionForServer:@"box" algorithms:several],
               @"The server \"box\" only supports older methods, which are less secure: the "
               @"key exchange method diffie-hellman-group1-sha1, the ciphers aes128-cbc, "
               @"3des-cbc.  Do you want to connect using them?",
               "several are asked about together, in the order of ssh's options");

    Answer(@"ssh", @[]);
    __block NSDictionary *stored = nil;
    GWNetworkMounter *asking = Mounter(GWSystemLinux, root, @[]);
    asking.runner = FakeServer();
    asking.approvalReader = [[^NSDictionary *(void) {
      return stored;
    } copy] autorelease];
    asking.approvalWriter = [[^(NSDictionary *all) {
      [stored release];
      stored = [all copy];
    } copy] autorelease];
    sshLists = @{
      @"kex" : @"curve25519-sha256\ndiffie-hellman-group14-sha1\ndiffie-hellman-group1-sha1\n",
      @"key" : @"ssh-ed25519\nssh-rsa\n",
      @"cipher" : @"aes128-ctr\naes128-cbc\n",
      @"mac" : @"hmac-sha2-256\nhmac-sha1\n"
    };
    sshCommands = [NSMutableArray array];
    serverSays = [NSMutableArray arrayWithObjects:kexLine, cipherLine, nil];
    GWServerAddress *box = [GWServerAddress addressWithString:@"sftp://ada@192.168.178.24/srv"
                                                        error:NULL];
    NSDictionary *proposal = nil;
    NSString *said = nil, *mountedAt = nil;
    GWMountResult asked = [asking mount:box
                                   user:nil
                               password:nil
                                  guest:NO
                             algorithms:nil
                               remember:NO
                               proposal:&proposal
                             mountPoint:&mountedAt
                                  error:&said];
    PASS(asked == GWMountNeedsAlgorithms &&
             [proposal isEqual:(@{
                         @"KexAlgorithms" :
                             @[ @"diffie-hellman-group1-sha1", @"diffie-hellman-group14-sha1" ]
                       })] &&
             [said isEqual:kexLine],
         "a server offering only older key exchanges the client has asks about those, in the "
         "server's order, the ones the client lacks left out");
    PASS([[sshCommands objectAtIndex:0] rangeOfString:@"KexAlgorithms"].location == NSNotFound &&
             stored == nil && ![files fileExistsAtPath:[asking mountPointFor:box]],
         "nothing is weakened, remembered or left behind before the user agreed");
    asked = [asking mount:box
                     user:nil
                 password:nil
                    guest:NO
               algorithms:proposal
                 remember:YES
                 proposal:&proposal
               mountPoint:&mountedAt
                    error:&said];
    PASS(
        [[sshCommands objectAtIndex:1] hasSuffix:@" -o KexAlgorithms=+diffie-hellman-group1-sha1\\,"
                                                 @"diffie-hellman-group14-sha1"],
        "the retry appends exactly those to the defaults (%s)",
        [[sshCommands objectAtIndex:1] UTF8String]);
    PASS(asked == GWMountNeedsAlgorithms &&
             [proposal isEqual:(@{
                         @"KexAlgorithms" :
                             @[ @"diffie-hellman-group1-sha1", @"diffie-hellman-group14-sha1" ],
                         @"Ciphers" : @[ @"aes128-cbc" ]
                       })] &&
             stored == nil,
         "a cipher found missing next is asked about with what was allowed so far");
    asked = [asking mount:box
                     user:nil
                 password:nil
                    guest:NO
               algorithms:proposal
                 remember:YES
                 proposal:&proposal
               mountPoint:&mountedAt
                    error:&said];
    PASS(asked == GWMountDone &&
             [[[asking approvedAlgorithmsFor:box] objectForKey:@"Ciphers"]
                 isEqual:@[ @"aes128-cbc" ]] &&
             [[stored allKeys] isEqual:@[ @"192.168.178.24:22" ]],
         "allowed and remembered, it mounts and is kept for that server and port");
    [files removeItemAtPath:mountedAt error:NULL];
    proposal = nil;
    asked = [asking mount:box user:nil password:nil guest:NO mountPoint:&mountedAt error:&said];
    PASS(asked == GWMountDone &&
             [[sshCommands lastObject]
                 hasSuffix:@" -o KexAlgorithms=+diffie-hellman-group1-sha1\\,"
                           @"diffie-hellman-group14-sha1 -o Ciphers=+aes128-cbc"],
         "the next connection uses them without asking");
    [files removeItemAtPath:mountedAt error:NULL];
    GWServerAddress *other = [GWServerAddress addressWithString:@"sftp://192.168.178.24:2222/srv"
                                                          error:NULL];
    asked = [asking mount:other user:nil password:nil guest:NO mountPoint:&mountedAt error:&said];
    PASS(asked == GWMountDone &&
             [[sshCommands lastObject] rangeOfString:@"Algorithms"].location == NSNotFound,
         "another port of the host gets none of them");
    [files removeItemAtPath:mountedAt error:NULL];

    [serverSays addObject:@"@    WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED!     @\n"
                          @"Host key verification failed.\n"];
    asked = [asking mount:box user:nil password:nil guest:NO mountPoint:&mountedAt error:&said];
    PASS(asked == GWMountFailed && [asking approvedAlgorithmsFor:box] == nil,
         "a changed host key forgets what was allowed for the server");

    [serverSays addObject:@"Unable to negotiate with 192.168.178.24 port 22: no matching key "
                          @"exchange method found. Their offer: kexguess2@matt.ucc.asn.au\n"];
    proposal = nil;
    asked = [asking mount:box
                     user:nil
                 password:nil
                    guest:NO
               algorithms:nil
                 remember:YES
                 proposal:&proposal
               mountPoint:&mountedAt
                    error:&said];
    PASS(asked == GWMountFailed && proposal == nil &&
             [said rangeOfString:@"no key exchange method in common"].location != NSNotFound &&
             [said rangeOfString:@"Their offer: kexguess2@matt.ucc.asn.au"].location != NSNotFound,
         "with nothing in common there is no question, and the reason says so (%s)",
         [said UTF8String]);

    [serverSays addObject:kexLine];
    asked = [asking mount:box
                     user:nil
                 password:nil
                    guest:NO
               algorithms:@{
                 @"KexAlgorithms" : @[ @"diffie-hellman-group14-sha1" ]
               }
                 remember:NO
                 proposal:&proposal
               mountPoint:&mountedAt
                    error:&said];
    PASS(asked == GWMountNeedsAlgorithms &&
             [[proposal objectForKey:@"KexAlgorithms"]
                 isEqual:(@[ @"diffie-hellman-group14-sha1", @"diffie-hellman-group1-sha1" ])],
         "what was allowed and did not do is not asked about again");
    [serverSays removeAllObjects];
    asked = [asking mount:box
                     user:nil
                 password:nil
                    guest:NO
               algorithms:proposal
                 remember:NO
                 proposal:&proposal
               mountPoint:&mountedAt
                    error:&said];
    PASS(asked == GWMountDone && [asking approvedAlgorithmsFor:box] == nil,
         "allowed once without remembering, it is not kept");
    [files removeItemAtPath:mountedAt error:NULL];
    [stored release];
    [answers removeObjectForKey:@"ssh"];
    END_SET("S-NET-404 algorithms a server is limited to, after asking")

    START_SET("S-NET-503 the reason ssh gave is shown")
    Answer(@"ssh", @[]);
    GWNetworkMounter *told = Mounter(GWSystemLinux, root, @[]);
    told.runner = FakeSSHFS();
    GWServerAddress *box = [GWServerAddress addressWithString:@"sftp://ada@192.168.178.24/srv"
                                                        error:NULL];
    NSString *reason = nil, *point = nil;
    NSString *offer = @"Unable to negotiate with 192.168.178.24 port 22: no matching key "
                      @"exchange method found. Their offer: "
                      @"diffie-hellman-group1-sha1,kexguess2@matt.ucc.asn.au";
    sshLogSays = [NSString stringWithFormat:@"Warning: Permanently added '192.168.178.24' (RSA) "
                                            @"to the list of known hosts.\n%@\n",
                                            offer];
    GWMountResult said = [told mount:box
                                user:nil
                            password:nil
                               guest:NO
                          mountPoint:&point
                               error:&reason];
    PASS(said == GWMountFailed &&
             [reason rangeOfString:@"no key exchange method in common"].location != NSNotFound &&
             [reason rangeOfString:offer].location != NSNotFound &&
             [reason rangeOfString:@"Connection reset"].location == NSNotFound,
         "a failed negotiation says so in plain words, ssh's own line kept (%s)",
         [reason UTF8String]);
    PASS(sshLogUsed != nil &&
             [[sshLogUsed stringByDeletingLastPathComponent]
                 isEqual:[told.knownHostsFile stringByDeletingLastPathComponent]] &&
             ![files fileExistsAtPath:sshLogUsed],
         "ssh logs to a private file beside the known hosts, removed after the attempt");

    sshLogSays = @"ada@192.168.178.24: Permission denied (publickey,password).\n";
    said = [told mount:box user:nil password:nil guest:NO mountPoint:&point error:&reason];
    PASS(said == GWMountNeedsPassword, "a refused key login asks for a password");
    reason = nil;
    said = [told mount:box user:@"ada" password:@"pw" guest:NO mountPoint:&point error:&reason];
    PASS(said == GWMountFailed &&
             [reason rangeOfString:@"user name or password"].location != NSNotFound &&
             [reason rangeOfString:@"Permission denied (publickey,password)"].location !=
                 NSNotFound,
         "a refused password says so (%s)", [reason UTF8String]);

    sshLogSays = @"@@@@@@@@@@@\n@    WARNING: REMOTE HOST IDENTIFICATION HAS CHANGED!     @\n"
                 @"Host key verification failed.\n";
    said = [told mount:box user:nil password:nil guest:NO mountPoint:&point error:&reason];
    PASS(said == GWMountFailed && [reason rangeOfString:@"identity"].location != NSNotFound,
         "a changed host key says the identity changed (%s)", [reason UTF8String]);

    sshLogSays = @"ssh: connect to host 192.168.178.24 port 22: Connection refused\n";
    said = [told mount:box user:nil password:nil guest:NO mountPoint:&point error:&reason];
    PASS(said == GWMountFailed &&
             [reason rangeOfString:@"refused the connection"].location != NSNotFound &&
             [reason rangeOfString:@"port 22: Connection refused"].location != NSNotFound,
         "a refused connection says so (%s)", [reason UTF8String]);

    sshLogSays = @"";
    said = [told mount:box user:nil password:nil guest:NO mountPoint:&point error:&reason];
    PASS(said == GWMountFailed && [reason isEqual:@"read: Connection reset by peer"],
         "when ssh said nothing, sshfs's own line is shown (%s)", [reason UTF8String]);
    [answers removeObjectForKey:@"ssh"];
    END_SET("S-NET-503 the reason ssh gave is shown")

    START_SET("S-NET-305 unmounting")
    NSString *made = [root stringByAppendingPathComponent:@"Volumes/share on h"];
    [files createDirectoryAtPath:made withIntermediateDirectories:YES attributes:nil error:NULL];
    GWMountEntry *share = [[[GWMountEntry alloc] initWithMountPoint:made
                                                             device:@"h:/share"
                                                     fileSystemType:@"fuse.sshfs"
                                                            options:@"rw"] autorelease];
    GWNetworkMounter *unmounter = Mounter(GWSystemLinux, root, @[ share ]);
    [commands removeAllObjects];
    Answer(@"fusermount3", @[ @[ @0, @"" ] ]);
    PASS([unmounter unmountPath:made error:&error] &&
             [Joined(0) isEqual:[@"fusermount3 -u " stringByAppendingString:made]],
         "an sshfs share is unmounted as the user");
    PASS(![files fileExistsAtPath:made], "the empty mount folder is removed");
    END_SET("S-NET-305 unmounting")

    START_SET("S-NET-308, S-NET-402 SMB through smbnetfs")
    GWNetworkMounter *smbMounter = Mounter(GWSystemLinux, root, @[]);
    NSString *mounted = nil;
    GWMountResult result;
    FakeSMB(smbMounter);
    GWServerAddress *smb = [GWServerAddress addressWithString:@"smb://nas/Music" error:NULL];
    NSString *configuration = [smbMounter smbnetfsConfigurationFor:smb
                                                              user:nil
                                                          password:nil
                                                             error:NULL];
    NSArray *lines = [configuration componentsSeparatedByString:@"\n"];
    PASS([lines containsObject:@"smbnetfs_debug 0"] &&
             [lines containsObject:@"smb_debug_level 0"] &&
             [lines containsObject:@"smb_timeout 8000"] &&
             [lines containsObject:@"show_$_shares \"false\""],
         "no debug output, an 8 s timeout and hidden $ shares");
    PASS([lines containsObject:@"use_libsecret \"false\""],
         "no desktop keyring is asked for passwords (S-NET-402)");
    PASS([lines containsObject:@"auth \"nas\" \"guest\" \"\""] &&
             [lines containsObject:@"host \"nas\" visible=true"],
         "without a user name the guest, and one host line for the server");
    configuration = [smbMounter smbnetfsConfigurationFor:smb
                                                    user:@"HOME\\ada"
                                                password:@"se cret"
                                                   error:NULL];
    PASS([[configuration componentsSeparatedByString:@"\n"]
             containsObject:@"auth \"nas\" \"HOME/ada\" \"se cret\""],
         "DOMAIN\\user is passed as DOMAIN/user, with the password");
    error = nil;
    PASS([smbMounter smbnetfsConfigurationFor:smb user:@"ada" password:@"a\"b"
                                        error:&error] == nil &&
             [error isEqual:@"The user name or password contains a character that cannot be "
                            @"passed to smbnetfs."],
         "a double quote is refused, not escaped");
    PASS([smbMounter smbnetfsConfigurationFor:smb user:@"a\nb" password:@"" error:NULL] == nil &&
             [smbMounter smbnetfsConfigurationFor:smb user:@"ada" password:@"a\rb"
                                            error:NULL] == nil,
         "so is a line break");
    GWServerAddress *found =
        [GWServerAddress addressWithService:Service(@"NAS", @"nas.local", @"10.0.0.9",
                                                    GWNetworkProtocolSMB, GWNetworkSourceMDNS)];
    PASS([[[smbMounter smbnetfsConfigurationFor:found user:nil password:nil
                                          error:NULL] componentsSeparatedByString:@"\n"]
             containsObject:@"host \"10.0.0.9\" visible=true"],
         "a found server is named by its address (S-NET-303)");

    NSString *smbPoint = [smbMounter mountPointFor:smb];
    NSString *private = [smbMounter.configurationFolder
        stringByAppendingPathComponent:[smbPoint lastPathComponent]];
    ResetSMB(3, YES, @"");
    error = nil;
    result = [smbMounter mount:smb
                          user:@"ada"
                      password:@"pw"
                         guest:NO
                    mountPoint:&mounted
                         error:&error];
    PASS(result == GWMountDone &&
             [mounted isEqual:[smbPoint stringByAppendingPathComponent:@"nas/Music"]],
         "the share opens as MOUNTPOINT/SERVER/SHARE");
    PASS([started isEqual:(@[ @"smbnetfs", @"-f", smbPoint ])],
         "smbnetfs runs in the foreground on the mount folder (S-NET-301)");
    PASS([[startedEnvironment objectForKey:@"HOME"] isEqual:private],
         "its home is the private folder of this mount");
    PASS(startedModes[0] == 0700 && startedModes[1] == 0700 && startedModes[2] == 0600,
         "the private folder is 0700, the configuration 0600");
    PASS([startedSMBConf isEqual:@""], "an empty smb.conf is given");
    PASS([startedConfiguration rangeOfString:@"auth \"nas\" \"ada\" \"pw\""].location !=
                 NSNotFound &&
             [[started componentsJoinedByString:@" "] rangeOfString:@"pw"].location == NSNotFound,
         "the password is in the configuration, never on the command line (S-NET-402)");
    NSString *listing =
        [@"ls " stringByAppendingString:[smbPoint stringByAppendingPathComponent:@"nas"]];
    PASS(probes == 3 && [Joined(0) isEqual:listing],
         "the mount is waited for, then the server's folder is listed once");
    FakeProcess *serving = [[process retain] autorelease];
    PASS([smbMounter unmountPath:smbPoint error:&error] && serving.terminated,
         "unmounting ends the process (S-NET-305)");
    PASS(Gone(private) && Gone(smbPoint), "and removes the private and the mount folder");

    ResetSMB(1, YES, @"");
    [smbMounter mount:smb user:nil password:nil guest:NO mountPoint:&mounted error:&error];
    serving = [[process retain] autorelease];
    [serving end];
    {
      NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:5];
      while (!Gone(private) && [limit timeIntervalSinceNow] > 0) {
        usleep(20000);
      }
    }
    PASS(Gone(private) && Gone(smbPoint),
         "a mount ended by another tool still loses its private folder");

    ResetSMB(1, YES, @"");
    Answer(@"ls", @[ @[ @2, @"ls: cannot open directory: Permission denied" ] ]);
    result = [smbMounter mount:smb user:nil password:nil guest:NO mountPoint:&mounted error:&error];
    PASS(result == GWMountNeedsPassword &&
             [startedConfiguration rangeOfString:@"\"guest\""].location != NSNotFound,
         "the guest is tried first; refused, credentials are asked for");
    PASS(process.terminated && Gone(private) && Gone(smbPoint),
         "the failed attempt ends the tool and leaves nothing behind (S-NET-502)");

    ResetSMB(1, YES, @"");
    Answer(@"ls", @[ @[ @2, @"Permission denied" ] ]);
    error = nil;
    result = [smbMounter mount:smb
                          user:@"ada"
                      password:@"bad"
                         guest:NO
                    mountPoint:&mounted
                         error:&error];
    PASS(result == GWMountFailed &&
             [error isEqual:@"Could not connect to nas.  Check the user name and password."] &&
             Gone(private) && Gone(smbPoint),
         "refused credentials fail the attempt with the message");

    ResetSMB(0, NO, @"fuse: device not found, try 'modprobe fuse' first\n");
    error = nil;
    result = [smbMounter mount:smb
                          user:nil
                      password:nil
                         guest:YES
                    mountPoint:&mounted
                         error:&error];
    PASS(result == GWMountFailed &&
             [error rangeOfString:@"device not found"].location != NSNotFound && Gone(private) &&
             Gone(smbPoint),
         "a tool that ends before the mount fails with its first error line");

    ResetSMB(0, YES, @"");
    smbMounter.mountDeadline = 0.6;
    error = nil;
    result = [smbMounter mount:smb
                          user:nil
                      password:nil
                         guest:YES
                    mountPoint:&mounted
                         error:&error];
    PASS(result == GWMountFailed &&
             [error rangeOfString:@"did not answer"].location != NSNotFound && process.terminated &&
             Gone(private) && Gone(smbPoint),
         "a mount that does not come up in time is ended (S-NET-307)");

    [files createDirectoryAtPath:[smbMounter.configurationFolder
                                     stringByAppendingPathComponent:@"Left over"]
        withIntermediateDirectories:YES
                         attributes:nil
                              error:NULL];
    ResetSMB(1, YES, @"");
    [smbMounter mount:smb user:nil password:nil guest:YES mountPoint:&mounted error:&error];
    PASS(Gone([smbMounter.configurationFolder stringByAppendingPathComponent:@"Left over"]),
         "a private folder of a mount that is gone is removed");
    [smbMounter unmountPath:smbPoint error:NULL];

    GWNetworkMounter *noTool = Mounter(GWSystemOpenBSD, root, @[]);
    noTool.toolLocator = [[^NSString *(NSString *name) {
      return (NSString *)nil;
    } copy] autorelease];
    error = nil;
    PASS([noTool mount:smb user:nil password:nil guest:NO mountPoint:&mounted
                  error:&error] == GWMountFailed &&
             [error isEqual:@"smbnetfs is needed to connect to SMB servers, and it is not "
                            @"installed."],
         "without smbnetfs the message names it (S-NET-301)");
    END_SET("S-NET-308, S-NET-402 SMB through smbnetfs")

    START_SET("S-NET-202, S-NET-309 WebDAV spellings and AVFS")
    NSArray *spellings = @[
      @[ @"dav://h:8080/x", @"dav://h:8080/x" ], @[ @"webdav://h:8080/x", @"dav://h:8080/x" ],
      @[ @"WebDAV://h/x/", @"dav://h/x" ], @[ @"http://h/x", @"dav://h/x" ],
      @[ @"davs://h/x", @"davs://h/x" ], @[ @"webdavs://u@h:8443/x", @"davs://u@h:8443/x" ],
      @[ @"WEBDAVS://h", @"davs://h" ], @[ @"https://h/x", @"davs://h/x" ]
    ];
    for (NSArray *spelling in spellings) {
      GWServerAddress *dav = [GWServerAddress addressWithString:[spelling objectAtIndex:0]
                                                          error:NULL];
      PASS_EQUAL([dav URLString], [spelling objectAtIndex:1], "%s is kept as %s",
                 [[spelling objectAtIndex:0] UTF8String], [[spelling objectAtIndex:1] UTF8String]);
    }
    PASS([GWServerAddress addressWithString:@"webdav://h" error:NULL].protocol ==
                 GWNetworkProtocolWebDAV &&
             [GWServerAddress addressWithString:@"webdavs://h" error:NULL].protocol ==
                 GWNetworkProtocolWebDAVS,
         "webdav:// is WebDAV and webdavs:// WebDAV over TLS, as in the old application");

    NSString *avfs = [root stringByAppendingPathComponent:@"avfs"];
    GWNetworkMounter *davMounter = Mounter(GWSystemLinux, root, @[]);
    davMounter.avfsFolder = avfs;
    GWServerAddress *dav = [GWServerAddress addressWithString:@"webdav://127.0.0.1:8099/dav"
                                                        error:NULL];
    NSString *davFolder = [avfs stringByAppendingPathComponent:@"#dav:http:127.0.0.1:8099/dav"];
    PASS_EQUAL([davMounter avfsPathFor:dav], davFolder, "a WebDAV folder in the AVFS tree");
    PASS_EQUAL(
        [davMounter avfsPathFor:[GWServerAddress addressWithString:@"davs://cloud" error:NULL]],
        [avfs stringByAppendingPathComponent:@"#dav:https:cloud"], "over TLS, and without a path");
    PASS_EQUAL([davMounter avfsPathFor:[GWServerAddress addressWithString:@"dav://[fe80::1]:81/a"
                                                                    error:NULL]],
               [avfs stringByAppendingPathComponent:@"#dav:http:[fe80::1]:81/a"],
               "an IPv6 host in brackets");

    [commands removeAllObjects];
    [inputs removeAllObjects];
    [answers removeAllObjects];
    Answer(@"ls", @[ @[
             @2, [NSString stringWithFormat:@"ls: cannot access '%@': Permission "
                                            @"denied\n",
                                            davFolder]
           ] ]);
    error = nil;
    NSString *mounted = nil;
    PASS([davMounter mount:dav user:nil password:nil guest:NO mountPoint:&mounted
                     error:&error] == GWMountNeedsPassword,
         "a server that wants a login asks for one");
    PASS([Joined(0) isEqual:[@"avfsd " stringByAppendingString:avfs]] &&
             [Joined(1) isEqual:[@"ls " stringByAppendingString:davFolder]] &&
             [commands count] == 2,
         "AVFS is started on its folder, then the server's folder is listed (%s)",
         [[commands description] UTF8String]);

    GWMountEntry *running = [[[GWMountEntry alloc] initWithMountPoint:avfs
                                                               device:@"avfsd"
                                                       fileSystemType:@"fuse.avfsd"
                                                              options:@"rw"] autorelease];
    GWNetworkMounter *davAgain = Mounter(GWSystemLinux, root, @[ running ]);
    davAgain.avfsFolder = avfs;
    [commands removeAllObjects];
    [inputs removeAllObjects];
    Answer(@"ls", @[ @[ @0, @"davmarker.txt\n" ] ]);
    PASS([davAgain mount:dav
                    user:@"davuser"
                password:@"davpass"
                   guest:NO
              mountPoint:&mounted
                   error:&error] == GWMountDone &&
             [mounted isEqual:davFolder],
         "with a login the server's folder in the AVFS tree opens");
    NSString *account = [avfs stringByAppendingPathComponent:@"#dav_ctl:127.0.0.1@"];
    NSString *writeUser = [NSString stringWithFormat:@"dd of=%@/username conv=notrunc", account];
    NSString *writePassword =
        [NSString stringWithFormat:@"dd of=%@/password conv=notrunc", account];
    PASS([Joined(0) hasPrefix:@"stat "] && [Joined(1) isEqual:writeUser] &&
             [Joined(2) isEqual:writePassword] && [Joined(3) hasPrefix:@"ls "] &&
             [commands count] == 4,
         "a running AVFS is used, and the login goes to its control files for the server "
         "(%s)",
         [[commands description] UTF8String]);
    PASS([[inputs objectAtIndex:1] isEqual:@"davuser\n"] &&
             [[inputs objectAtIndex:2] isEqual:@"davpass\n"] &&
             [[[commands valueForKey:@"description"] componentsJoinedByString:@" "]
                 rangeOfString:@"davpass"]
                     .location == NSNotFound,
         "the password is written to AVFS, never put on a command line (S-NET-402)");

    [commands removeAllObjects];
    Answer(@"stat", @[ @[ @1, @"stat: Transport endpoint is not connected\n" ] ]);
    Answer(@"ls", @[ @[ @0, @"" ] ]);
    [davAgain mount:dav user:nil password:nil guest:NO mountPoint:&mounted error:&error];
    PASS([Joined(1) isEqual:[@"fusermount3 -u " stringByAppendingString:avfs]] &&
             [Joined(2) isEqual:[@"avfsd " stringByAppendingString:avfs]],
         "an AVFS that stopped answering is unmounted and started again (%s)",
         [[commands description] UTF8String]);
    [answers removeObjectForKey:@"stat"];

    Answer(@"ls", @[ @[ @2, @"ls: cannot access 'x': Permission denied\n" ] ]);
    error = nil;
    PASS([davAgain mount:dav
                    user:@"davuser"
                password:@"wrong"
                   guest:NO
              mountPoint:&mounted
                   error:&error] == GWMountFailed &&
             [error isEqual:@"The server did not accept the user name or password."],
         "a login the server refuses says so");
    Answer(@"ls", @[ @[ @2, @"ls: cannot access 'x': Connection refused\n" ] ]);
    [davAgain mount:dav user:nil password:nil guest:NO mountPoint:&mounted error:&error];
    PASS_EQUAL(error, @"No WebDAV server answers at this address.", "a closed port says so");
    Answer(@"ls", @[ @[ @2, @"ls: cannot access 'x': No such file or directory\n" ] ]);
    [davAgain mount:dav user:nil password:nil guest:NO mountPoint:&mounted error:&error];
    PASS_EQUAL(error, @"The folder was not found on the server.", "a missing folder says so");
    Answer(@"ls", @[ @[ @-2, @"" ] ]);
    [davAgain mount:dav user:nil password:nil guest:NO mountPoint:&mounted error:&error];
    PASS([error rangeOfString:@"did not answer"].location != NSNotFound,
         "a listing past its deadline fails the attempt (S-NET-307)");
    [commands removeAllObjects];
    PASS([davAgain mount:[GWServerAddress addressWithString:@"dav://h/a#b" error:NULL]
                    user:nil
                password:nil
                   guest:NO
              mountPoint:&mounted
                   error:&error] == GWMountFailed &&
             [commands count] == 0,
         "a # in the address, which AVFS would read as its own, is refused");
    PASS([davAgain unmountPath:davFolder error:&error] && [commands count] == 0,
         "a WebDAV folder has nothing of its own to unmount");
    GWNetworkMounter *noTool = Mounter(GWSystemOpenBSD, root, @[]);
    noTool.toolLocator = [[^NSString *(NSString *name) {
      return (NSString *)nil;
    } copy] autorelease];
    noTool.avfsFolder = avfs;
    PASS([noTool mount:dav user:nil password:nil guest:NO mountPoint:&mounted
                  error:&error] == GWMountFailed &&
             [error isEqual:@"AVFS is needed to connect to WebDAV servers, and it is not "
                            @"installed."],
         "without AVFS the message names it (S-NET-301)");
    [answers removeAllObjects];
    END_SET("S-NET-202, S-NET-309 WebDAV spellings and AVFS")

    START_SET("S-NET-501 the alert names the server, not a folder")
    NSArray *servers = @[
      @[ @"dav://127.0.0.1:8099/dav", @"127.0.0.1:8099" ], @[ @"dav://h:80/a/b", @"h" ],
      @[ @"davs://h:443/a", @"h" ], @[ @"davs://h:8443/a", @"h:8443" ],
      @[ @"sftp://host/some/folder", @"host" ], @[ @"sftp://u@host:22/x", @"host" ],
      @[ @"sftp://host:2222/x", @"host:2222" ], @[ @"smb://nas/Music", @"nas" ],
      @[ @"smb://nas:139/Music", @"nas:139" ], @[ @"sftp://[fe80::1]:2200/x", @"[fe80::1]:2200" ]
    ];
    for (NSArray *server in servers) {
      PASS_EQUAL([[GWServerAddress addressWithString:[server objectAtIndex:0]
                                               error:NULL] serverName],
                 [server objectAtIndex:1], "%s names the server %s",
                 [[server objectAtIndex:0] UTF8String], [[server objectAtIndex:1] UTF8String]);
    }
    GWServerAddress *named = [[GWServerAddress
        addressWithService:Service(@"NAS", @"nas.local", @"10.0.0.9", GWNetworkProtocolSMB,
                                   GWNetworkSourceMDNS)] addressWithShare:@"Music"];
    PASS_EQUAL([named serverName], @"NAS", "a found server by the name discovery gave it");
    END_SET("S-NET-501 the alert names the server, not a folder")

    START_SET("S-NET-003 the reused probes")
    PASS([[NBNSProbe firstLevelEncodedName:@"*"
                                    suffix:0] isEqual:@"CKAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA"],
         "the wildcard name is encoded with NUL padding");
    PASS([[NBNSProbe firstLevelEncodedName:@"nas"
                                    suffix:0x20] isEqual:@"EOEBFDCACACACACACACACACACACACACA"],
         "other names are upper case and blank padded");
    NSData *question = [NBNSProbe nmbQuestionPacket:@"*" suffix:0 qtype:0x21 flags:0];
    PASS([question length] == 50, "a question is 50 bytes");
    {
      /* A node status answer: one answer, NBSTAT, two names and a MAC. */
      unsigned char packet[] = { 0x12, 0x34, 0x84, 0x00, 0,    0,    0,    1,    0,    0,    0,
                                 0,    0x20, 'C',  'K',  'A',  'A',  'A',  'A',  'A',  'A',  'A',
                                 'A',  'A',  'A',  'A',  'A',  'A',  'A',  'A',  'A',  'A',  'A',
                                 'A',  'A',  'A',  'A',  'A',  'A',  'A',  'A',  'A',  'A',  'A',
                                 'A',  0,    0,    0x21, 0,    1,    0,    0,    0,    0,    0,
                                 0x2b, 2,    'N',  'A',  'S',  ' ',  ' ',  ' ',  ' ',  ' ',  ' ',
                                 ' ',  ' ',  ' ',  ' ',  ' ',  ' ',  0x20, 0x04, 0x00, 'W',  'O',
                                 'R',  'K',  'G',  'R',  'O',  'U',  'P',  ' ',  ' ',  ' ',  ' ',
                                 ' ',  ' ',  0x00, 0x84, 0x00, 0x00, 0x11, 0x22, 0x33, 0x44, 0x55 };
      NSDictionary *status = [NBNSProbe parseNodeStatusData:[NSData dataWithBytes:packet
                                                                           length:sizeof(packet)]];
      NSArray *found = [status objectForKey:@"names"];
      PASS([found count] == 2 && [[[found firstObject] objectForKey:@"name"] isEqual:@"NAS"] &&
               [[[found objectAtIndex:1] objectForKey:@"group"] boolValue] &&
               [[status objectForKey:@"mac"] isEqual:@"00:11:22:33:44:55"],
           "a node status answer gives the names and the MAC");
      packet[2] = 0x04;
      PASS([NBNSProbe parseNodeStatusData:[NSData dataWithBytes:packet
                                                         length:sizeof(packet)]] == nil,
           "only a response is accepted (Q-C-0215)");
      packet[2] = 0x84;
      NSDictionary *summary = [NBNSProbe
          summaryOfNodeStatus:[NBNSProbe
                                  parseNodeStatusData:[NSData dataWithBytes:packet
                                                                     length:sizeof(packet)]]];
      PASS([[summary objectForKey:@"name"] isEqual:@"NAS"] &&
               [[summary objectForKey:@"workgroup"] isEqual:@"WORKGROUP"] &&
               [[summary objectForKey:@"server"] boolValue],
           "a node status names the host, its workgroup and that it shares files (S-NET-102)");
      packet[13 + 33 + 10 + 1 + 15] = 0x00;
      summary = [NBNSProbe
          summaryOfNodeStatus:[NBNSProbe
                                  parseNodeStatusData:[NSData dataWithBytes:packet
                                                                     length:sizeof(packet)]]];
      PASS(summary != nil && ![[summary objectForKey:@"server"] boolValue],
           "a host without the file server name is no server");
      packet[13 + 33 + 10 + 1] = 0xe9;
      summary = [NBNSProbe
          summaryOfNodeStatus:[NBNSProbe
                                  parseNodeStatusData:[NSData dataWithBytes:packet
                                                                     length:sizeof(packet)]]];
      PASS([[summary objectForKey:@"name"] isEqual:@"\u00e9AS"],
           "a name that is not UTF-8 is read byte for byte, not dropped");
    }
    NSString *matches =
        @"<s:Envelope><s:Body><d:ProbeMatches><d:ProbeMatch>"
         "<a:EndpointReference><a:Address>urn:uuid:1</a:Address></a:EndpointReference>"
         "<d:Types>wsdp:Device pub:Computer</d:Types>"
         "<d:XAddrs>http://10.0.0.9:5357/abc</d:XAddrs></d:ProbeMatch></d:ProbeMatches></s:Body>"
         "</s:Envelope>";
    NSArray *probe = [WSDiscoveryProbe parseProbeMatchesXML:matches];
    PASS([probe count] == 1 &&
             [[[probe firstObject] objectForKey:@"xaddrs"] isEqual:@"http://10.0.0.9:5357/abc"],
         "a ProbeMatch gives its endpoint and addresses");
    NSDictionary *named = [WSDiscoveryProbe
        parseMetadataXML:@"<x:Relationship><x:Host><p:Computer>NAS/Workgroup:HOME</p:Computer>"
                          "</x:Host></x:Relationship>"];
    PASS([[named objectForKey:@"name"] isEqual:@"NAS"] &&
             [[named objectForKey:@"workgroup"] isEqual:@"HOME"],
         "the metadata names the host and its workgroup");
    PASS([[WSDiscoveryProbe probeXML] rangeOfString:@"wsdp:Device"].location != NSNotFound,
         "the probe asks for devices, as Windows requires");
    END_SET("S-NET-003 the reused probes")

    START_SET("S-NET-104 the service a host connects with")
    GWNetworkHostList *several =
        [[[GWNetworkHostList alloc] initWithLocalAddresses:@[] localName:@"me"] autorelease];
    [several addService:Service(@"box", nil, @"10.0.0.40", GWNetworkProtocolWebDAV,
                                GWNetworkSourceMDNS)];
    PASS([[[several hosts] firstObject] preferredService].protocol == GWNetworkProtocolWebDAV,
         "a host with one service connects with it");
    [several addService:Service(@"box", nil, @"10.0.0.40", GWNetworkProtocolWebDAVS,
                                GWNetworkSourceMDNS)];
    PASS([[[several hosts] firstObject] preferredService].protocol == GWNetworkProtocolWebDAVS,
         "WebDAV over TLS comes before WebDAV");
    [several addService:Service(@"box", nil, @"10.0.0.40", GWNetworkProtocolSFTP,
                                GWNetworkSourceMDNS)];
    PASS([[[several hosts] firstObject] preferredService].protocol == GWNetworkProtocolSFTP,
         "SFTP comes before both WebDAV kinds");
    [several addService:Service(@"box", nil, @"10.0.0.40", GWNetworkProtocolSMB,
                                GWNetworkSourceNetBIOS)];
    PASS([[[several hosts] firstObject] preferredService].protocol == GWNetworkProtocolSMB,
         "SMB comes first of all");
    END_SET("S-NET-104 the service a host connects with")

    START_SET("S-NET-203 values that break out of quoting")
    PASS([GWServerAddress addressWithString:@"smb://h/a\x01b" error:NULL] == nil &&
             [GWServerAddress addressWithString:@"smb://h/a\nb" error:NULL] == nil &&
             [GWServerAddress addressWithString:@"sftp://a\tb@h" error:NULL] == nil,
         "control characters in the path or the user are refused (Q-C-0229)");
    PASS([GWServerAddress addressWithString:@"smb://h/it's" error:NULL] == nil &&
             [GWServerAddress addressWithString:@"smb://h/a`b" error:NULL] == nil,
         "single quotes and backticks are refused");
    PASS([GWServerAddress addressWithString:@"sftp://-x@h" error:NULL] == nil &&
             [GWServerAddress addressWithString:@"smb://-h/s" error:NULL] == nil,
         "a leading dash in the user or the host is refused");
    error = nil;
    PASS([GWServerAddress addressWithString:@"smb://h/s\"x" error:&error] == nil &&
             [error length] > 0,
         "a refusal says why");
    END_SET("S-NET-203 values that break out of quoting")

    START_SET("S-NET-307, S-NET-501 deadlines and the reason shown")
    GWNetworkMounter *timed = Mounter(GWSystemLinux, root, @[]);
    GWServerAddress *timedAddress = [GWServerAddress addressWithString:@"sftp://ada@pi.local/srv"
                                                                 error:NULL];
    NSString *timedPoint = nil;
    NSString *reason = nil;
    [deadlines removeAllObjects];
    Answer(@"sshfs", @[ @[ @1, @"\n  \nsome banner\nfuse: failed to open /dev/fuse\nmore\n" ] ]);
    GWMountResult timedResult = [timed mount:timedAddress
                                        user:nil
                                    password:nil
                                       guest:NO
                                  mountPoint:&timedPoint
                                       error:&reason];
    PASS(timedResult == GWMountFailed && [reason isEqual:@"fuse: failed to open /dev/fuse"],
         "the reason is the first error line of the tool (S-NET-501)");
    PASS([deadlines count] == 1 && [[deadlines lastObject] doubleValue] == 60,
         "a mount may take 60 seconds (S-NET-307)");
    Answer(@"sshfs", @[ @[ @1, @"" ] ]);
    reason = nil;
    [timed mount:timedAddress user:nil password:nil guest:NO mountPoint:&timedPoint error:&reason];
    PASS([reason length] > 0, "a tool that says nothing still gives a reason");
    GWMountEntry *alive = [[[GWMountEntry alloc] initWithMountPoint:@"/tmp/x/srv on pi.local"
                                                            device:@"ada@pi.local:/srv"
                                                    fileSystemType:@"fuse.sshfs"
                                                           options:@"rw"] autorelease];
    GWNetworkMounter *checker = Mounter(GWSystemLinux, root, @[ alive ]);
    [deadlines removeAllObjects];
    Answer(@"stat", @[ @[ @0, @"" ] ]);
    [checker mount:timedAddress user:nil password:nil guest:NO mountPoint:&timedPoint error:&reason];
    PASS([deadlines count] == 1 && [[deadlines lastObject] doubleValue] == 3,
         "a liveness check may take 3 seconds (S-NET-307)");
    GWNetworkMounter *lister = Mounter(GWSystemLinux, root, @[]);
    [deadlines removeAllObjects];
    Answer(@"smbclient", @[ @[ @0, @"Disk|Music|\n" ] ]);
    [lister sharesOfServer:[GWServerAddress addressWithString:@"smb://nas" error:NULL]];
    PASS([deadlines count] >= 1 && [[deadlines firstObject] doubleValue] == 10,
         "a listing may take 10 seconds (S-NET-307)");
    END_SET("S-NET-307, S-NET-501 deadlines and the reason shown")

    [files removeItemAtPath:root error:NULL];
  }
  return 0;
}
