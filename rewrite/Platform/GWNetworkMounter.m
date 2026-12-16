/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Mounting and unmounting shares (S-NET-301 to S-NET-307, S-NET-401,
 * S-NET-402), written from the sshfs(1), ssh_config(5), gio(1) and
 * smbclient(1) manuals.  Every tool runs without a shell, with a deadline,
 * through the injectable runner. */

#import "GWNetwork.h"

#include <signal.h>
#include <unistd.h>

static const NSTimeInterval MountDeadline = 60;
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

@implementation GWNetworkMounter {
  GWSystem _system;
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
    _tableReader = ^NSArray *(void) {
      return [GWMountEntry currentEntries];
    };
    _mountFolder = [base stringByAppendingPathComponent:@"Volumes"];
    _knownHostsFile = [base stringByAppendingPathComponent:@"known_hosts"];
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
  NSString *remote = [NSString stringWithFormat:@"%@:%@", host, address.path];

  return address.user != nil ? [NSString stringWithFormat:@"%@@%@", address.user, remote] : remote;
}

- (NSArray *)sshfsArgumentsFor:(GWServerAddress *)address
                    mountPoint:(NSString *)mountPoint
                  withPassword:(BOOL)password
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
  return arguments;
}

- (NSString *)gioURLFor:(GWServerAddress *)address user:(NSString *)user
{
  /* S-NET-303: an SMB server by its address when discovery knows it. */
  NSString *where = (address.protocol == GWNetworkProtocolSMB && address.address != nil)
                        ? address.address
                        : address.host;
  NSMutableString *url =
      [NSMutableString stringWithFormat:@"%@://", GWNetworkSchemeOfProtocol(address.protocol)];

  if (user ?: address.user) {
    [url appendFormat:@"%@@", user ?: address.user];
  }
  [url appendString:where];
  if (address.port > 0) {
    [url appendFormat:@":%ld", (long)address.port];
  }
  [url appendString:address.path];
  return url;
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
  NSString *point, *output = nil;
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
  status = _runner(
      sshfs, [self sshfsArgumentsFor:address mountPoint:point withPassword:password != nil],
      password != nil ? [password stringByAppendingString:@"\n"] : nil, MountDeadline, &output);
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
  if (Says(output, @"IDENTIFICATION HAS CHANGED") ||
      Says(output, @"Host key verification failed")) {
    return Failed(message, [NSString stringWithFormat:@"The identity of the server \"%@\" changed "
                                                      @"since the last connection, so no password "
                                                      @"was sent.",
                                                      address.host]);
  }
  if (password == nil && Says(output, @"Permission denied")) {
    return GWMountNeedsPassword;
  }
  return Failed(message, FirstErrorLine(output));
}

- (GWMountResult)mountWithGio:(GWServerAddress *)address
                         user:(NSString *)user
                     password:(NSString *)password
                        guest:(BOOL)guest
                   mountPoint:(NSString **)mountPoint
                        error:(NSString **)message
{
  NSString *gio = _toolLocator(@"gio");
  BOOL anonymous = guest || (password == nil && address.protocol == GWNetworkProtocolSMB);
  NSString *url = [self gioURLFor:address user:anonymous ? nil : user];
  NSMutableArray *arguments = [NSMutableArray arrayWithObject:@"mount"];
  NSString *input = nil, *output = nil;
  int status;

  if (gio == nil) {
    return Failed(
        message,
        [NSString stringWithFormat:@"Connecting to %@ servers needs the program "
                                   @"gio (gvfs), which is not installed.",
                                   address.protocol == GWNetworkProtocolSMB ? @"SMB" : @"WebDAV"]);
  }
  if (anonymous) {
    [arguments addObject:@"-a"];
  }
  else if (password != nil) {
    /* gio's prompts: user, then for SMB the domain (its default kept),
     * then the password. */
    input = address.protocol == GWNetworkProtocolSMB
                ? [NSString stringWithFormat:@"%@\n\n%@\n", user ?: @"", password]
                : [NSString stringWithFormat:@"%@\n%@\n", user ?: @"", password];
  }
  [arguments addObject:url];
  status = _runner(gio, arguments, input, MountDeadline, &output);
  if (status == -2) {
    return Failed(message, @"The server did not answer.");
  }
  if (status != 0 && !Says(output, @"already mounted")) {
    if (password == nil && !guest &&
        (Says(output, @"denied") || Says(output, @"password") || Says(output, @"authenticat") ||
         Says(output, @"login") || Says(output, @"logon"))) {
      return GWMountNeedsPassword;
    }
    return Failed(message, FirstErrorLine(output));
  }
  status = _runner(gio, @[ @"info", url ], nil, ListDeadline, &output);
  for (NSString *line in [output componentsSeparatedByString:@"\n"]) {
    NSString *trimmed =
        [line stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
    if ([trimmed hasPrefix:@"local path:"]) {
      if (mountPoint != NULL) {
        *mountPoint = [[trimmed substringFromIndex:11]
            stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceCharacterSet]];
      }
      return GWMountDone;
    }
  }
  return Failed(message, @"The share is connected, but it has no folder (gvfs-fuse is not "
                         @"running).");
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
  if (address.protocol == GWNetworkProtocolSMB && [address share] == nil) {
    return GWMountNeedsShare;
  }
  return [self mountWithGio:address
                       user:user
                   password:password
                      guest:guest
                 mountPoint:mountPoint
                      error:message];
}

- (NSArray *)sharesOfServer:(GWServerAddress *)address
{
  NSString *smbclient = _toolLocator(@"smbclient");
  NSString *output = nil;
  NSMutableArray *shares = [NSMutableArray array];
  NSString *where = address.address ?: address.host;

  if (smbclient == nil) {
    return nil;
  }
  /* Anonymously: the list of shares is public on most servers. */
  if (_runner(smbclient, @[ @"-L", [@"//" stringByAppendingString:where], @"-N", @"-g" ], nil,
              ListDeadline, &output) != 0) {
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
  BOOL done = NO;

  if ([path rangeOfString:@"/gvfs/"].location != NSNotFound) {
    NSString *gio = _toolLocator(@"gio");
    done = gio != nil && _runner(gio, @[ @"mount", @"-u", path ], nil, ListDeadline, &output) == 0;
  }
  else {
    for (GWMountEntry *entry in _tableReader()) {
      if ([[entry mountPoint] isEqual:path] && [entry fuseProgram] != nil) {
        done = [self unmountFUSE:path output:&output];
        break;
      }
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
