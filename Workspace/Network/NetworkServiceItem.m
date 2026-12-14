/* NetworkServiceItem.m
 *  
 * Author: Simon Peter
 * Date: January 2026
 *
 */

#import "NetworkServiceItem.h"
#ifndef _WIN32
#import <sys/socket.h>
#import <netinet/in.h>
#import <arpa/inet.h>
#endif

@implementation NetworkServiceItem

@synthesize name;
@synthesize type;
@synthesize domain;
@synthesize hostName;
@synthesize port;
@synthesize addresses;
@synthesize netService;
@synthesize resolved;

+ (instancetype)itemWithNetService:(NSNetService *)service
{
  return [[[self alloc] initWithNetService:service] autorelease];
}

- (instancetype)initWithNetService:(NSNetService *)service
{
  self = [super init];
  if (self) {
    self.netService = service;
    self.name = [service name];
    self.type = [service type];
    self.domain = [service domain];
    self.hostName = [service hostName];
    self.port = [service port];
    self.addresses = [service addresses];
    self.resolved = ([service hostName] != nil && [[service hostName] length] > 0);
    manualUsername = nil;
    manualRemotePath = nil;
  }
  return self;
}

- (void)dealloc
{
  [name release];
  [type release];
  [domain release];
  [hostName release];
  [addresses release];
  [netService release];
  [manualUsername release];
  [manualRemotePath release];
  [super dealloc];
}

- (id)copyWithZone:(NSZone *)zone
{
  NetworkServiceItem *copy = [[NetworkServiceItem allocWithZone:zone] init];
  copy.name = self.name;
  copy.type = self.type;
  copy.domain = self.domain;
  copy.hostName = self.hostName;
  copy.port = self.port;
  copy.addresses = [[self.addresses copy] autorelease];
  copy.netService = self.netService;
  copy.resolved = self.resolved;
  [copy setUsername:manualUsername];
  [copy setRemotePath:manualRemotePath];
  return copy;
}

- (NSString *)displayName
{
  NSString *base = name ? name : @"Unknown Service";
  if ([self isSFTPService]) {
    return [base stringByAppendingString:@" (sftp)"];
  } else if ([self isAFPService]) {
    return [base stringByAppendingString:@" (afp)"];
  } else if ([self isSMBService]) {
    return [base stringByAppendingString:@" (smb)"];
  } else if ([self isWebDAVService]) {
    if ([self isSecureWebDAV]) {
      return [base stringByAppendingString:@" (webdavs)"];
    }
    return [base stringByAppendingString:@" (webdav)"];
  }
  return base;
}

- (NSString *)identifier
{
  return [NSString stringWithFormat:@"%@.%@.%@", name, type, domain];
}

- (BOOL)isLocalMachine
{
  /* Check hostName for well-known loopback / localhost patterns */
  if (hostName) {
    if ([hostName isEqualToString:@"localhost"] ||
        [hostName isEqualToString:@"localhost.localdomain"] ||
        [hostName isEqualToString:@"127.0.0.1"] ||
        [hostName isEqualToString:@"::1"]) {
      return YES;
    }
  }

  /* Check every address for 127.x.x.x (IPv4 loopback) or ::1 (IPv6 loopback) */
#ifndef _WIN32
  for (NSData *addrData in addresses) {
    const struct sockaddr *addr = (const struct sockaddr *)[addrData bytes];
    if (addr->sa_family == AF_INET) {
      const struct sockaddr_in *addr4 = (const struct sockaddr_in *)addr;
      if ((ntohl(addr4->sin_addr.s_addr) & 0xFF000000) == 0x7F000000) {
        return YES;
      }
    } else if (addr->sa_family == AF_INET6) {
      const struct sockaddr_in6 *addr6 = (const struct sockaddr_in6 *)addr;
      if (IN6_IS_ADDR_LOOPBACK(&addr6->sin6_addr)) {
        return YES;
      }
    }
  }
#endif /* !_WIN32 */

  return NO;
}

- (BOOL)isSFTPService
{
  return [type hasPrefix:@"_sftp-ssh."];
}

- (BOOL)isAFPService
{
  return [type hasPrefix:@"_afpovertcp."];
}

- (BOOL)isSMBService
{
  return [type hasPrefix:@"_smb."];
}

- (BOOL)isWebDAVService
{
  return [type hasPrefix:@"_webdav."] || [type hasPrefix:@"_webdavs."];
}

- (BOOL)isSecureWebDAV
{
  return [type hasPrefix:@"_webdavs."];
}

- (NSString *)iconName
{
  /* Use the common Network icon for all network services */
  return @"Network";
}

- (NSString *)TXTRecordValueForKey:(NSString *)key
{
  NSData *txtData = [netService TXTRecordData];
  NSData *value;
  NSString *string;

  if ([txtData length] == 0) {
    return nil;
  }
  value = [[NSNetService dictionaryFromTXTRecordData:txtData] objectForKey:key];
  if ([value length] == 0) {
    return nil;
  }
  string = [[[NSString alloc] initWithData:value encoding:NSUTF8StringEncoding] autorelease];
  return [string length] ? string : nil;
}

- (NSString *)remotePath
{
  if (manualRemotePath) {
    return manualRemotePath;
  }
  return [self TXTRecordValueForKey:@"path"];
}

- (NSString *)username
{
  /* 'u' is the key SSH/SFTP services commonly announce the user under. */
  if (manualUsername) {
    return manualUsername;
  }
  return [self TXTRecordValueForKey:@"u"];
}

- (NSString *)description
{
  return [NSString stringWithFormat:@"<NetworkServiceItem: %@ (%@) at %@:%d>", 
          name, type, hostName, port];
}

- (void)setUsername:(NSString *)user
{
  if (manualUsername != user) {
    [manualUsername release];
    manualUsername = [user copy];
  }
}

- (void)setRemotePath:(NSString *)path
{
  if (manualRemotePath != path) {
    [manualRemotePath release];
    manualRemotePath = [path copy];
  }
}

- (BOOL)isEqual:(id)object
{
  if (![object isKindOfClass:[NetworkServiceItem class]]) {
    return NO;
  }
  NetworkServiceItem *other = (NetworkServiceItem *)object;
  return [[self identifier] isEqual:[other identifier]];
}

- (NSUInteger)hash
{
  return [[self identifier] hash];
}

@end

NSArray *
NetworkUniqueDisplayNames(NSArray *displayNames)
{
  static NSSet *protocolSuffixes = nil;
  NSCountedSet *seen = [NSCountedSet set];
  NSMutableArray *names = [NSMutableArray arrayWithCapacity: [displayNames count]];

  if (protocolSuffixes == nil) {
    protocolSuffixes = [[NSSet alloc] initWithObjects: @" (sftp)", @" (afp)", @" (smb)", nil];
  }

  for (NSString *baseName in displayNames) {
    NSUInteger count;
    NSRange suffixRange;

    [seen addObject: baseName];
    count = [seen countForObject: baseName];

    if (count == 1) {
      [names addObject: baseName];
      continue;
    }

    suffixRange = [baseName rangeOfString: @" (" options: NSBackwardsSearch];

    if ((suffixRange.location != NSNotFound)
        && [protocolSuffixes containsObject: [baseName substringFromIndex: suffixRange.location]]) {
      [names addObject: [NSString stringWithFormat: @"%@-%lu%@",
                                  [baseName substringToIndex: suffixRange.location],
                                  (unsigned long)count,
                                  [baseName substringFromIndex: suffixRange.location]]];
    } else {
      [names addObject: [NSString stringWithFormat: @"%@-%lu", baseName, (unsigned long)count]];
    }
  }

  return names;
}
