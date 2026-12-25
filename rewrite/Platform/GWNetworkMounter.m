/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Mounting and unmounting shares (S-NET-301 to S-NET-308, S-NET-401,
 * S-NET-402, S-NET-404), written from the sshfs(1), ssh(1), ssh_config(5),
 * smbnetfs(1), smbnetfs's sample configuration and smbclient(1).  Every tool runs
 * without a shell, through the injectable runner with a deadline, or the
 * injectable starter for smbnetfs, whose process is the mount. */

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
  @try {
    [task launch];
  }
  @catch (NSException *exception) {
    [[NSFileManager defaultManager] removeItemAtPath:file error:NULL];
    if (output != NULL) {
      *output = [exception reason];
    }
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
  @try {
    [task launch];
  }
  @catch (NSException *exception) {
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
  return fallback ?: @"The connection failed.";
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

@implementation GWNetworkMounter {
  GWSystem _system;
  /* S-NET-404: what the ssh client is given on top of its defaults, found
   * once; nil until then. */
  NSArray *_sshAlgorithmOptions;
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
    _mountFolder = [base stringByAppendingPathComponent:@"Volumes"];
    _configurationFolder = [base stringByAppendingPathComponent:@"SMB"];
    _knownHostsFile = [base stringByAppendingPathComponent:@"known_hosts"];
    _mountDeadline = MountDeadline;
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

#pragma mark Legacy algorithms (S-NET-404)

/* The algorithms old embedded servers (Dropbear on routers, NAS boxes and
 * printers) may offer as their only choice, which current OpenSSH clients no
 * longer offer by default, each list strongest first.  They are appended to
 * the client's defaults with "+", so they rank last: a server that speaks any
 * modern algorithm still gets that one, and these come into play only with a
 * server that offers nothing else. */
static NSArray *LegacyAlgorithms(void)
{
  return @[
    @[
      @"KexAlgorithms", @"kex",
      @[
        @"diffie-hellman-group14-sha1", @"diffie-hellman-group1-sha1",
        @"diffie-hellman-group-exchange-sha1"
      ]
    ],
    @[ @"HostKeyAlgorithms", @"key", @[ @"ssh-rsa", @"ssh-dss" ] ],
    /* The name changed in OpenSSH 8.5; the older one is tried second. */
    @[ @"PubkeyAcceptedAlgorithms", @"key", @[ @"ssh-rsa", @"ssh-dss" ] ],
    @[ @"Ciphers", @"cipher", @[ @"aes128-cbc", @"aes256-cbc", @"3des-cbc" ] ],
    @[ @"MACs", @"mac", @[ @"hmac-sha1" ] ]
  ];
}

/* The ssh options appending the legacy algorithms the client lists for each
 * query (ssh -Q), pubkeyName naming the option for the client's own key
 * algorithms.  An ssh that meets a name it does not know refuses to run, so
 * only the names it listed are used. */
static NSArray *LegacyAlgorithmOptions(NSDictionary *lists, NSString *pubkeyName)
{
  NSMutableArray *options = [NSMutableArray array];

  for (NSArray *entry in LegacyAlgorithms()) {
    NSArray *known = [lists objectForKey:[entry objectAtIndex:1]];
    NSMutableArray *names = [NSMutableArray array];
    NSString *option = [entry objectAtIndex:0];

    for (NSString *name in [entry objectAtIndex:2]) {
      if ([known containsObject:name]) {
        [names addObject:name];
      }
    }
    if ([option isEqual:@"PubkeyAcceptedAlgorithms"]) {
      option = pubkeyName;
    }
    if ([names count] > 0) {
      [options addObjectsFromArray:@[
        @"-o", [NSString stringWithFormat:@"%@=+%@", option, [names componentsJoinedByString:@","]]
      ]];
    }
  }
  return options;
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

/* The ssh options for the legacy algorithms the installed client supports,
 * asked once.  Empty without an ssh client (Windows has none we run) or with
 * one that takes none of them, which then still has these by default. */
- (NSArray *)sshAlgorithmOptionsOf:(NSString *)ssh
{
  @synchronized(self) {
    if (_sshAlgorithmOptions == nil) {
      NSMutableDictionary *lists = [NSMutableDictionary dictionary];
      NSArray *options = @[];

      for (NSString *query in @[ @"kex", @"key", @"cipher", @"mac" ]) {
        NSString *output = nil;

        if (_runner(ssh, @[ @"-Q", query ], nil, AliveDeadline, &output) == 0) {
          [lists setObject:[output componentsSeparatedByCharactersInSet:
                                       [NSCharacterSet whitespaceAndNewlineCharacterSet]]
                    forKey:query];
        }
      }
      for (NSString *pubkeyName in @[ @"PubkeyAcceptedAlgorithms", @"PubkeyAcceptedKeyTypes" ]) {
        NSArray *candidate = LegacyAlgorithmOptions(lists, pubkeyName);

        if ([candidate count] > 0 && [self ssh:ssh takesOptions:candidate]) {
          options = candidate;
          break;
        }
      }
      _sshAlgorithmOptions = options;
    }
    return _sshAlgorithmOptions;
  }
}

/* sshfs passes only the ssh options it knows itself (not
 * PubkeyAcceptedAlgorithms), so they go into the ssh command it runs, which
 * also makes it the client that was asked.  log, when given, is where ssh
 * writes what it says (-E): sshfs does not pass ssh's messages on, and
 * says only "read: Connection reset by peer" (S-NET-503).  sshfs splits
 * the command at spaces and its option parser at commas, so commas are
 * escaped; the log goes to the application's own folder, whose path has
 * no spaces. */
- (NSArray *)sshCommandArgumentsWithLog:(NSString *)log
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
  [words addObjectsFromArray:[self sshAlgorithmOptionsOf:ssh]];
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
  return [self sshfsArgumentsFor:address mountPoint:mountPoint withPassword:password sshLog:nil];
}

- (NSArray *)sshfsArgumentsFor:(GWServerAddress *)address
                    mountPoint:(NSString *)mountPoint
                  withPassword:(BOOL)password
                        sshLog:(NSString *)sshLog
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
  [arguments addObjectsFromArray:[self sshCommandArgumentsWithLog:sshLog]];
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
          ? [NSString stringWithFormat:@"%@ on %@", [address displayName], address.host]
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
      @"The server and this computer have no key exchange method in common."
    ],
    @[
      @"no matching host key type", @"The server and this computer have no host key type in common."
    ],
    @[ @"no matching cipher", @"The server and this computer have no cipher in common." ],
    @[
      @"no matching MAC",
      @"The server and this computer have no message authentication method in common."
    ],
    @[ @"Permission denied", @"The server did not accept the user name or password." ],
    @[
      @"Connection refused",
      @"The server refused the connection: no SFTP service answers on that port."
    ],
    @[ @"Could not resolve hostname", @"The server's name could not be found." ],
    @[ @"Connection timed out", @"The server could not be reached." ],
    @[ @"No route to host", @"The server could not be reached." ]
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
                mountPoint:(NSString **)mountPoint
                     error:(NSString **)message
{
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
    return Failed(message, @"Connecting to SFTP servers needs the program sshfs, which is not "
                           @"installed.");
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
                                    sshLog:sshLog],
                   password != nil ? [password stringByAppendingString:@"\n"] : nil, MountDeadline,
                   &output);
  sshSaid = [NSString stringWithContentsOfFile:sshLog encoding:NSUTF8StringEncoding error:NULL];
  /* A mounted ssh keeps the file open; it only loses its name. */
  [[NSFileManager defaultManager] removeItemAtPath:sshLog error:NULL];
  if (status == 0) {
    if (mountPoint != NULL) {
      *mountPoint = point;
    }
    return GWMountDone;
  }
  /* S-NET-502: rmdir only, which refuses a folder that is not empty. */
  rmdir([point fileSystemRepresentation]);
  if (status == -2) {
    return Failed(message, @"The server did not answer.");
  }
  said = [NSString stringWithFormat:@"%@\n%@", sshSaid ?: @"", output ?: @""];
  if (Says(said, @"IDENTIFICATION HAS CHANGED") || Says(said, @"Host key verification failed")) {
    return Failed(message, [NSString stringWithFormat:@"The identity of the server \"%@\" changed "
                                                      @"since the last connection, so no password "
                                                      @"was sent.",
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
    return Failed(message, @"smbnetfs is needed to connect to SMB servers, and it is not "
                           @"installed.");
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
    return Failed(message, @"The configuration for smbnetfs could not be written.");
  }
  environment = [[[NSProcessInfo processInfo] environment] mutableCopy];
  [environment setObject:private forKey:@"HOME"];
  process = _starter(smbnetfs, @[ @"-f", point ], environment,
                     [private stringByAppendingPathComponent:@"output"]);
  if (process == nil) {
    DiscardSMBMount(point, private);
    return Failed(message, @"smbnetfs could not be started.");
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
    return Failed(message, @"The server did not answer.");
  }
  /* Only a listing shows whether the server takes the login. */
  status = ls != nil ? _runner(ls, @[ [point stringByAppendingPathComponent:server] ], nil,
                               ListDeadline, NULL)
                     : -1;
  if (status != 0) {
    EndSMBMount(process, point, private);
    if (status == -2) {
      return Failed(message, @"The server did not answer.");
    }
    if (password == nil && !guest) {
      return GWMountNeedsPassword;
    }
    return Failed(message, [NSString stringWithFormat:@"Could not connect to %@.  Check the user "
                                                      @"name and password.",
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

- (GWMountResult)mount:(GWServerAddress *)address
                  user:(NSString *)user
              password:(NSString *)password
                 guest:(BOOL)guest
            mountPoint:(NSString **)mountPoint
                 error:(NSString **)message
{
  if (address.protocol == GWNetworkProtocolSFTP) {
    if (user != nil && address.user == nil) {
      address = [address addressWithUser:user];
    }
    return [self mountSFTP:address password:password mountPoint:mountPoint error:message];
  }
  if (address.protocol != GWNetworkProtocolSMB) {
    return Failed(message, @"WebDAV servers are listed, but connecting to them is not "
                           @"supported.");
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
