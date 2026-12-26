/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Mounting and unmounting shares (S-NET-301 to S-NET-309, S-NET-401,
 * S-NET-402, S-NET-404), written from the sshfs(1), ssh(1), ssh_config(5),
 * smbnetfs(1), smbnetfs's sample configuration, smbclient(1), and AVFS's
 * README, mountavfs and davpass.  Every tool runs
 * without a shell, through the injectable runner with a deadline, or the
 * injectable starter for smbnetfs, whose process is the mount. */

#import <GWCoreServices/GWMissingProgram.h>
#import <GWCoreServices/GWTaskLaunch.h>

#import "GWLocalization.h"
#import "GWNetwork.h"

#include <signal.h>
#include <sys/stat.h>
#include <unistd.h>

static const NSTimeInterval MountDeadline = 60;
/* How often an smbnetfs mount is looked for while it comes up (S-NET-308). */
static const NSTimeInterval MountPollInterval = 0.25;
static const NSTimeInterval ListDeadline = 10;
static const NSTimeInterval AliveDeadline = 3;

/* The default runner.  Output goes to a file, not a pipe: sshfs leaves a
 * daemon behind that would hold a pipe open for as long as it runs. */
static int RunTool(NSString *tool, NSArray *arguments, NSString *input, NSTimeInterval deadline,
                   NSString **output)
{
  NSString *file = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"gwnet-%d-%@", (int)getpid(),
                                                                [[NSUUID UUID] UUIDString]]];
  NSTask *task = [[NSTask alloc] init];
  NSPipe *stdinPipe = [NSPipe pipe];
  NSFileHandle *sink;
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:deadline];
  int status;

  [[NSFileManager defaultManager] createFileAtPath:file contents:nil attributes:nil];
  sink = [NSFileHandle fileHandleForWritingAtPath:file];
  [task setLaunchPath:tool];
  [task setArguments:arguments];
  [task setStandardInput:stdinPipe];
  [task setStandardOutput:sink];
  [task setStandardError:sink];
  /* Mounting runs on worker threads that may end first (S-OPS-708). */
  if (!GWLaunchTask(task, output)) {
    [[NSFileManager defaultManager] removeItemAtPath:file error:NULL];
    return -1;
  }
  /* A password is written to the tool, never put on its command line
   * (S-NET-402); a tool that stops reading must not block us. */
  signal(SIGPIPE, SIG_IGN);
  @try {
    if ([input length] > 0) {
      [[stdinPipe fileHandleForWriting] writeData:[input dataUsingEncoding:NSUTF8StringEncoding]];
    }
    [[stdinPipe fileHandleForWriting] closeFile];
  }
  @catch (NSException *exception) {
  }
  while ([task isRunning] && [limit timeIntervalSinceNow] > 0) {
    usleep(50000);
  }
  if ([task isRunning]) {
    [task terminate];
    [task waitUntilExit];
    status = -2;
  }
  else {
    status = [task terminationStatus];
  }
  [sink closeFile];
  if (output != NULL) {
    NSData *data = [NSData dataWithContentsOfFile:file];
    *output = [[NSString alloc] initWithData:data ?: [NSData data] encoding:NSUTF8StringEncoding];
  }
  [[NSFileManager defaultManager] removeItemAtPath:file error:NULL];
  return status;
}

static NSString *SystemTool(NSString *name)
{
  /* The system's own directories only, as for every tool we run. */
  NSArray *directories =
      @[ @"/usr/bin", @"/bin", @"/usr/local/bin", @"/usr/sbin", @"/sbin", @"/usr/local/sbin" ];

  for (NSString *directory in directories) {
    NSString *path = [directory stringByAppendingPathComponent:name];
    if ([[NSFileManager defaultManager] isExecutableFileAtPath:path]) {
      return path;
    }
  }
  return nil;
}

/* The protocol only names what NSTask already does. */
@interface NSTask (GWNetworkProcess) <GWNetworkProcess>
@end

@implementation NSTask (GWNetworkProcess)
@end

static id<GWNetworkProcess> StartTool(NSString *tool, NSArray *arguments, NSDictionary *environment,
                                      NSString *outputFile)
{
  NSTask *task = [[NSTask alloc] init];
  NSFileHandle *sink;

  [[NSFileManager defaultManager] createFileAtPath:outputFile
                                          contents:nil
                                        attributes:@{
                                          NSFilePosixPermissions : @0600
                                        }];
  sink = [NSFileHandle fileHandleForWritingAtPath:outputFile];
  [task setLaunchPath:tool];
  [task setArguments:arguments];
  [task setEnvironment:environment];
  [task setStandardInput:[NSFileHandle fileHandleWithNullDevice]];
  [task setStandardOutput:sink];
  [task setStandardError:sink];
  /* The daemon outlives the thread that starts it (S-OPS-708). */
  if (!GWLaunchTask(task, NULL)) {
    return nil;
  }
  return task;
}

/* A mount shows as a folder on another device than its parent. */
static BOOL IsMountPoint(NSString *path)
{
  struct stat folder, parent;

  return stat([path fileSystemRepresentation], &folder) == 0 &&
         stat([[path stringByDeletingLastPathComponent] fileSystemRepresentation], &parent) == 0 &&
         folder.st_dev != parent.st_dev;
}

static BOOL Says(NSString *output, NSString *phrase)
{
  return [output rangeOfString:phrase options:NSCaseInsensitiveSearch].location != NSNotFound;
}

/* S-NET-501: the reason as the tool gave it, its first error line. */
static NSString *FirstErrorLine(NSString *output)
{
  NSString *fallback = nil;

  for (NSString *line in [output componentsSeparatedByString:@"\n"]) {
    NSString *trimmed =
        [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if ([trimmed length] == 0) {
      continue;
    }
    if (Says(trimmed, @"error") || Says(trimmed, @"denied") || Says(trimmed, @"failed")) {
      return trimmed;
    }
    if (fallback == nil) {
      fallback = trimmed;
    }
  }
  return fallback ?: GWLocalized(@"The connection failed.", @"connection failure");
}

/* The smbnetfs mounts of this process, by mount folder: their process and
 * private folder.  Shared by every mounter, since the unmount may come
 * through another one than the mount. */
static NSMutableDictionary *SMBMounts;

/* S-NET-303: an SMB server by its address when discovery knows it. */
static NSString *SMBServer(GWServerAddress *address)
{
  return address.address ?: address.host;
}

NSString *const GWApprovedAlgorithmsKey = @"GWSFTPApprovedAlgorithms";

@implementation GWNetworkMounter {
  GWSystem _system;
  /* S-NET-404: what the ssh client lists for each query (ssh -Q kex, key,
   * cipher, mac), asked once; nil until then. */
  NSDictionary *_sshLists;
}

+ (void)initialize
{
  if (self == [GWNetworkMounter class]) {
    SMBMounts = [NSMutableDictionary dictionary];
  }
}

- (instancetype)initWithSystem:(GWSystem)system
{
  self = [super init];
  if (self != nil) {
    NSString *base = [[GWNetworkFolder defaultPath] stringByDeletingLastPathComponent];
    _system = system;
    _runner = ^int(NSString *tool, NSArray *arguments, NSString *input, NSTimeInterval deadline,
                   NSString **output) {
      return RunTool(tool, arguments, input, deadline, output);
    };
    _toolLocator = ^NSString *(NSString *name) {
      return SystemTool(name);
    };
    _starter = ^id<GWNetworkProcess>(NSString *tool, NSArray *arguments, NSDictionary *environment,
                                     NSString *outputFile)
    {
      return StartTool(tool, arguments, environment, outputFile);
    };
    _tableReader = ^NSArray *(void) {
      return [GWMountEntry currentEntries];
    };
    _mountProbe = ^BOOL(NSString *path) {
      return IsMountPoint(path);
    };
    /* The user's own AVFS when there is one; else one in the application's
     * folder, not in the home, where it would show the whole system to every
     * program that walks the home. */
    NSString *avfs = [[[NSProcessInfo processInfo] environment] objectForKey:@"AVFSBASE"];
    _avfsFolder = [avfs length] > 0 ? avfs : [base stringByAppendingPathComponent:@"AVFS"];
    _mountFolder = [base stringByAppendingPathComponent:@"Volumes"];
    _configurationFolder = [base stringByAppendingPathComponent:@"SMB"];
    _knownHostsFile = [base stringByAppendingPathComponent:@"known_hosts"];
    _mountDeadline = MountDeadline;
    /* S-NET-404: the algorithms allowed per server, in the defaults. */
    _approvalReader = ^NSDictionary *(void) {
      return [[NSUserDefaults standardUserDefaults] dictionaryForKey:GWApprovedAlgorithmsKey];
    };
    _approvalWriter = ^(NSDictionary *all) {
      NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
      [defaults setObject:all forKey:GWApprovedAlgorithmsKey];
      [defaults synchronize];
    };
  }
  return self;
}

#pragma mark Commands

/* S-NET-303: on the BSDs, whose resolvers may not do mDNS, a .local host
 * is reached by the address discovery found. */
- (BOOL)usesAddressFor:(GWServerAddress *)address
{
  return _system != GWSystemLinux && address.address != nil &&
         [[address.host lowercaseString] hasSuffix:@".local"];
}

- (NSString *)remoteFor:(GWServerAddress *)address host:(NSString *)host
{
  /* ssh reads the colons of an IPv6 host as its own without brackets. */
  NSString *name = [host rangeOfString:@":"].location != NSNotFound
                       ? [NSString stringWithFormat:@"[%@]", host]
                       : host;
  NSString *remote = [NSString stringWithFormat:@"%@:%@", name, address.path];

  return address.user != nil ? [NSString stringWithFormat:@"%@@%@", address.user, remote] : remote;
}

#pragma mark Algorithms a server is limited to (S-NET-404)

/* Old embedded servers (Dropbear on routers, NAS boxes and printers) may
 * offer only algorithms a current OpenSSH client no longer offers by default,
 * and ssh then fails to agree with them.  Nothing is weakened silently: the
 * user is asked about the algorithms the server named (S-NET-404), and what
 * was allowed is added for that server only, appended to the client's
 * defaults with "+" so that it ranks last. */

/* The algorithm kinds ssh can fail to agree on: the phrase of its message,
 * its query (ssh -Q) and its option, in the order the options are given. */
static NSArray *AlgorithmKinds(void)
{
  return @[
    @[ @"key exchange method", @"kex", @"KexAlgorithms" ],
    @[ @"host key type", @"key", @"HostKeyAlgorithms" ], @[ @"cipher", @"cipher", @"Ciphers" ],
    @[ @"MAC", @"mac", @"MACs" ]
  ];
}

+ (NSDictionary *)negotiationFailureIn:(NSString *)log
{
  for (NSString *line in [log componentsSeparatedByString:@"\n"]) {
    NSString *trimmed =
        [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];

    for (NSArray *kind in AlgorithmKinds()) {
      NSString *phrase =
          [NSString stringWithFormat:@"no matching %@ found", [kind objectAtIndex:0]];
      NSRange found = [trimmed rangeOfString:phrase];
      NSString *rest, *list = nil;
      NSRange offer;

      if (found.location == NSNotFound) {
        continue;
      }
      rest = [trimmed substringFromIndex:NSMaxRange(found)];
      /* "Their offer: a,b" (OpenSSH 7.0 and later), or "client x server
       * a,b" before. */
      offer = [rest rangeOfString:@"Their offer:"];
      if (offer.location == NSNotFound) {
        offer = [rest rangeOfString:@" server "];
      }
      if (offer.location != NSNotFound) {
        list = [[rest substringFromIndex:NSMaxRange(offer)]
            stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
        list = [[list componentsSeparatedByCharactersInSet:[NSCharacterSet whitespaceCharacterSet]]
            firstObject];
      }
      return @{
        @"option" : [kind objectAtIndex:2],
        @"query" : [kind objectAtIndex:1],
        @"offer" : [list length] > 0 ? [list componentsSeparatedByString:@","] : @[],
        @"line" : trimmed
      };
    }
  }
  return nil;
}

+ (NSDictionary *)algorithms:(NSDictionary *)algorithms
                      adding:(NSArray *)names
                          to:(NSString *)option
{
  NSMutableDictionary *all = [NSMutableDictionary dictionaryWithDictionary:algorithms ?: @{}];
  NSMutableArray *list = [NSMutableArray arrayWithArray:[all objectForKey:option] ?: @[]];

  for (NSString *name in names) {
    if (![list containsObject:name]) {
      [list addObject:name];
    }
  }
  [all setObject:list forKey:option];
  return all;
}

/* The ssh options appending algorithms (option -> names) to the client's
 * defaults, in a fixed order. */
static NSArray *AlgorithmOptions(NSDictionary *algorithms)
{
  NSMutableArray *options = [NSMutableArray array];

  for (NSArray *kind in AlgorithmKinds()) {
    NSArray *names = [algorithms objectForKey:[kind objectAtIndex:2]];

    if ([names count] > 0) {
      [options addObjectsFromArray:@[
        @"-o", [NSString stringWithFormat:@"%@=+%@", [kind objectAtIndex:2],
                                          [names componentsJoinedByString:@","]]
      ]];
    }
  }
  return options;
}

/* The words of one kind of algorithm in the consent question: alone
 * (whole sentences, one per kind and number, so that a language words
 * each its own way) and as a part of a list. */
static NSString *AloneQuestion(NSString *option, BOOL several)
{
  if ([option isEqual:@"KexAlgorithms"]) {
    return several ? GWLocalized(@"The server \"%@\" only supports the older key exchange methods "
                                 @"%@, which are less secure.  Do you want to connect using them?",
                                 @"SFTP consent question")
                   : GWLocalized(@"The server \"%@\" only supports the older key exchange method "
                                 @"%@, which is less secure.  Do you want to connect using it?",
                                 @"SFTP consent question");
  }
  if ([option isEqual:@"HostKeyAlgorithms"]) {
    return several ? GWLocalized(@"The server \"%@\" only supports the older host key types %@, "
                                 @"which are less secure.  Do you want to connect using them?",
                                 @"SFTP consent question")
                   : GWLocalized(@"The server \"%@\" only supports the older host key type %@, "
                                 @"which is less secure.  Do you want to connect using it?",
                                 @"SFTP consent question");
  }
  if ([option isEqual:@"Ciphers"]) {
    return several ? GWLocalized(@"The server \"%@\" only supports the older ciphers %@, which "
                                 @"are less secure.  Do you want to connect using them?",
                                 @"SFTP consent question")
                   : GWLocalized(@"The server \"%@\" only supports the older cipher %@, which is "
                                 @"less secure.  Do you want to connect using it?",
                                 @"SFTP consent question");
  }
  return several
             ? GWLocalized(@"The server \"%@\" only supports the older message authentication "
                           @"methods %@, which are less secure.  Do you want to connect using "
                           @"them?",
                           @"SFTP consent question")
             : GWLocalized(@"The server \"%@\" only supports the older message authentication "
                           @"method %@, which is less secure.  Do you want to connect using it?",
                           @"SFTP consent question");
}

static NSString *ListPart(NSString *option, BOOL several)
{
  if ([option isEqual:@"KexAlgorithms"]) {
    return several
               ? GWLocalized(@"the key exchange methods %@", @"part of the SFTP consent question")
               : GWLocalized(@"the key exchange method %@", @"part of the SFTP consent question");
  }
  if ([option isEqual:@"HostKeyAlgorithms"]) {
    return several ? GWLocalized(@"the host key types %@", @"part of the SFTP consent question")
                   : GWLocalized(@"the host key type %@", @"part of the SFTP consent question");
  }
  if ([option isEqual:@"Ciphers"]) {
    return several ? GWLocalized(@"the ciphers %@", @"part of the SFTP consent question")
                   : GWLocalized(@"the cipher %@", @"part of the SFTP consent question");
  }
  return several ? GWLocalized(@"the message authentication methods %@",
                               @"part of the SFTP consent question")
                 : GWLocalized(@"the message authentication method %@",
                               @"part of the SFTP consent question");
}

+ (NSString *)questionForServer:(NSString *)server algorithms:(NSDictionary *)algorithms
{
  NSMutableArray *parts = [NSMutableArray array];
  NSString *alone = nil;

  for (NSArray *kind in AlgorithmKinds()) {
    NSString *option = [kind objectAtIndex:2];
    NSArray *names = [algorithms objectForKey:option];

    if ([names count] == 0) {
      continue;
    }
    NSString *list = [names componentsJoinedByString:@", "];
    alone = [NSString stringWithFormat:AloneQuestion(option, [names count] > 1), server, list];
    [parts addObject:[NSString stringWithFormat:ListPart(option, [names count] > 1), list]];
  }
  if ([parts count] == 1) {
    return alone;
  }
  return [NSString stringWithFormat:GWLocalized(@"The server \"%@\" only supports older methods, "
                                                @"which are less secure: %@.  Do you want to "
                                                @"connect using them?",
                                                @"SFTP consent question"),
                                    server, [parts componentsJoinedByString:@", "]];
}

/* Whether ssh takes options: ssh -G only prints the configuration they make
 * and fails on an option or a "+" (OpenSSH 7.0) it does not know. */
- (BOOL)ssh:(NSString *)ssh takesOptions:(NSArray *)options
{
  NSMutableArray *arguments = [NSMutableArray arrayWithObject:@"-G"];

  [arguments addObjectsFromArray:options];
  [arguments addObject:@"localhost"];
  return _runner(ssh, arguments, nil, AliveDeadline, NULL) == 0;
}

/* What the client lists for query, asked once for all queries. */
- (NSArray *)ssh:(NSString *)ssh supports:(NSString *)query
{
  @synchronized(self) {
    if (_sshLists == nil) {
      NSMutableDictionary *lists = [NSMutableDictionary dictionary];

      for (NSArray *kind in AlgorithmKinds()) {
        NSString *output = nil;

        if (_runner(ssh, @[ @"-Q", [kind objectAtIndex:1] ], nil, AliveDeadline, &output) == 0) {
          [lists setObject:[output componentsSeparatedByCharactersInSet:
                                       [NSCharacterSet whitespaceAndNewlineCharacterSet]]
                    forKey:[kind objectAtIndex:1]];
        }
      }
      _sshLists = lists;
    }
    return [_sshLists objectForKey:query] ?: @[];
  }
}

#pragma mark Allowed algorithms, per server

- (NSString *)approvalKeyFor:(GWServerAddress *)address
{
  return [NSString stringWithFormat:@"%@:%ld", [address.host lowercaseString],
                                    (long)(address.port > 0 ? address.port : 22)];
}

- (NSDictionary *)approvedAlgorithmsFor:(GWServerAddress *)address
{
  NSDictionary *all = _approvalReader();
  id entry = [all isKindOfClass:[NSDictionary class]]
                 ? [all objectForKey:[self approvalKeyFor:address]]
                 : nil;

  return [entry isKindOfClass:[NSDictionary class]] ? entry : nil;
}

- (void)setApprovedAlgorithms:(NSDictionary *)algorithms for:(GWServerAddress *)address
{
  @synchronized(self) {
    NSDictionary *all = _approvalReader();
    NSMutableDictionary *changed = [NSMutableDictionary
        dictionaryWithDictionary:[all isKindOfClass:[NSDictionary class]] ? all : @{}];

    if ([algorithms count] > 0) {
      [changed setObject:algorithms forKey:[self approvalKeyFor:address]];
    }
    else {
      [changed removeObjectForKey:[self approvalKeyFor:address]];
    }
    _approvalWriter(changed);
  }
}

/* sshfs passes only the ssh options it knows itself, so they go into the
 * ssh command it runs, which also makes it the client that was asked.  log,
 * when given, is where ssh writes what it says (-E): sshfs does not pass
 * ssh's messages on, and says only "read: Connection reset by peer"
 * (S-NET-503).  sshfs splits the command at spaces and its option parser at
 * commas, so commas are escaped; the log goes to the application's own
 * folder, whose path has no spaces. */
- (NSArray *)sshCommandArgumentsWithLog:(NSString *)log algorithms:(NSDictionary *)algorithms
{
  NSString *ssh = _toolLocator(@"ssh");
  NSMutableArray *words;
  NSString *command;

  if (ssh == nil) {
    return @[];
  }
  words = [NSMutableArray arrayWithObject:ssh];
  if (log != nil) {
    [words addObjectsFromArray:@[ @"-E", log ]];
  }
  [words addObjectsFromArray:AlgorithmOptions(algorithms)];
  if ([words count] == 1) {
    return @[];
  }
  command = [words componentsJoinedByString:@" "];
  return @[
    @"-o", [@"ssh_command="
               stringByAppendingString:[command stringByReplacingOccurrencesOfString:@","
                                                                          withString:@"\\,"]]
  ];
}

- (NSArray *)sshfsArgumentsFor:(GWServerAddress *)address
                    mountPoint:(NSString *)mountPoint
                  withPassword:(BOOL)password
{
  return [self sshfsArgumentsFor:address
                      mountPoint:mountPoint
                    withPassword:password
                          sshLog:nil
                      algorithms:nil];
}

- (NSArray *)sshfsArgumentsFor:(GWServerAddress *)address
                    mountPoint:(NSString *)mountPoint
                  withPassword:(BOOL)password
                        sshLog:(NSString *)sshLog
                    algorithms:(NSDictionary *)algorithms
{
  BOOL byAddress = [self usesAddressFor:address];
  NSMutableArray *arguments = [NSMutableArray
      arrayWithObjects:[self remoteFor:address host:byAddress ? address.address : address.host],
                       mountPoint, @"-o", @"reconnect", @"-o", @"ConnectTimeout=15", @"-o",
                       [@"UserKnownHostsFile=" stringByAppendingString:_knownHostsFile], nil];

  if (byAddress) {
    /* The key is still checked under the name. */
    [arguments
        addObjectsFromArray:@[ @"-o", [@"HostKeyAlias=" stringByAppendingString:address.host] ]];
  }
  if (address.port > 0) {
    [arguments
        addObjectsFromArray:@[ @"-p", [NSString stringWithFormat:@"%ld", (long)address.port] ]];
  }
  if (password) {
    /* S-NET-401: only to a server whose key was recorded before. */
    [arguments addObjectsFromArray:@[
      @"-o", @"StrictHostKeyChecking=yes", @"-o", @"password_stdin", @"-o",
      @"NumberOfPasswordPrompts=1"
    ]];
  }
  else {
    [arguments addObjectsFromArray:@[
      @"-o", @"BatchMode=yes", @"-o", @"StrictHostKeyChecking=accept-new"
    ]];
  }
  [arguments addObjectsFromArray:[self sshCommandArgumentsWithLog:sshLog algorithms:algorithms]];
  return arguments;
}

static BOOL Passable(NSString *value)
{
  return
      [value rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"\"\n\r"]]
          .location == NSNotFound;
}

- (NSString *)smbnetfsConfigurationFor:(GWServerAddress *)address
                                  user:(NSString *)user
                              password:(NSString *)password
                                 error:(NSString **)message
{
  NSString *server = SMBServer(address);
  /* smbnetfs separates the domain with a slash. */
  NSString *login = [user length] > 0
                        ? [user stringByReplacingOccurrencesOfString:@"\\" withString:@"/"]
                        : @"guest";

  password = [user length] > 0 ? (password ?: @"") : @"";
  if (!Passable(server) || !Passable(login) || !Passable(password)) {
    if (message != NULL) {
      *message = @"The user name or password contains a character that cannot be passed to "
                 @"smbnetfs.";
    }
    return nil;
  }
  /* smbnetfs asks a desktop keyring unless told not to (S-NET-402). */
  return [NSString stringWithFormat:@"smbnetfs_debug 0\n"
                                    @"smb_debug_level 0\n"
                                    @"smb_timeout 8000\n"
                                    @"show_$_shares \"false\"\n"
                                    @"use_libsecret \"false\"\n"
                                    @"auth \"%@\" \"%@\" \"%@\"\n"
                                    @"host \"%@\" visible=true\n",
                                    server, login, password, server];
}

- (GWMountEntry *)existingMountOf:(GWServerAddress *)address
{
  NSMutableSet *remotes = [NSMutableSet set];

  for (NSString *host in @[ address.host ?: @"", address.address ?: @"" ]) {
    if ([host length] > 0) {
      [remotes addObject:[self remoteFor:address host:host]];
    }
  }
  for (GWMountEntry *entry in _tableReader()) {
    if ([[entry fuseProgram] isEqual:@"sshfs"] && [remotes containsObject:[entry device]]) {
      return entry;
    }
  }
  return nil;
}

- (NSString *)mountPointFor:(GWServerAddress *)address
{
  NSString *name =
      [address.path length] > 0
          ? [NSString
                stringWithFormat:GWLocalized(@"%@ on %@",
                                             @"name of the folder of a share: share on server"),
                                 [address displayName], address.host]
          : address.host;
  NSString *candidate;
  NSUInteger number = 2;

  name = [name stringByReplacingOccurrencesOfString:@"/" withString:@"-"];
  candidate = [_mountFolder stringByAppendingPathComponent:name];
  while ([[NSFileManager defaultManager] fileExistsAtPath:candidate]) {
    candidate = [_mountFolder
        stringByAppendingPathComponent:[NSString stringWithFormat:@"%@ %lu", name,
                                                                  (unsigned long)number++]];
  }
  return candidate;
}

#pragma mark Mounting

/* S-NET-503: what ssh said, in plain words with ssh's own line after
 * them; the line alone when it is none of the known reasons; nil when ssh
 * said nothing but notes. */
static NSString *SSHReason(NSString *log)
{
  NSArray *known = @[
    @[
      @"no matching key exchange method",
      GWLocalized(@"The server and this computer have no key exchange method in common.",
                  @"SFTP failure reason")
    ],
    @[
      @"no matching host key type",
      GWLocalized(@"The server and this computer have no host key type in common.",
                  @"SFTP failure reason")
    ],
    @[
      @"no matching cipher", GWLocalized(@"The server and this computer have no cipher in common.",
                                         @"SFTP failure reason")
    ],
    @[
      @"no matching MAC",
      GWLocalized(@"The server and this computer have no message authentication method in common.",
                  @"SFTP failure reason")
    ],
    @[
      @"Permission denied", GWLocalized(@"The server did not accept the user name or password.",
                                        @"SFTP failure reason")
    ],
    @[
      @"Connection refused",
      GWLocalized(@"The server refused the connection: no SFTP service answers on that port.",
                  @"SFTP failure reason")
    ],
    @[
      @"Could not resolve hostname",
      GWLocalized(@"The server's name could not be found.", @"SFTP failure reason")
    ],
    @[
      @"Connection timed out",
      GWLocalized(@"The server could not be reached.", @"SFTP failure reason")
    ],
    @[
      @"No route to host",
      GWLocalized(@"The server could not be reached.", @"SFTP failure reason")
    ]
  ];
  NSString *first = nil;

  for (NSString *line in [log componentsSeparatedByString:@"\n"]) {
    NSString *trimmed =
        [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    /* Notes such as a newly recorded host key are no reason. */
    if ([trimmed length] == 0 || [trimmed hasPrefix:@"Warning:"]) {
      continue;
    }
    for (NSArray *entry in known) {
      if (Says(trimmed, [entry objectAtIndex:0])) {
        return [NSString stringWithFormat:@"%@ (%@)", [entry objectAtIndex:1], trimmed];
      }
    }
    if (first == nil) {
      first = trimmed;
    }
  }
  return first;
}

static GWMountResult Failed(NSString **message, NSString *text)
{
  if (message != NULL) {
    *message = text;
  }
  return GWMountFailed;
}

- (BOOL)isAlive:(NSString *)mountPoint
{
  /* S-NET-304: a dead mount would hang a status call here; the tool runs
   * with a deadline instead. */
  NSString *stat = _toolLocator(@"stat");
  return stat != nil && _runner(stat, @[ mountPoint ], nil, AliveDeadline, NULL) == 0;
}

- (BOOL)unmountFUSE:(NSString *)path output:(NSString **)output
{
  NSString *tool = nil;
  NSArray *arguments;

  if (_system == GWSystemLinux) {
    tool = _toolLocator(@"fusermount3") ?: _toolLocator(@"fusermount");
  }
  if (tool != nil) {
    arguments = @[ @"-u", path ];
  }
  else {
    /* The BSDs let users unmount their own mounts. */
    tool = _toolLocator(@"umount");
    arguments = @[ path ];
  }
  return tool != nil && _runner(tool, arguments, nil, ListDeadline, output) == 0;
}

- (GWMountResult)mountSFTP:(GWServerAddress *)address
                  password:(NSString *)password
                algorithms:(NSDictionary *)allowed
                  remember:(BOOL)remember
                  proposal:(NSDictionary **)proposal
                mountPoint:(NSString **)mountPoint
                     error:(NSString **)message
{
  NSDictionary *approved = [self approvedAlgorithmsFor:address];
  NSDictionary *algorithms = approved ?: @{};
  NSDictionary *failure;
  NSString *sshfs = _toolLocator(@"sshfs");
  GWMountEntry *existing = [self existingMountOf:address];
  NSString *point, *output = nil, *sshLog, *sshSaid, *said;
  int status;

  if (existing != nil) {
    if ([self isAlive:[existing mountPoint]]) {
      if (mountPoint != NULL) {
        *mountPoint = [existing mountPoint];
      }
      return GWMountDone;
    }
    [self unmountFUSE:[existing mountPoint] output:NULL];
    rmdir([[existing mountPoint] fileSystemRepresentation]);
  }
  if (sshfs == nil) {
    return Failed(message,
                  GWMissingProgramMessage(@"sshfs", GWLocalized(@"Connecting to SFTP servers "
                                                                @"needs the program %@, which is "
                                                                @"not installed.",
                                                                @"connection failure")));
  }
  for (NSString *option in allowed) {
    algorithms = [GWNetworkMounter algorithms:algorithms
                                       adding:[allowed objectForKey:option]
                                           to:option];
  }
  point = [self mountPointFor:address];
  [[NSFileManager defaultManager] createDirectoryAtPath:point
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  [[NSFileManager defaultManager]
            createDirectoryAtPath:[_knownHostsFile stringByDeletingLastPathComponent]
      withIntermediateDirectories:YES
                       attributes:nil
                            error:NULL];
  sshLog = [[_knownHostsFile stringByDeletingLastPathComponent]
      stringByAppendingPathComponent:[NSString stringWithFormat:@"ssh-%@.log",
                                                                [[NSUUID UUID] UUIDString]]];
  status = _runner(sshfs,
                   [self sshfsArgumentsFor:address
                                mountPoint:point
                              withPassword:password != nil
                                    sshLog:sshLog
                                algorithms:algorithms],
                   password != nil ? [password stringByAppendingString:@"\n"] : nil, MountDeadline,
                   &output);
  sshSaid = [NSString stringWithContentsOfFile:sshLog encoding:NSUTF8StringEncoding error:NULL];
  /* A mounted ssh keeps the file open; it only loses its name. */
  [[NSFileManager defaultManager] removeItemAtPath:sshLog error:NULL];
  if (status == 0) {
    if (remember && [allowed count] > 0) {
      [self setApprovedAlgorithms:algorithms for:address];
    }
    if (mountPoint != NULL) {
      *mountPoint = point;
    }
    return GWMountDone;
  }
  /* S-NET-502: rmdir only, which refuses a folder that is not empty. */
  rmdir([point fileSystemRepresentation]);
  if (status == -2) {
    return Failed(message, GWLocalized(@"The server did not answer.", @"connection failure"));
  }
  said = [NSString stringWithFormat:@"%@\n%@", sshSaid ?: @"", output ?: @""];
  failure = [GWNetworkMounter negotiationFailureIn:sshSaid];
  if (failure != nil && proposal != NULL) {
    /* S-NET-404: what the server offers that the client has, unless it was
     * allowed already and still did not do. */
    NSString *ssh = _toolLocator(@"ssh");
    NSArray *supported = ssh != nil ? [self ssh:ssh supports:[failure objectForKey:@"query"]] : @[];
    NSArray *tried = [algorithms objectForKey:[failure objectForKey:@"option"]] ?: @[];
    NSMutableArray *common = [NSMutableArray array];

    for (NSString *name in [failure objectForKey:@"offer"]) {
      if ([supported containsObject:name] && ![tried containsObject:name]) {
        [common addObject:name];
      }
    }
    if ([common count] > 0) {
      NSDictionary *asked = [GWNetworkMounter algorithms:allowed ?: @{}
                                                  adding:common
                                                      to:[failure objectForKey:@"option"]];
      if ([self ssh:ssh takesOptions:AlgorithmOptions(asked)]) {
        *proposal = asked;
        if (message != NULL) {
          *message = [failure objectForKey:@"line"];
        }
        return GWMountNeedsAlgorithms;
      }
    }
  }
  if (Says(said, @"IDENTIFICATION HAS CHANGED") || Says(said, @"Host key verification failed")) {
    /* What was allowed for the server that was is not for this one. */
    if (approved != nil) {
      [self setApprovedAlgorithms:nil for:address];
    }
    return Failed(
        message,
        [NSString stringWithFormat:GWLocalized(@"The identity of the server \"%@\" changed "
                                               @"since the last connection, so no password "
                                               @"was sent.",
                                               @"connection failure"),
                                   address.host]);
  }
  if (password == nil && Says(said, @"Permission denied")) {
    return GWMountNeedsPassword;
  }
  return Failed(message, SSHReason(sshSaid) ?: FirstErrorLine(output));
}

/* Removes what an smbnetfs mount was given; rmdir only for the mount
 * folder, which refuses a folder that is not empty and never lists it. */
static void DiscardSMBMount(NSString *mountPoint, NSString *private)
{
  [[NSFileManager defaultManager] removeItemAtPath:private error:NULL];
  rmdir([mountPoint fileSystemRepresentation]);
}

/* Ends a mount whose process is still running. */
static void EndSMBMount(id<GWNetworkProcess> process, NSString *mountPoint, NSString *private)
{
  [process terminate];
  [process waitUntilExit];
  DiscardSMBMount(mountPoint, private);
}

/* On a thread of its own for as long as the mount lives: whichever tool
 * ends it, the password in its private folder goes with it. */
+ (void)watchSMBMount:(NSArray *)mount
{
  @autoreleasepool {
    [(id<GWNetworkProcess>)[mount objectAtIndex:0] waitUntilExit];
    @synchronized(SMBMounts) {
      [SMBMounts removeObjectForKey:[mount objectAtIndex:1]];
    }
    DiscardSMBMount([mount objectAtIndex:1], [mount objectAtIndex:2]);
  }
}

/* The private folders of mounts that ended while no one watched them, as
 * after a crash, still hold their passwords. */
- (void)removeStalePrivateFolders
{
  NSMutableSet *mounted = [NSMutableSet set];

  for (GWMountEntry *entry in _tableReader()) {
    [mounted addObject:[entry mountPoint]];
  }
  @synchronized(SMBMounts) {
    [mounted addObjectsFromArray:[SMBMounts allKeys]];
  }
  for (NSString *name in
       [[NSFileManager defaultManager] contentsOfDirectoryAtPath:_configurationFolder error:NULL]) {
    if (![mounted containsObject:[_mountFolder stringByAppendingPathComponent:name]]) {
      [[NSFileManager defaultManager]
          removeItemAtPath:[_configurationFolder stringByAppendingPathComponent:name]
                     error:NULL];
    }
  }
}

/* Writes file, readable by this user only, in a private folder of its own
 * (S-NET-402). */
- (BOOL)writePrivateFile:(NSString *)file contents:(NSString *)contents
{
  NSFileManager *files = [NSFileManager defaultManager];
  NSDictionary *folderMode = @{ NSFilePosixPermissions : @0700 };

  [files createDirectoryAtPath:_configurationFolder
      withIntermediateDirectories:YES
                       attributes:folderMode
                            error:NULL];
  return [files createDirectoryAtPath:[file stringByDeletingLastPathComponent]
             withIntermediateDirectories:NO
                              attributes:folderMode
                                   error:NULL] &&
         [files createFileAtPath:file
                        contents:[contents dataUsingEncoding:NSUTF8StringEncoding]
                      attributes:@{ NSFilePosixPermissions : @0600 }];
}

/* Writes the private folder smbnetfs gets as its home (S-NET-308). */
- (BOOL)writePrivateFolder:(NSString *)private configuration:(NSString *)configuration
{
  NSFileManager *files = [NSFileManager defaultManager];
  NSDictionary *folderMode = @{ NSFilePosixPermissions : @0700 };
  NSDictionary *fileMode = @{ NSFilePosixPermissions : @0600 };
  NSString *smb = [private stringByAppendingPathComponent:@".smb"];

  [files createDirectoryAtPath:_configurationFolder
      withIntermediateDirectories:YES
                       attributes:folderMode
                            error:NULL];
  [files removeItemAtPath:private error:NULL];
  /* One folder at a time: each gets the mode, not only the last. */
  return [files createDirectoryAtPath:private
             withIntermediateDirectories:NO
                              attributes:folderMode
                                   error:NULL] &&
         [files createDirectoryAtPath:smb
             withIntermediateDirectories:NO
                              attributes:folderMode
                                   error:NULL] &&
         [files createFileAtPath:[smb stringByAppendingPathComponent:@"smb.conf"]
                        contents:[NSData data]
                      attributes:fileMode] &&
         [files createFileAtPath:[smb stringByAppendingPathComponent:@"smbnetfs.conf"]
                        contents:[configuration dataUsingEncoding:NSUTF8StringEncoding]
                      attributes:fileMode];
}

- (GWMountResult)mountSMB:(GWServerAddress *)address
                     user:(NSString *)user
                 password:(NSString *)password
                    guest:(BOOL)guest
               mountPoint:(NSString **)mountPoint
                    error:(NSString **)message
{
  NSString *smbnetfs = _toolLocator(@"smbnetfs");
  NSString *ls = _toolLocator(@"ls");
  /* S-NET-402: the guest first. */
  BOOL asGuest = guest || password == nil;
  NSString *configuration = [self smbnetfsConfigurationFor:address
                                                      user:asGuest ? nil : user
                                                  password:password
                                                     error:message];
  NSString *server = SMBServer(address);
  NSString *point, *private, *output;
  NSMutableDictionary *environment;
  NSDate *limit;
  id<GWNetworkProcess> process;
  BOOL up = NO;
  int status;

  if (smbnetfs == nil) {
    return Failed(message,
                  GWMissingProgramMessage(@"smbnetfs", GWLocalized(@"%@ is needed to connect to "
                                                                   @"SMB servers, and it is not "
                                                                   @"installed.",
                                                                   @"connection failure")));
  }
  if (configuration == nil) {
    return GWMountFailed;
  }
  [self removeStalePrivateFolders];
  point = [self mountPointFor:address];
  private = [_configurationFolder stringByAppendingPathComponent:[point lastPathComponent]];
  [[NSFileManager defaultManager] createDirectoryAtPath:point
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  if (![self writePrivateFolder:private configuration:configuration]) {
    DiscardSMBMount(point, private);
    return Failed(message, GWLocalized(@"The configuration for smbnetfs could not be written.",
                                       @"connection failure"));
  }
  environment = [[[NSProcessInfo processInfo] environment] mutableCopy];
  [environment setObject:private forKey:@"HOME"];
  process = _starter(smbnetfs, @[ @"-f", point ], environment,
                     [private stringByAppendingPathComponent:@"output"]);
  if (process == nil) {
    DiscardSMBMount(point, private);
    return Failed(message, GWLocalized(@"smbnetfs could not be started.", @"connection failure"));
  }
  limit = [NSDate dateWithTimeIntervalSinceNow:_mountDeadline];
  while (!up && [process isRunning] && [limit timeIntervalSinceNow] > 0) {
    up = _mountProbe(point);
    if (!up) {
      [NSThread sleepForTimeInterval:MountPollInterval];
    }
  }
  if (!up) {
    if (![process isRunning]) {
      output = [NSString stringWithContentsOfFile:[private stringByAppendingPathComponent:@"output"]
                                         encoding:NSUTF8StringEncoding
                                            error:NULL];
      DiscardSMBMount(point, private);
      return Failed(message, FirstErrorLine(output));
    }
    EndSMBMount(process, point, private);
    return Failed(message, GWLocalized(@"The server did not answer.", @"connection failure"));
  }
  /* Only a listing shows whether the server takes the login. */
  status = ls != nil ? _runner(ls, @[ [point stringByAppendingPathComponent:server] ], nil,
                               ListDeadline, NULL)
                     : -1;
  if (status != 0) {
    EndSMBMount(process, point, private);
    if (status == -2) {
      return Failed(message, GWLocalized(@"The server did not answer.", @"connection failure"));
    }
    if (password == nil && !guest) {
      return GWMountNeedsPassword;
    }
    return Failed(
        message, [NSString stringWithFormat:GWLocalized(@"Could not connect to %@.  Check the user "
                                                        @"name and password.",
                                                        @"connection failure"),
                                            server]);
  }
  @synchronized(SMBMounts) {
    [SMBMounts setObject:@[ process, private ] forKey:point];
  }
  [NSThread detachNewThreadSelector:@selector(watchSMBMount:)
                           toTarget:[GWNetworkMounter class]
                         withObject:@[ process, point, private ]];
  if (mountPoint != NULL) {
    *mountPoint =
        [[point stringByAppendingPathComponent:server] stringByAppendingString:address.path];
  }
  return GWMountDone;
}

#pragma mark WebDAV through AVFS (S-NET-309)

- (NSString *)avfsPathFor:(GWServerAddress *)address
{
  NSString *host = [address.host rangeOfString:@":"].location != NSNotFound
                       ? [NSString stringWithFormat:@"[%@]", address.host]
                       : address.host;
  NSMutableString *name = [NSMutableString
      stringWithFormat:@"#dav:%@:%@",
                       address.protocol == GWNetworkProtocolWebDAVS ? @"https" : @"http", host];

  if (address.port > 0) {
    [name appendFormat:@":%ld", (long)address.port];
  }
  [name appendString:address.path];
  return [_avfsFolder stringByAppendingPathComponent:name];
}

/* AVFS is started as mountavfs(1) starts it, unless it serves its folder
 * already; one that stopped answering, as after a crash of its daemon, is
 * unmounted first.  avfsd goes to the background once its tree is up. */
- (BOOL)startAVFS:(NSString *)avfsd
{
  @synchronized([GWNetworkMounter class]) {
    for (GWMountEntry *entry in _tableReader()) {
      if ([[entry mountPoint] isEqual:_avfsFolder] && [[entry fuseProgram] isEqual:@"avfsd"]) {
        if ([self isAlive:_avfsFolder]) {
          return YES;
        }
        [self unmountFUSE:_avfsFolder output:NULL];
        break;
      }
    }
    [[NSFileManager defaultManager] createDirectoryAtPath:_avfsFolder
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:NULL];
    return _runner(avfsd, @[ _avfsFolder ], nil, _mountDeadline, NULL) == 0;
  }
}

/* The login goes to AVFS's control files for the server, for any realm, as
 * davpass(1) writes it: the daemon keeps it in memory, so the password is
 * on no disk and no command line (S-NET-402).  dd writes without
 * truncating, since AVFS ends on a control file that is truncated. */
- (BOOL)giveAVFSUser:(NSString *)user password:(NSString *)password for:(GWServerAddress *)address
{
  NSString *dd = _toolLocator(@"dd");
  NSString *account = [_avfsFolder
      stringByAppendingPathComponent:[NSString stringWithFormat:@"#dav_ctl:%@@", address.host]];
  NSCharacterSet *breaks = [NSCharacterSet newlineCharacterSet];

  if (dd == nil || [user rangeOfCharacterFromSet:breaks].location != NSNotFound ||
      [password rangeOfCharacterFromSet:breaks].location != NSNotFound) {
    return NO;
  }
  for (NSArray *value in @[ @[ @"username", user ], @[ @"password", password ] ]) {
    NSString *file = [account stringByAppendingPathComponent:[value objectAtIndex:0]];
    if (_runner(dd, @[ [@"of=" stringByAppendingString:file], @"conv=notrunc" ],
                [[value objectAtIndex:1] stringByAppendingString:@"\n"], ListDeadline, NULL) != 0) {
      return NO;
    }
  }
  return YES;
}

/* The reason a listing in the AVFS tree failed, from ls's last words
 * (the system's message for the error AVFS gave). */
static NSString *AVFSReason(NSString *output)
{
  NSString *line = FirstErrorLine(output);
  NSRange colon = [line rangeOfString:@": " options:NSBackwardsSearch];
  NSString *error =
      colon.location != NSNotFound ? [line substringFromIndex:NSMaxRange(colon)] : line;

  if (Says(error, @"Connection refused")) {
    return GWLocalized(@"No WebDAV server answers at this address.", @"connection failure");
  }
  if (Says(error, @"No such file")) {
    return GWLocalized(@"The folder was not found on the server.", @"connection failure");
  }
  if (Says(error, @"Input/output error")) {
    return GWLocalized(@"The connection to the server failed.", @"connection failure");
  }
  return error;
}

- (GWMountResult)mountWebDAV:(GWServerAddress *)address
                        user:(NSString *)user
                    password:(NSString *)password
                  mountPoint:(NSString **)mountPoint
                       error:(NSString **)message
{
  NSString *avfsd = _toolLocator(@"avfsd");
  NSString *ls = _toolLocator(@"ls");
  NSString *folder = [self avfsPathFor:address];
  NSString *output = nil;
  int status;

  if (avfsd == nil) {
    /* The message names no program, but its package is offered as for
     * the others (S-SHELL-129). */
    return Failed(message,
                  GWMissingProgramMessage(@"avfsd", GWLocalized(@"AVFS is needed to connect to "
                                                                @"WebDAV servers, and it is not "
                                                                @"installed.",
                                                                @"connection failure")));
  }
  /* AVFS reads a # as the start of another of its handlers. */
  if ([[address URLString] rangeOfString:@"#"].location != NSNotFound) {
    return Failed(message, GWLocalized(@"The address contains characters that cannot be used.",
                                       @"address refusal"));
  }
  if (ls == nil || ![self startAVFS:avfsd]) {
    return Failed(message, GWLocalized(@"AVFS could not be started.", @"connection failure"));
  }
  if (password != nil &&
      ![self giveAVFSUser:user ?: (address.user ?: @"") password:password for:address]) {
    return Failed(message, GWLocalized(@"The user name or password could not be passed to AVFS.",
                                       @"connection failure"));
  }
  status = _runner(ls, @[ folder ], nil, _mountDeadline, &output);
  if (status == 0) {
    if (mountPoint != NULL) {
      *mountPoint = folder;
    }
    return GWMountDone;
  }
  if (status == -2) {
    return Failed(message, GWLocalized(@"The server did not answer.", @"connection failure"));
  }
  if (Says(output, @"Permission denied")) {
    if (password == nil) {
      return GWMountNeedsPassword;
    }
    return Failed(message, GWLocalized(@"The server did not accept the user name or password.",
                                       @"SFTP failure reason"));
  }
  return Failed(message, AVFSReason(output));
}

- (GWMountResult)mount:(GWServerAddress *)address
                  user:(NSString *)user
              password:(NSString *)password
                 guest:(BOOL)guest
            mountPoint:(NSString **)mountPoint
                 error:(NSString **)message
{
  return [self mount:address
                user:user
            password:password
               guest:guest
          algorithms:nil
            remember:NO
            proposal:NULL
          mountPoint:mountPoint
               error:message];
}

- (GWMountResult)mount:(GWServerAddress *)address
                  user:(NSString *)user
              password:(NSString *)password
                 guest:(BOOL)guest
            algorithms:(NSDictionary *)algorithms
              remember:(BOOL)remember
              proposal:(NSDictionary **)proposal
            mountPoint:(NSString **)mountPoint
                 error:(NSString **)message
{
  if (address.protocol == GWNetworkProtocolSFTP) {
    if (user != nil && address.user == nil) {
      address = [address addressWithUser:user];
    }
    return [self mountSFTP:address
                  password:password
                algorithms:algorithms
                  remember:remember
                  proposal:proposal
                mountPoint:mountPoint
                     error:message];
  }
  if (address.protocol != GWNetworkProtocolSMB) {
    return [self mountWebDAV:address
                        user:user
                    password:password
                  mountPoint:mountPoint
                       error:message];
  }
  if ([address share] == nil) {
    return GWMountNeedsShare;
  }
  return [self mountSMB:address
                   user:user
               password:password
                  guest:guest
             mountPoint:mountPoint
                  error:message];
}

- (NSArray *)sharesOfServer:(GWServerAddress *)address
{
  return [self sharesOfServer:address user:nil password:nil];
}

- (NSArray *)sharesOfServer:(GWServerAddress *)address
                       user:(NSString *)user
                   password:(NSString *)password
{
  NSString *smbclient = _toolLocator(@"smbclient");
  NSString *output = nil;
  NSMutableArray *shares = [NSMutableArray array];
  NSString *where = SMBServer(address);
  NSMutableArray *arguments =
      [NSMutableArray arrayWithObjects:@"-L", [@"//" stringByAppendingString:where], @"-g", nil];
  NSString *private = nil;
  int status;

  if (smbclient == nil) {
    return nil;
  }
  if ([user length] == 0) {
    /* Anonymously: the list of shares is public on most servers. */
    [arguments addObject:@"-N"];
  }
  else {
    /* S-NET-402: the password goes in a file only this user can read, which
     * smbclient is given by name; a value it cannot hold is refused. */
    NSString *contents;
    if (!Passable(user) || !Passable(password ?: @"")) {
      return nil;
    }
    private = [_configurationFolder
        stringByAppendingPathComponent:[NSString
                                           stringWithFormat:@"list-%@", [[NSProcessInfo processInfo]
                                                                            globallyUniqueString]]];
    contents = [NSString stringWithFormat:@"username = %@\npassword = %@\n",
                                          [user stringByReplacingOccurrencesOfString:@"\\"
                                                                          withString:@"/"],
                                          password ?: @""];
    if (![self writePrivateFile:[private stringByAppendingPathComponent:@"auth"]
                       contents:contents]) {
      return nil;
    }
    [arguments addObject:@"-A"];
    [arguments addObject:[private stringByAppendingPathComponent:@"auth"]];
  }
  status = _runner(smbclient, arguments, nil, ListDeadline, &output);
  if (private != nil) {
    [[NSFileManager defaultManager] removeItemAtPath:private error:NULL];
  }
  if (status != 0) {
    return nil;
  }
  for (NSString *line in [output componentsSeparatedByString:@"\n"]) {
    NSArray *fields = [line componentsSeparatedByString:@"|"];
    if ([fields count] >= 2 && [[fields firstObject] isEqual:@"Disk"] &&
        ![[fields objectAtIndex:1] hasSuffix:@"$"]) {
      [shares addObject:[fields objectAtIndex:1]];
    }
  }
  return shares;
}

#pragma mark Unmounting (S-NET-305)

- (BOOL)unmountPath:(NSString *)path error:(NSString **)message
{
  NSString *output = nil;
  NSArray *smb;
  BOOL done = NO;

  @synchronized(SMBMounts) {
    smb = [SMBMounts objectForKey:path];
  }
  if (smb != nil) {
    /* S-NET-308: smbnetfs in the foreground is the mount. */
    EndSMBMount([smb objectAtIndex:0], path, [smb objectAtIndex:1]);
    return YES;
  }
  if ([path hasPrefix:[_avfsFolder stringByAppendingPathComponent:@"#dav:"]]) {
    /* S-NET-309: a WebDAV server is a folder of the AVFS tree, which other
     * servers and programs share; there is nothing of its own to unmount. */
    return YES;
  }
  for (GWMountEntry *entry in _tableReader()) {
    if ([[entry mountPoint] isEqual:path] && [entry fuseProgram] != nil) {
      done = [self unmountFUSE:path output:&output];
      break;
    }
  }
  if (!done) {
    if (message != NULL) {
      *message = output != nil ? FirstErrorLine(output) : @"The share is not mounted.";
    }
    return NO;
  }
  /* Only our own folders, and with rmdir only: it refuses a folder that
   * is not empty and never lists it. */
  if ([path hasPrefix:[_mountFolder stringByAppendingString:@"/"]]) {
    rmdir([path fileSystemRepresentation]);
  }
  return YES;
}

@end
