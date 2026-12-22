/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The network: servers found on the local network and how the sources are
 * merged, the Network folder, server addresses, and mounting shares
 * (Documentation/rewrite/specs/Network.md part 1).  Everything here but the
 * browser's thread is pure or runs its tools through an injectable runner,
 * so tests never touch the network or mount anything. */

#ifndef GW_NETWORK_H
#define GW_NETWORK_H

#import <Foundation/Foundation.h>

#import "GWVolumes.h"

/* In the order a host with several services connects (S-NET-104). */
typedef NS_ENUM(NSInteger, GWNetworkProtocol) {
  GWNetworkProtocolSMB = 0,
  GWNetworkProtocolSFTP,
  GWNetworkProtocolWebDAVS,
  GWNetworkProtocolWebDAV
};

typedef NS_OPTIONS(NSUInteger, GWNetworkSource) {
  GWNetworkSourceMDNS = 1 << 0,
  GWNetworkSourceWSDiscovery = 1 << 1,
  GWNetworkSourceNetBIOS = 1 << 2,
  GWNetworkSourceCache = 1 << 3,
  GWNetworkSourceSMBRound = GWNetworkSourceWSDiscovery | GWNetworkSourceNetBIOS
};

/* The URL scheme of a protocol: "smb", "sftp", "davs", "dav". */
NSString *GWNetworkSchemeOfProtocol(GWNetworkProtocol protocol);

/* S-NET-007: the name two findings are compared by: lower case, without a
 * trailing dot and a ".local" suffix. */
NSString *GWNetworkHostKey(NSString *name);

/* One service of one host, as a source found it. */
@interface GWNetworkService : NSObject <NSCopying>
@property (nonatomic, readonly, copy) NSString *name;    /* as the source named the host */
@property (nonatomic, readonly, copy) NSString *host;    /* a DNS name, nil when unknown */
@property (nonatomic, readonly, copy) NSString *address; /* IPv4, nil when unknown */
@property (nonatomic, readonly) GWNetworkProtocol protocol;
@property (nonatomic, readonly) NSInteger port; /* 0: the protocol's default */
@property (nonatomic, readonly) GWNetworkSource source;
+ (instancetype)serviceWithName:(NSString *)name
                           host:(NSString *)host
                        address:(NSString *)address
                       protocol:(GWNetworkProtocol)protocol
                           port:(NSInteger)port
                         source:(GWNetworkSource)source;
/* S-NET-303: smb:// names the address when known, the others the host. */
- (NSString *)URLString;
@end

/* One server as the Network window shows it (S-NET-007). */
@interface GWNetworkHost : NSObject
@property (nonatomic, readonly, copy) NSString *name;
@property (nonatomic, readonly, copy) NSString *host;
@property (nonatomic, readonly, copy) NSString *address;
@property (nonatomic, readonly) GWNetworkSource sources;
/* One per protocol, in the order of GWNetworkProtocol. */
@property (nonatomic, readonly, copy) NSArray *services;
- (GWNetworkService *)preferredService;
@end

/* S-NET-007 to S-NET-009: the merge of all sources.  Pure. */
@interface GWNetworkHostList : NSObject
- (instancetype)initWithLocalAddresses:(NSArray *)addresses localName:(NSString *)name;
/* YES when the list changed.  The local machine is dropped (S-NET-008). */
- (BOOL)addService:(GWNetworkService *)service;
- (BOOL)removeService:(GWNetworkService *)service;
/* What one source finds now replaces what it found before. */
- (BOOL)replaceServicesOfSource:(GWNetworkSource)source with:(NSArray *)services;
/* Sorted by name, case ignored. */
- (NSArray *)hosts;
@end

/* S-NET-005: when SMB rounds run.  Pure; times are seconds of any clock. */
@interface GWSMBRoundPlanner : NSObject
@property (nonatomic) NSTimeInterval minimumSpacing; /* 45 */
@property (nonatomic) NSTimeInterval period;         /* 300 */
/* A request at now: the time the round should start, or a negative number
 * when one is already pending (coalesced). */
- (NSTimeInterval)requestAt:(NSTimeInterval)now;
/* The round that was planned starts now. */
- (void)roundStartedAt:(NSTimeInterval)now;
/* The periodic round after the last one. */
- (NSTimeInterval)nextPeriodicRound;
@property (nonatomic, readonly) BOOL pending;
@end

/* S-NET-206: what the application does with a link another program hands
 * it.  Only sftp links are its own; a link that cannot be used is refused
 * and never handed on, so a refused link cannot come back to the
 * application through the URL opener. */
typedef NS_ENUM(NSInteger, GWLinkRoute) {
  GWLinkRouteElsewhere,
  GWLinkRouteConnectDialog,
  GWLinkRouteRefused
};

/* S-NET-202, S-NET-203: an address typed into Connect to Server. */
@interface GWServerAddress : NSObject
+ (instancetype)addressWithString:(NSString *)text error:(NSString **)error;
+ (instancetype)addressWithService:(GWNetworkService *)service;
@property (nonatomic, readonly) GWNetworkProtocol protocol;
@property (nonatomic, readonly, copy) NSString *user; /* nil when not given */
@property (nonatomic, readonly, copy) NSString *host;
/* Where to connect when it differs from host (S-NET-303). */
@property (nonatomic, readonly, copy) NSString *address;
@property (nonatomic, readonly) NSInteger port;
@property (nonatomic, readonly, copy) NSString *path; /* "" or "/share/folder" */
/* The first path component: the SMB share. */
- (NSString *)share;
- (instancetype)addressWithShare:(NSString *)share;
- (instancetype)addressWithUser:(NSString *)user;
/* The same server under the name discovery gave it, reached at ipv4. */
- (instancetype)addressNamed:(NSString *)name reachedAt:(NSString *)ipv4;
/* As kept with the recent servers. */
- (NSString *)URLString;
/* What the user calls it: the share or folder, else the host. */
- (NSString *)displayName;
@end

/* The route of link; for the dialog, text is what its address field shows,
 * for a refused link, error is the reason. */
GWLinkRoute GWRouteOfLink(NSString *link, NSString **text, NSString **error);

/* S-NET-101 to S-NET-103: the folder the Network window shows. */
@interface GWNetworkFolder : NSObject
- (instancetype)initWithPath:(NSString *)path;
@property (nonatomic, readonly, copy) NSString *path;
/* Makes the folder hold exactly one entry per host; an unchanged entry is
 * not rewritten (S-NET-102).  YES when anything changed. */
- (BOOL)showHosts:(NSArray *)hosts;
/* The application's folder: <temporary folder>/WorkspaceNext-<uid>/Network. */
+ (NSString *)defaultPath;
/* S-NET-103: only direct children of the folder are entries. */
- (BOOL)isEntry:(NSString *)path;
/* The services an entry records, preferred first; nil for anything else. */
- (NSArray *)servicesOfEntry:(NSString *)path;
/* The IPv4 address an entry records, nil when unknown. */
- (NSString *)addressOfEntry:(NSString *)path;
@end

/* Runs tool without a shell, input on its standard input, ended after
 * deadline seconds.  Answers the exit status, -1 when it could not run
 * and -2 after the deadline, and its output (standard output and error). */
typedef int (^GWNetworkRunner)(NSString *tool, NSArray *arguments, NSString *input,
                               NSTimeInterval deadline, NSString **output);

typedef NS_ENUM(NSInteger, GWMountResult) {
  GWMountDone = 0,
  GWMountNeedsPassword, /* refused without one: ask, then call again */
  GWMountNeedsShare,    /* an SMB address without a share */
  GWMountFailed
};

/* A tool that keeps running while it serves a mount, as smbnetfs does in
 * the foreground: the process is the mount (S-NET-308).  NSTask is one. */
@protocol GWNetworkProcess <NSObject>
- (BOOL)isRunning;
- (void)terminate;
- (void)waitUntilExit;
@end

/* Starts tool without a shell, environment its whole environment, its
 * output (standard output and error) in outputFile.  Answers the process,
 * nil when it could not start. */
typedef id<GWNetworkProcess> (^GWNetworkStarter)(NSString *tool, NSArray *arguments,
                                                 NSDictionary *environment, NSString *outputFile);

/* S-NET-301 to S-NET-308, S-NET-401, S-NET-402. */
@interface GWNetworkMounter : NSObject
- (instancetype)initWithSystem:(GWSystem)system;
@property (nonatomic, copy) GWNetworkRunner runner;
@property (nonatomic, copy) GWNetworkStarter starter;
/* Defaults to the system's own directories. */
@property (nonatomic, copy) NSString * (^toolLocator)(NSString *name);
@property (nonatomic, copy) NSArray * (^tableReader)(void);
/* Whether a mount is up at path: its device differs from its parent's. */
@property (nonatomic, copy) BOOL (^mountProbe)(NSString *path);
/* Where mounts go (S-NET-302). */
@property (nonatomic, copy) NSString *mountFolder;
/* Where the private smbnetfs configuration of each mount goes, a folder
 * named as its mount folder (S-NET-308). */
@property (nonatomic, copy) NSString *configurationFolder;
/* The application's known hosts file (S-NET-401). */
@property (nonatomic, copy) NSString *knownHostsFile;
/* How long a mount may take to come up: 60 s (S-NET-307). */
@property (nonatomic) NSTimeInterval mountDeadline;

/* Mounts address and answers the folder to open in mountPoint.  user and
 * password are nil on the first attempt (S-NET-401, S-NET-402); guest asks
 * an SMB server for guest access.  Blocks: call it off the main thread. */
- (GWMountResult)mount:(GWServerAddress *)address
                  user:(NSString *)user
              password:(NSString *)password
                 guest:(BOOL)guest
            mountPoint:(NSString **)mountPoint
                 error:(NSString **)message;

/* S-NET-204: the shares of an SMB server, nil when they cannot be listed. */
- (NSArray *)sharesOfServer:(GWServerAddress *)address;

/* S-NET-305: unmounts a share this mounter would have made. */
- (BOOL)unmountPath:(NSString *)path error:(NSString **)message;

/* The commands, for tests and for the unmount route. */
- (NSArray *)sshfsArgumentsFor:(GWServerAddress *)address
                    mountPoint:(NSString *)mountPoint
                  withPassword:(BOOL)password;
/* S-NET-308: the smbnetfs configuration for user (nil or empty: the
 * guest), nil with the reason in message when a value cannot be passed. */
- (NSString *)smbnetfsConfigurationFor:(GWServerAddress *)address
                                  user:(NSString *)user
                              password:(NSString *)password
                                 error:(NSString **)message;
/* S-NET-304: the mount table entry of an sshfs mount of address. */
- (GWMountEntry *)existingMountOf:(GWServerAddress *)address;
/* S-NET-302: a free folder for address under mountFolder (not made). */
- (NSString *)mountPointFor:(GWServerAddress *)address;
@end

/* S-NET-001 to S-NET-006: discovery on its own thread.  The handler gets
 * the merged hosts on the main thread, also while a modal panel runs. */
@interface GWNetworkBrowser : NSObject
- (instancetype)initWithHandler:(void (^)(NSArray *hosts))handler;
/* Where the hosts of the last session are kept (S-NET-002). */
@property (nonatomic, copy) NSString *cachePath;
- (void)startAfterDelay:(NSTimeInterval)delay;
- (void)stop;
/* S-NET-004: whether the base library has an mDNS backend and its daemon
 * is listening now. */
+ (BOOL)mDNSAvailable;
@end

#endif
