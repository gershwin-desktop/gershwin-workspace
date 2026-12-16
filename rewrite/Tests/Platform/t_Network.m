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
    if ([name isEqual:@"smbclient"] && [answers objectForKey:@"smbclient"] == nil) {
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

int main(void)
{
  @autoreleasepool {
    NSFileManager *files = [NSFileManager defaultManager];
    NSString *root = [NSTemporaryDirectory()
        stringByAppendingPathComponent:[NSString stringWithFormat:@"t_Network-%d", (int)getpid()]];
    [files createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:NULL];
    commands = [NSMutableArray array];
    inputs = [NSMutableArray array];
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
    GWServerAddress *found =
        [GWServerAddress addressWithService:Service(@"NAS", @"nas.local", @"10.0.0.9",
                                                    GWNetworkProtocolSMB, GWNetworkSourceMDNS)];
    PASS([found.address isEqual:@"10.0.0.9"] && [[found displayName] isEqual:@"NAS"],
         "a found service connects by its address (S-NET-303)");
    PASS([[[found addressWithShare:@"Music"] URLString] isEqual:@"smb://nas.local/Music"] &&
             [[[found addressWithShare:@"Music"] displayName] isEqual:@"Music"],
         "a chosen share is added");
    END_SET("S-NET-202, S-NET-203 server addresses")

    START_SET("S-NET-101 to S-NET-104 the Network folder")
    NSString *networkPath = [root stringByAppendingPathComponent:@"Network"];
    GWNetworkFolder *folder = [[[GWNetworkFolder alloc] initWithPath:networkPath] autorelease];
    GWNetworkHostList *shown =
        [[[GWNetworkHostList alloc] initWithLocalAddresses:@[] localName:@"me"] autorelease];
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
    NSArray *services = [folder servicesOfEntry:entry];
    PASS([services count] == 2 && [[services firstObject] isEqual:@"smb://10.0.0.9"],
         "an entry records its services, preferred first");
    PASS([[folder addressOfEntry:entry] isEqual:@"10.0.0.9"], "and the address of its host");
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
         "only direct children are entries (S-NET-103)");
    NSString *stray = [root stringByAppendingPathComponent:@"stray"];
    [@"x" writeToFile:stray atomically:NO encoding:NSUTF8StringEncoding error:NULL];
    PASS([folder servicesOfEntry:stray] == nil, "a file elsewhere is no entry");
    PASS([[GWNetworkFolder defaultPath] hasSuffix:@"/Network"], "the application's folder");
    END_SET("S-NET-101 to S-NET-104 the Network folder")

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
    GWNetworkMounter *bsd = Mounter(GWSystemFreeBSD, root, @[]);
    GWServerAddress *discovered =
        [GWServerAddress addressWithService:Service(@"pi", @"pi.local", @"10.0.0.7",
                                                    GWNetworkProtocolSFTP, GWNetworkSourceMDNS)];
    joined = [[bsd sshfsArgumentsFor:discovered mountPoint:point
                        withPassword:NO] componentsJoinedByString:@" "];
    PASS([joined hasPrefix:@"10.0.0.7:"] &&
             [joined rangeOfString:@"HostKeyAlias=pi.local"].location != NSNotFound,
         "the BSDs get the address of a .local host, the key stays the name's (S-NET-303)");
    PASS([[mounter gioURLFor:[GWServerAddress addressWithString:@"smb://nas/Music" error:NULL]
                        user:@"ada"] isEqual:@"smb://ada@nas/Music"],
         "gio gets the URL with the user");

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

    GWServerAddress *smb = [GWServerAddress addressWithString:@"smb://nas/Music" error:NULL];
    [commands removeAllObjects];
    Answer(@"gio", @[
      @[ @0, @"" ],
      @[ @0, @"name: Music\nlocal path: /run/user/1000/gvfs/smb-share:server=nas,share=music\n" ]
    ]);
    result = [mounter mount:smb user:nil password:nil guest:NO mountPoint:&mounted error:&error];
    PASS(result == GWMountDone &&
             [mounted isEqual:@"/run/user/1000/gvfs/smb-share:server=nas,share=music"],
         "an SMB share mounts with gio and is found with gio info (S-NET-301)");
    PASS([Joined(0) isEqual:@"gio mount -a smb://nas/Music"] &&
             [Joined(1) isEqual:@"gio info smb://nas/Music"],
         "the first SMB attempt is anonymous");
    [commands removeAllObjects];
    Answer(@"gio", @[ @[ @2, @"gio: smb://nas/Music: Permission denied" ] ]);
    PASS([mounter mount:smb user:nil password:nil guest:NO mountPoint:&mounted
                  error:&error] == GWMountNeedsPassword,
         "a refused guest login asks for credentials");
    [commands removeAllObjects];
    [inputs removeAllObjects];
    Answer(@"gio", @[ @[ @0, @"" ], @[ @0, @"local path: /g/music\n" ] ]);
    [mounter mount:smb user:@"ada" password:@"pw" guest:NO mountPoint:&mounted error:&error];
    PASS([Joined(0) isEqual:@"gio mount smb://ada@nas/Music"] &&
             [[inputs firstObject] isEqual:@"ada\n\npw\n"],
         "user and password go to gio's prompts on standard input");
    GWServerAddress *bare = [GWServerAddress addressWithString:@"smb://nas" error:NULL];
    PASS([mounter mount:bare user:nil password:nil guest:NO mountPoint:&mounted
                  error:&error] == GWMountNeedsShare,
         "an SMB address without a share asks for one (S-NET-204)");
    Answer(@"smbclient",
           @[ @[ @0, @"Disk|Music|\nDisk|Photos|family\nIPC|IPC$|IPC Service\nDisk|print$|\n" ] ]);
    PASS([[mounter sharesOfServer:bare] isEqual:(@[ @"Music", @"Photos" ])],
         "the share list keeps disk shares, not the hidden ones");
    GWNetworkMounter *noGio = Mounter(GWSystemOpenBSD, root, @[]);
    noGio.toolLocator = [[^NSString *(NSString *name) {
      return (NSString *)nil;
    } copy] autorelease];
    error = nil;
    PASS([noGio mount:smb user:nil password:nil guest:NO mountPoint:&mounted
                  error:&error] == GWMountFailed &&
             [error rangeOfString:@"gio"].location != NSNotFound,
         "without gvfs the message names the missing program");
    END_SET("S-NET-301 to S-NET-304, S-NET-401 mounting")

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
    [commands removeAllObjects];
    Answer(@"gio", @[ @[ @0, @"" ] ]);
    PASS([unmounter unmountPath:@"/run/user/1000/gvfs/smb-share:server=nas,share=music"
                          error:&error] &&
             [Joined(0)
                 isEqual:@"gio mount -u /run/user/1000/gvfs/smb-share:server=nas,share=music"],
         "a gvfs share is unmounted with gio");
    END_SET("S-NET-305 unmounting")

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

    [files removeItemAtPath:root error:NULL];
  }
  return 0;
}
