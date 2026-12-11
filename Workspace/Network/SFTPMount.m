/*
 * SFTPMount.m
 * 
 * Encapsulates all SFTP mounting functionality
 */

#import "SFTPMount.h"
#import "NetworkServiceItem.h"
#import <GNUstepBase/GNUstep.h>
#include <unistd.h>
#if defined(__FreeBSD__) || defined(__NetBSD__) || defined(__OpenBSD__) || defined(__DragonFly__) || defined(__APPLE__)
# include <sys/param.h>
# include <sys/mount.h>
#elif !defined(_WIN32)
# include <sys/statfs.h>
#endif

/* SFTPMountResult implementation */
@implementation SFTPMountResult

@synthesize success;
@synthesize mountPath;
@synthesize errorMessage;
@synthesize pid;

+ (instancetype)successWithPath:(NSString *)path pid:(int)processId
{
  SFTPMountResult *result = [[SFTPMountResult alloc] init];
  result.success = YES;
  result.mountPath = path;
  result.pid = processId;
  return [result autorelease];
}

+ (instancetype)failureWithError:(NSString *)error
{
  SFTPMountResult *result = [[SFTPMountResult alloc] init];
  result.success = NO;
  result.errorMessage = error;
  return [result autorelease];
}

- (id)init
{
  self = [super init];
  if (self) {
    success = NO;
    mountPath = nil;
    errorMessage = nil;
    pid = 0;
  }
  return self;
}

- (void)dealloc
{
  RELEASE(mountPath);
  RELEASE(errorMessage);
  [super dealloc];
}

@end

/* SFTPMount implementation */
@implementation SFTPMount

- (id)init
{
  self = [super init];
  if (self) {
    username = nil;
    password = nil;
    hostname = nil;
    port = 0;
    remotePath = nil;
    mountPoint = nil;
    sshfsTask = nil;
    logHandle = nil;  /* Not owned by us - owned by NSTask */
    sshfsLogPath = nil;
    tempPasswordFile = nil;
    tempSSHConfigFile = nil;
  }
  return self;
}

- (void)dealloc
{
  RELEASE(username);
  RELEASE(password);
  RELEASE(hostname);
  RELEASE(remotePath);
  RELEASE(mountPoint);
  RELEASE(sshfsTask);
  /* logHandle is owned by NSTask, do not release it */
  logHandle = nil;
  RELEASE(sshfsLogPath);
  
  /* Clean up temp password file if it exists */
  if (tempPasswordFile) {
    [[NSFileManager defaultManager] removeItemAtPath:tempPasswordFile error:nil];
    RELEASE(tempPasswordFile);
  }
  
  /* Clean up temp SSH config file if it exists */
  if (tempSSHConfigFile) {
    [[NSFileManager defaultManager] removeItemAtPath:tempSSHConfigFile error:nil];
    RELEASE(tempSSHConfigFile);
  }
  
  [super dealloc];
}

- (BOOL)isSshfsAvailable
{
  /* Check if sshfs command exists in PATH */
  NSTask *checkTask = [[NSTask alloc] init];
  @try {
    [checkTask setLaunchPath:@"/usr/bin/which"];
    [checkTask setArguments:@[@"sshfs"]];
    [checkTask launch];
    [checkTask waitUntilExit];
    
    if ([checkTask terminationStatus] == 0) {
      return YES;
    } else {
      return NO;
    }
  }
  @catch (NSException *exception) {
    return NO;
  }
  @finally {
    [checkTask release];
  }
}

- (BOOL)isSshpassAvailable
{
  NSTask *checkTask = [[NSTask alloc] init];
  @try {
    [checkTask setLaunchPath:@"/usr/bin/which"];
    [checkTask setArguments:@[@"sshpass"]];
    [checkTask launch];
    [checkTask waitUntilExit];
    
    BOOL available = ([checkTask terminationStatus] == 0);
    if (available) {
    } else {
    }
    return available;
  }
  @catch (NSException *exception) {
    return NO;
  }
  @finally {
    [checkTask release];
  }
}


- (NSString *)resolveMdnsHostname:(NSString *)aHostname
{
#if defined(__FreeBSD__) || defined(__NetBSD__) || defined(__OpenBSD__) || defined(__DragonFly__) || defined(__APPLE__)
  if (!aHostname || ![aHostname hasSuffix:@".local"]) {
    return nil;
  }

  NSTask *dnsTask = [[NSTask alloc] init];
  NSPipe *outputPipe = [NSPipe pipe];
  NSFileHandle *readHandle = [outputPipe fileHandleForReading];

  [dnsTask setLaunchPath:@"/usr/bin/dns-sd"];
  [dnsTask setArguments:@[@"-q", aHostname]];
  [dnsTask setStandardOutput:outputPipe];
  [dnsTask setStandardError:outputPipe];

  @try {
    [dnsTask launch];

    /* dns-sd -q keeps listening after it has answered, so it gets three
     * seconds. A deadline poll rather than a delayed block: the block would
     * outlive dnsTask, which is released as soon as this method returns. */
    NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:3.0];
    while ([dnsTask isRunning] && [deadline timeIntervalSinceNow] > 0) {
      [NSThread sleepForTimeInterval:0.05];
    }
    if ([dnsTask isRunning]) {
      [dnsTask terminate];
    }
    [dnsTask waitUntilExit];

    NSData *outputData = [readHandle readDataToEndOfFile];
    NSString *output = [[NSString alloc] initWithData:outputData encoding:NSUTF8StringEncoding];

    NSArray *lines = [output componentsSeparatedByString:@"\n"];
    for (NSString *line in lines) {
      NSArray *parts = [line componentsSeparatedByString:@" "];
      if (parts.count >= 8) {
        NSString *name = [parts objectAtIndex:5];
        NSString *type = [parts objectAtIndex:6];
        NSString *rdata = [parts objectAtIndex:7];
        if ([name isEqualToString:aHostname] && [type isEqualToString:@"Addr"] && [rdata length] > 0) {
          [dnsTask release];
          [output release];
          return rdata;
        }
      }
    }
  }
  @catch (NSException *exception) {
    NSLog(@"SFTPMount: dns-sd resolution failed: %@", exception);
  }
  @finally {
    if ([dnsTask isRunning]) {
      [dnsTask terminate];
    }
    [dnsTask release];
  }
#endif
  return nil;
}

- (NSString *)detectHostKeyAlgorithmsForHost:(NSString *)host port:(int)p
{
  if (!host || [host length] == 0) return nil;

  NSString *sshKeyscan = @"/usr/bin/ssh-keyscan";
  NSFileManager *fm = [NSFileManager defaultManager];
  if (![fm isExecutableFileAtPath:sshKeyscan]) {
    return nil;
  }

  NSTask *task = [[NSTask alloc] init];
  [task setLaunchPath:sshKeyscan];

  NSMutableArray *args = [NSMutableArray array];
  /* Add timeout to prevent hanging on unreachable hosts */
  [args addObject:@"-T"];
  [args addObject:@"5"];  /* 5 second timeout */
  if (p > 0 && p != 22) {
    [args addObject:@"-p"];
    [args addObject:[NSString stringWithFormat:@"%d", p]];
  }
  /* Ask for a broad set of key types (exclude dsa, removed in OpenSSH 10+) */
  [args addObject:@"-t"];
  [args addObject:@"rsa,ecdsa,ed25519"]; 
  [args addObject:host];
  [task setArguments:args];

  NSPipe *outPipe = [NSPipe pipe];
  [task setStandardOutput:outPipe];
  [task setStandardError:[NSPipe pipe]];

  @try {
    [task launch];
    [task waitUntilExit];

    NSData *outData = [[outPipe fileHandleForReading] readDataToEndOfFile];
    if (!outData || [outData length] == 0) {
      [task release];
      return nil;
    }

    NSString *outString = [[[NSString alloc] initWithData:outData encoding:NSUTF8StringEncoding] autorelease];
    NSMutableSet *foundTypes = [NSMutableSet set];
    NSArray *lines = [outString componentsSeparatedByString:@"\n"];
    for (NSString *line in lines) {
      if ([line length] == 0) continue;
      NSArray *parts = [line componentsSeparatedByString:@" "];
      if ([parts count] < 2) continue;
      NSString *type = [parts objectAtIndex:1];
      if (type && [type length] > 0) {
        [foundTypes addObject:type];
      }
    }

    if ([foundTypes count] == 0) {
      [task release];
      return nil;
    }

    /* Prefer modern algorithms first when building list */
    NSArray *preferredOrder = @[ @"ssh-ed25519",
                                 @"ecdsa-sha2-nistp521",
                                 @"ecdsa-sha2-nistp384",
                                 @"ecdsa-sha2-nistp256",
                                 @"ssh-rsa",
                                 @"ssh-dss" ];

    NSMutableArray *result = [NSMutableArray array];
    for (NSString *alg in preferredOrder) {
      if ([foundTypes containsObject:alg]) {
        [result addObject:alg];
      }
    }

    /* If none of the preferred names matched (older ssh-keyscan variants), append whatever we found */
    if ([result count] == 0) {
      for (NSString *alg in foundTypes) {
        [result addObject:alg];
      }
    }

    NSString *joined = [result componentsJoinedByString:@","];
    [task release];
    return joined;
  }
  @catch (NSException *e) {
    [task release];
    return nil;
  }
}

- (NSString *)improveErrorMessage:(NSString *)rawError 
                        hostname:(NSString *)host 
                        username:(NSString *)user
{
  if (!rawError || [rawError length] == 0) {
    return @"Unknown error occurred during mounting";
  }
  
  NSString *lowerError = [rawError lowercaseString];
  
  /* Authentication errors */
  if ([lowerError containsString:@"permission denied"]) {
    if ([lowerError containsString:@"publickey"]) {
      return [NSString stringWithFormat:
        @"SSH key authentication failed for user '%@' on %@.\n\n"
        @"Make sure:\n"
        @"• Your SSH public key is added to ~/.ssh/authorized_keys on the remote server\n"
        @"• The key permissions are correct (chmod 700 ~/.ssh, chmod 600 authorized_keys)\n"
        @"• SSH agent has your key loaded (ssh-add)", user, host];
    } else {
      return [NSString stringWithFormat:
        @"Password authentication failed for user '%@' on %@.\n\n"
        @"Please verify your username and password are correct.", user, host];
    }
  }
  
  /* Host key errors */
  if ([lowerError containsString:@"host key verification failed"]) {
    return [NSString stringWithFormat:
      @"Host key verification failed for %@.\n\n"
      @"This could be due to:\n"
      @"• First connection to this host (run 'ssh -o StrictHostKeyChecking=accept-new %@@%@' to accept)\n"
      @"• Host key has changed (possible security issue!)\n"
      @"• DNS or IP address mismatch", host, user, host];
  }
  
  if ([lowerError containsString:@"key_type_mismatch"] || 
      [lowerError containsString:@"no matching host key type"]) {
    return [NSString stringWithFormat:
      @"SSH host key algorithm mismatch for %@.\n\n"
      @"The server uses an algorithm your SSH client doesn't support.\n"
      @"This is often because the server uses older RSA keys.\n"
      @"Try updating OpenSSH or configuring supported algorithms in ~/.ssh/config", host];
  }
  
  /* Algorithm/cipher errors */
  if ([lowerError containsString:@"no matching cipher"] ||
      [lowerError containsString:@"no matching key exchange"]) {
    return [NSString stringWithFormat:
      @"SSH cipher/algorithm negotiation failed with %@.\n\n"
      @"The client and server don't support common encryption algorithms.\n"
      @"This often happens with very old or very new servers.\n"
      @"Try adding cipher options to ~/.ssh/config for host %@", host, host];
  }
  
  /* Connection errors */
  if ([lowerError containsString:@"connection refused"] ||
      [lowerError containsString:@"connect_to_host"]) {
    return [NSString stringWithFormat:
      @"Connection refused by %@.\n\n"
      @"Make sure:\n"
      @"• SSH server is running on %@ (default port 22)\n"
      @"• Firewall is not blocking SSH connections\n"
      @"• You have network connectivity to %@", host, host, host];
  }
  
  if ([lowerError containsString:@"name or service not known"] ||
      [lowerError containsString:@"getaddrinfo"] ||
      [lowerError containsString:@"nodename nor servname provided"]) {
    return [NSString stringWithFormat:
      @"Cannot resolve hostname '%@'.\n\n"
      @"Make sure:\n"
      @"• The hostname is spelled correctly\n"
      @"• DNS is working (try 'ping %@')\n"
      @"• Network connectivity is available", host, host];
  }
  
  if ([lowerError containsString:@"timed out"] ||
      [lowerError containsString:@"timeout"]) {
    return [NSString stringWithFormat:
      @"Connection to %@ timed out.\n\n"
      @"Make sure:\n"
      @"• %@ is reachable and online\n"
      @"• No firewall is blocking port 22\n"
      @"• Network connectivity is stable", host, host];
  }
  
  /* Remote filesystem errors */
  if ([lowerError containsString:@"permission denied"] && 
      [lowerError containsString:@"remote"]) {
    return [NSString stringWithFormat:
      @"Permission denied accessing remote path on %@.\n\n"
      @"Make sure user '%@' has read and execute permissions on the remote path.", host, user];
  }
  
  if ([lowerError containsString:@"no such file or directory"]) {
    return [NSString stringWithFormat:
      @"Remote path not found on %@.\n\n"
      @"The path does not exist on the remote server or is not accessible by user '%@'.", host, user];
  }
  
  /* Default: return the original error with some context */
  return [NSString stringWithFormat:
    @"Failed to connect to %@ as user '%@'.\n\n"
    @"SSH error:\n%@", host, user, rawError];
}

- (BOOL)isMountedCorrectly:(NSString *)mpath 
                 toHostname:(NSString *)expectedHostname 
                   username:(NSString *)user
{
  NSFileManager *fm = [NSFileManager defaultManager];
  
  /* Check if mount point exists and is a directory */
  BOOL isDir = NO;
  if (![fm fileExistsAtPath:mpath isDirectory:&isDir] || !isDir) {
    return NO;
  }
  
  /* Try to access the mount point - if it's not mounted, this will fail */
  NSError *listError = nil;
  [fm contentsOfDirectoryAtPath:mpath error:&listError];
  if (listError) {
    return NO;
  }
  
  /* Check /proc/mounts to verify it's actually an sshfs mount */
  NSString *procMounts = @"/proc/mounts";
  NSError *readError = nil;
  NSString *mountsContent = [NSString stringWithContentsOfFile:procMounts 
                                                       encoding:NSUTF8StringEncoding 
                                                          error:&readError];
  if (!mountsContent) {
    /* If we can access the mount point, assume it's correct even if we can't check /proc/mounts */
    return YES;
  }
  
  /* Look for a line that matches: user@hostname:... on mpath type fuse.sshfs */
  NSArray *lines = [mountsContent componentsSeparatedByString:@"\n"];
  for (NSString *line in lines) {
    if ([line length] == 0) continue;
    
    NSArray *parts = [line componentsSeparatedByString:@" "];
    if ([parts count] < 3) continue;
    
    NSString *source = [parts objectAtIndex:0];  /* e.g., user@hostname:/path */
    NSString *target = [parts objectAtIndex:1];  /* mount point */
    NSString *fstype = [parts objectAtIndex:2];  /* filesystem type */
    
    /* Check if this is the mount point we're looking for */
    if ([target isEqual:mpath]) {
      /* Verify it's an sshfs mount */
      if ([fstype isEqual:@"fuse.sshfs"]) {
        /* Verify the source contains the right hostname and username */
        NSString *expectedSourcePattern = [NSString stringWithFormat:@"%@@%@:", user, expectedHostname];
        if ([source hasPrefix:expectedSourcePattern]) {
          return YES;
        } else {
          return NO;
        }
      } else {
        return NO;
      }
    }
  }
  
  /* Mount point not found in /proc/mounts - it's not actually mounted */
  return NO;
}

- (SFTPMountResult *)mountService:(NetworkServiceItem *)serviceItem
                         username:(NSString *)user
                         password:(NSString *)pass
                        mountPath:(NSString *)mpath
{
  RELEASE(username);
  RELEASE(password);
  RELEASE(hostname);
  RELEASE(remotePath);
  RELEASE(mountPoint);
  RELEASE(sshfsTask);
  /* logHandle is owned by NSTask, we just set it to nil to forget about it */
  logHandle = nil;
  RELEASE(sshfsLogPath);
  RELEASE(tempPasswordFile);
  if (tempSSHConfigFile) {
    [[NSFileManager defaultManager] removeItemAtPath:tempSSHConfigFile error:nil];
    RELEASE(tempSSHConfigFile);
  }
  
  username = [user copy];
  password = [pass copy];
  mountPoint = [mpath copy];
  
  NSFileManager *fm = [NSFileManager defaultManager];
  
  /* Get service details */
  hostname = [[serviceItem hostName] copy];
  port = [serviceItem port];
  remotePath = [[serviceItem remotePath] copy];
  
  if (!hostname) {
    return [SFTPMountResult failureWithError:@"No hostname available"];
  }

  /* Check if sshfs is available */
  if (![self isSshfsAvailable]) {
    return [SFTPMountResult failureWithError:@"sshfs is not installed"];
  }

  /* Resolve .local hostnames on BSD using dns-sd.
     sshfs needs an IP address for .local hostnames since the system's
     resolver (gethostbyname/etc) may not support mDNS without nss-mdns.
     We keep hostname for SSH config (host key verification) but use
     resolved IP for the sshfs source argument. */
  NSString *resolvedIP = [self resolveMdnsHostname:hostname];
  NSString *sshfsHostname = (resolvedIP != nil) ? resolvedIP : hostname;

  /* Build sshfs arguments */
  NSMutableArray *args = [NSMutableArray array];

  /* Build connection string - use resolved IP for sshfs, original hostname for SSH config */
  NSString *connectionHost = [NSString stringWithFormat:@"%@@%@", username, sshfsHostname];
  NSString *sshfsSource;
  
  if (remotePath && [remotePath length] > 0) {
    sshfsSource = [NSString stringWithFormat:@"%@:%@", connectionHost, remotePath];
  } else {
    sshfsSource = [NSString stringWithFormat:@"%@:", connectionHost];
  }
  
  [args addObject:sshfsSource];
  [args addObject:mountPoint];
  
  /* Add port if non-standard */
  if (port > 0 && port != 22) {
    [args addObject:@"-p"];
    [args addObject:[NSString stringWithFormat:@"%d", port]];
  }
  
  /* Keep sshfs in foreground mode so NSTask can monitor it */
  [args addObject:@"-f"];
  
  /* Add verbose flags for debugging.
     Linux sshfs uses -v (stackable for more verbosity).
     BSD/FreeBSD fuse uses -d for debug/verbose output.
     On Linux -d also enables debug but has different semantics, so we
     use -v -v -v on Linux and -d on BSD. */
#if defined(__FreeBSD__) || defined(__NetBSD__) || defined(__OpenBSD__) || defined(__DragonFly__) || defined(__APPLE__)
  [args addObject:@"-d"];
#else
  [args addObject:@"-v"];
  [args addObject:@"-v"];
  [args addObject:@"-v"];
#endif
  
  /* Build SSH options via a temporary SSH config file.
     sshfs splits ALL -o values on commas, which breaks SSH options that
     contain comma-separated lists (PreferredAuthentications, Ciphers,
     KexAlgorithms, MACs, HostKeyAlgorithms, etc.).
      The reliable solution is to write options to a temp SSH config file
     and use ssh_command to point ssh at it. */

  /* Detect server host key algorithms - use resolved IP if available,
     since .local hostnames may not be resolvable by system's standard resolver */
  NSString *keyscanHost = (resolvedIP != nil) ? resolvedIP : hostname;
  NSString *detectedAlgs = [self detectHostKeyAlgorithmsForHost:keyscanHost port:port];
  NSString *hostKeyAlgs;
  if (detectedAlgs && [detectedAlgs length] > 0) {
    hostKeyAlgs = [NSString stringWithFormat:@"+%@", detectedAlgs];
  } else {
    hostKeyAlgs = @"+ssh-ed25519,ecdsa-sha2-nistp256,ecdsa-sha2-nistp384,ecdsa-sha2-nistp521,rsa-sha2-512,rsa-sha2-256,ssh-rsa";
  }

  /* Create temp SSH config file */
  NSString *sshConfigFileName = [NSString stringWithFormat:@"sshfs_config_%@",
                                 [[NSProcessInfo processInfo] globallyUniqueString]];
  tempSSHConfigFile = [[NSTemporaryDirectory() stringByAppendingPathComponent:sshConfigFileName] copy];

  NSMutableString *sshConfig = [NSMutableString string];
  [sshConfig appendString:@"Host *\n"];
  [sshConfig appendString:@"    StrictHostKeyChecking no\n"];
  [sshConfig appendString:@"    ConnectTimeout 10\n"];
  [sshConfig appendString:@"    ServerAliveInterval 15\n"];
  [sshConfig appendString:@"    ServerAliveCountMax 3\n"];
  /* Support keyboard-interactive (FreeBSD etc.), password, and publickey auth */
  [sshConfig appendString:@"    PreferredAuthentications keyboard-interactive,password,publickey\n"];
  /* Host key algorithms */
  [sshConfig appendFormat:@"    HostKeyAlgorithms %@\n", hostKeyAlgs];
  [sshConfig appendFormat:@"    PubkeyAcceptedAlgorithms %@\n", hostKeyAlgs];
  /* Enable ALL ciphers for maximum compatibility with any server */
  [sshConfig appendString:@"    Ciphers +aes128-ctr,aes192-ctr,aes256-ctr,"
    @"aes128-gcm@openssh.com,aes256-gcm@openssh.com,chacha20-poly1305@openssh.com,"
    @"aes128-cbc,aes192-cbc,aes256-cbc,3des-cbc\n"];
  /* Enable ALL key exchange methods */
  [sshConfig appendString:@"    KexAlgorithms +curve25519-sha256,curve25519-sha256@libssh.org,"
    @"ecdh-sha2-nistp256,ecdh-sha2-nistp384,ecdh-sha2-nistp521,"
    @"diffie-hellman-group-exchange-sha256,diffie-hellman-group14-sha256,"
    @"diffie-hellman-group16-sha512,diffie-hellman-group18-sha512,"
    @"diffie-hellman-group14-sha1,diffie-hellman-group-exchange-sha1,"
    @"diffie-hellman-group1-sha1\n"];
  /* Enable ALL MAC algorithms */
  [sshConfig appendString:@"    MACs +hmac-sha2-256-etm@openssh.com,hmac-sha2-512-etm@openssh.com,"
    @"umac-128-etm@openssh.com,hmac-sha2-256,hmac-sha2-512,umac-128@openssh.com,"
    @"hmac-sha1,hmac-sha1-etm@openssh.com,umac-64-etm@openssh.com,"
    @"umac-64@openssh.com,hmac-md5,hmac-md5-etm@openssh.com\n"];

  NSError *configWriteError = nil;
  [sshConfig writeToFile:tempSSHConfigFile
              atomically:YES
                encoding:NSUTF8StringEncoding
                   error:&configWriteError];
  if (configWriteError) {
    /* Fall back to basic options without comma-containing values */
    [args addObject:@"-o"];
    [args addObject:@"StrictHostKeyChecking=no"];
    [args addObject:@"-o"];
    [args addObject:@"ConnectTimeout=10"];
  } else {
    /* Set permissions on config file */
    [[NSFileManager defaultManager] setAttributes:@{NSFilePosixPermissions: @0600}
                                     ofItemAtPath:tempSSHConfigFile
                                            error:nil];
    /* Use ssh_command to pass the config file to ssh */
    [args addObject:@"-o"];
    [args addObject:[NSString stringWithFormat:@"ssh_command=ssh -F %@", tempSSHConfigFile]];
  }
  
  
  /* Set up task */
  sshfsTask = [[NSTask alloc] init];
  
  /* Create log file for sshfs output */
  NSString *logFileName = [NSString stringWithFormat:@"sshfs_mount_%@.log", 
                                                     [[NSProcessInfo processInfo] globallyUniqueString]];
  sshfsLogPath = [[NSTemporaryDirectory() stringByAppendingPathComponent:logFileName] copy];
  [fm createFileAtPath:sshfsLogPath contents:nil attributes:nil];
  
  logHandle = [NSFileHandle fileHandleForWritingAtPath:sshfsLogPath];
  if (logHandle) {
    /* NSTask will retain the file handle, do not retain it ourselves */
    [sshfsTask setStandardError:logHandle];
    [sshfsTask setStandardOutput:logHandle];
  }
  
  /* Use sshpass if password is provided AND non-empty */
  if (password && [password length] > 0) {
    if (![self isSshpassAvailable]) {
      return [SFTPMountResult failureWithError:@"sshpass is not installed. Cannot use password authentication. Please set up SSH keys instead."];
    }
    
    
    /* Create temporary password file */
    tempPasswordFile = [[NSTemporaryDirectory() stringByAppendingPathComponent:
                        [[NSProcessInfo processInfo] globallyUniqueString]] copy];
    NSError *writeError = nil;
    [password writeToFile:tempPasswordFile 
               atomically:YES 
                 encoding:NSUTF8StringEncoding 
                    error:&writeError];
    
    if (writeError) {
      return [SFTPMountResult failureWithError:[NSString stringWithFormat:@"Failed to write password: %@", writeError]];
    }
    
    /* Set permissions on password file */
    [[NSFileManager defaultManager] setAttributes:@{NSFilePosixPermissions: @0600}
                                     ofItemAtPath:tempPasswordFile
                                            error:nil];
    
    /* Build sshpass command and use /usr/bin/env so sshpass and sshfs are resolved from $PATH */
    [sshfsTask setLaunchPath:@"/usr/bin/env"];
    NSMutableArray *sshpassArgs = [NSMutableArray arrayWithObjects:
                                   @"sshpass", @"-f", tempPasswordFile,
                                   @"sshfs", nil];
    [sshpassArgs addObjectsFromArray:args];
    [sshfsTask setArguments:sshpassArgs];
  } else {
    /* No password - use SSH key authentication */
    /* Use /usr/bin/env so sshfs is resolved from $PATH */
    [sshfsTask setLaunchPath:@"/usr/bin/env"];
    NSMutableArray *envArgs = [NSMutableArray arrayWithObject:@"sshfs"];
    [envArgs addObjectsFromArray:args];
    [sshfsTask setArguments:envArgs];
  }
  
  /* Launch and monitor */
  int status = -1;
  NSString *errorString = nil;
  
  NS_DURING
    {
      
      /* If mount point already has something mounted, unmount it first */
#ifdef _WIN32
      if (0) { /* no statfs()/FUSE on Windows: nothing to unmount */
#else
      struct statfs statbuf;
      if (statfs([mountPoint UTF8String], &statbuf) == 0) {
#endif
        /* Mount point exists and is accessible - check if something is mounted there */
        NSFileManager *fm = [NSFileManager defaultManager];
        NSError *testError = nil;
        /* Try to list - if it works, something might be mounted there */
        [fm contentsOfDirectoryAtPath:mountPoint error:&testError];
        if (!testError) {
          /* Directory is accessible - check /proc/mounts to see if there's a mount */
          NSString *procMounts = @"/proc/mounts";
          NSString *mountsContent = [NSString stringWithContentsOfFile:procMounts 
                                                              encoding:NSUTF8StringEncoding 
                                                                 error:nil];
          if ([mountsContent rangeOfString:mountPoint].location != NSNotFound) {
            NSTask *umountTask = [[NSTask alloc] init];
            [umountTask setLaunchPath:@"/usr/bin/fusermount"];
            [umountTask setArguments:@[@"-u", mountPoint]];
            @try {
              [umountTask launch];
              [umountTask waitUntilExit];
              if ([umountTask terminationStatus] == 0) {
              } else {
              }
            } @catch (NSException *e) {
            }
            [umountTask release];
            /* Wait a moment for unmount to complete */
            usleep(500000); // 0.5 seconds
          }
        }
      }
      
      [sshfsTask launch];
      
      
      /* Wait up to 10 seconds for mount to become accessible */
      int maxAttempts = 20;
      int attempt = 0;
      BOOL mounted = NO;
      
      while (attempt < maxAttempts && !mounted) {
        usleep(500000); // 0.5 seconds
        attempt++;
        
        /* Check if process is still running */
        if (![sshfsTask isRunning]) {
          status = [sshfsTask terminationStatus];
          
          /* Close handle to flush output */
          if (logHandle) {
            @try {
              [logHandle closeFile];
            } @catch (NSException *e) {
            }
            logHandle = nil;
          }
          
          /* Read error log */
          NSError *readError = nil;
          errorString = [NSString stringWithContentsOfFile:sshfsLogPath 
                                                  encoding:NSUTF8StringEncoding 
                                                     error:&readError];
          if (!errorString || [errorString length] == 0) {
            errorString = @"sshfs exited unexpectedly with no error output";
          }
          break;
        }
        
        /* Try to access mount point */
        NSError *listError = nil;
        [fm contentsOfDirectoryAtPath:mountPoint error:&listError];
        
        if (!listError) {
          mounted = YES;
          status = 0;
        } else {
        }
      }
      
      if (!mounted && [sshfsTask isRunning]) {
        status = 0;
      }
    }
  NS_HANDLER
    {
      [fm removeItemAtPath:mountPoint error:nil];
      return [SFTPMountResult failureWithError:[NSString stringWithFormat:@"Failed to launch: %@", 
                                                                           [localException reason]]];
    }
  NS_ENDHANDLER
  
  /* Check result */
  if (status == 0 && [sshfsTask isRunning]) {
    return [SFTPMountResult successWithPath:mountPoint pid:[sshfsTask processIdentifier]];
  } else {
    
    if (!errorString) {
      errorString = @"Mount failed - unable to read error details";
    }
    
    /* Terminate sshfs task if it's still running */
    if ([sshfsTask isRunning]) {
      @try {
        [sshfsTask terminate];
        [sshfsTask waitUntilExit];
      } @catch (NSException *e) {
      }
    }
    
    /* Cleanup on failure - unmount the mount point */
    NSTask *umountTask = [[NSTask alloc] init];
    [umountTask setLaunchPath:@"/usr/bin/fusermount"];
    [umountTask setArguments:@[@"-u", mountPoint]];
    @try {
      [umountTask launch];
      [umountTask waitUntilExit];
    } @catch (NSException *e) {
    }
    [umountTask release];
    
    /* Remove the mount point directory */
    [fm removeItemAtPath:mountPoint error:nil];
    
    /* Make sure we have a valid error string before using it */
    if (!errorString || [errorString length] == 0) {
      errorString = @"Mount failed - sshfs exited without providing error details";
    }
    
    NSString *improvedError = [self improveErrorMessage:errorString 
                                               hostname:hostname 
                                               username:username];
    /* improveErrorMessage returns an autoreleased string, but SFTPMountResult will retain it */
    return [SFTPMountResult failureWithError:improvedError];
  }
}

- (BOOL)unmountPath:(NSString *)path
{
  
  NSTask *umountTask = [[NSTask alloc] init];
  @try {
    [umountTask setLaunchPath:@"/usr/bin/fusermount"];
    [umountTask setArguments:@[@"-u", path]];
    [umountTask launch];
    [umountTask waitUntilExit];
    
    if ([umountTask terminationStatus] == 0) {
      [[NSFileManager defaultManager] removeItemAtPath:path error:nil];
      return YES;
    } else {
      return NO;
    }
  }
  @catch (NSException *exception) {
    return NO;
  }
  @finally {
    [umountTask release];
  }
}

@end
