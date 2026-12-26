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

/* In the order a host with several services connects (S-NET-104).  The
 * last two are no file services: a printer, and the description a host
 * gives of itself (its model), which only chooses its picture (S-NET-111). */
typedef NS_ENUM(NSInteger, GWNetworkProtocol) {
  GWNetworkProtocolSMB = 0,
  GWNetworkProtocolSFTP,
  GWNetworkProtocolWebDAVS,
  GWNetworkProtocolWebDAV,
  GWNetworkProtocolPrinting,
  GWNetworkProtocolDeviceInfo
};

/* Whether protocol shares files, so a host offering it can be opened. */
BOOL GWNetworkProtocolIsFileService(GWNetworkProtocol protocol);

/* S-NET-111: what a server is, which the picture it wears in the Network
 * window and the sidebar shows. */
typedef NS_ENUM(NSInteger, GWNetworkDeviceKind) {
  GWNetworkDeviceComputer = 0,
  GWNetworkDeviceFileServer,
  GWNetworkDevicePrinter
};

/* S-NET-111: a printer when the host prints and shares no files; a file
 * server when its model or its name says it is a storage box or a server;
 * else a computer.  Pure. */
GWNetworkDeviceKind GWNetworkDeviceKindFor(NSString *name, NSString *model, BOOL sharesFiles,
                                           BOOL prints);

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
/* What the host says it is (the mDNS device description), nil if unknown. */
@property (nonatomic, readonly, copy) NSString *model;
/* The NetBIOS workgroup or domain of the host, nil if unknown. */
@property (nonatomic, readonly, copy) NSString *workgroup;
+ (instancetype)serviceWithName:(NSString *)name
                           host:(NSString *)host
                        address:(NSString *)address
                       protocol:(GWNetworkProtocol)protocol
                           port:(NSInteger)port
                         source:(GWNetworkSource)source;
/* The same finding with a model and a workgroup. */
- (instancetype)serviceWithModel:(NSString *)model workgroup:(NSString *)workgroup;
/* S-NET-303: smb:// names the address when known, the others the host. */
- (NSString *)URLString;
@end

/* One server as the Network window shows it (S-NET-007). */
@interface GWNetworkHost : NSObject
@property (nonatomic, readonly, copy) NSString *name;
@property (nonatomic, readonly, copy) NSString *host;
@property (nonatomic, readonly, copy) NSString *address;
@property (nonatomic, readonly) GWNetworkSource sources;
/* One per file sharing protocol, in the order of GWNetworkProtocol. */
@property (nonatomic, readonly, copy) NSArray *services;
@property (nonatomic, readonly, copy) NSString *model;
@property (nonatomic, readonly, copy) NSString *workgroup;
/* Whether the host offers printing. */
@property (nonatomic, readonly) BOOL prints;
/* S-NET-111. */
- (GWNetworkDeviceKind)deviceKind;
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

/* S-NET-202, S-NET-203: an address typed into Connect to Server.  Every
 * WebDAV spelling (dav, webdav, http and their TLS forms) is kept as dav://
 * or davs://. */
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
/* The server it names, whatever the path: its host (or the name discovery
 * gave it), with the port when that is not the protocol's own. */
- (NSString *)serverName;
@end

/* The route of link; for the dialog, text is what its address field shows,
 * for a refused link, error is the reason. */
GWLinkRoute GWRouteOfLink(NSString *link, NSString **text, NSString **error);

/* What an entry of the Network folder stands for (S-NET-102). */
typedef NS_ENUM(NSInteger, GWNetworkEntryKind) {
  GWNetworkEntryNone = 0,
  GWNetworkEntryHost,
  GWNetworkEntryWorkgroup,
  GWNetworkEntryShare
};

/* S-NET-101 to S-NET-103: the folder the Network window shows.  A server
 * is a folder of its own, which holds its shares once they are listed; a
 * workgroup is a folder that holds its servers.  What each entry stands for
 * is kept here, in memory, so its picture is chosen without reading it. */
@interface GWNetworkFolder : NSObject
- (instancetype)initWithPath:(NSString *)path;
/* The folder at defaultPath that the application shows. */
+ (instancetype)sharedFolder;
@property (nonatomic, readonly, copy) NSString *path;
/* S-NET-111: the picture an entry wears, as TIFF data, which is written as
 * the entry folder's own picture (the toolkit's ".dir.tiff"), so every view
 * shows it; nil: the folder keeps the plain folder picture. */
@property (nonatomic, copy) NSData * (^pictureProvider)
    (GWNetworkEntryKind kind, GWNetworkDeviceKind device);
/* Makes the folder hold exactly one entry per host, and a folder per
 * workgroup once there are two; an unchanged entry is not rewritten
 * (S-NET-102).  YES when anything changed. */
- (BOOL)showHosts:(NSArray *)hosts;
/* S-NET-112: the shares of the server at host (an entry), each a share
 * entry inside it; a name that is an sftp:// address is the server's home
 * folder over SFTP, an entry named Home.  YES when anything changed. */
- (BOOL)showShares:(NSArray *)names ofHost:(NSString *)host;
/* The application's folder: <temporary folder>/WorkspaceNext-<uid>/Network. */
+ (NSString *)defaultPath;
/* S-NET-103: the servers, workgroups and shares the folder holds, nothing
 * else (in particular nothing inside a mounted share). */
- (BOOL)isEntry:(NSString *)path;
- (GWNetworkEntryKind)kindOfEntry:(NSString *)path;
/* S-NET-111: the device a server entry stands for (a computer for any
 * other path). */
- (GWNetworkDeviceKind)deviceKindOfEntry:(NSString *)path;
/* The server entry of a share entry, a server entry itself, nil else. */
- (NSString *)hostOfEntry:(NSString *)path;
/* The server entries directly in the folder, sorted as shown. */
- (NSArray *)hostEntries;
/* The services a server entry records, preferred first (a share's are its
 * server's); nil for anything else. */
- (NSArray *)servicesOfEntry:(NSString *)path;
/* The IPv4 address a server or share entry records, nil when unknown. */
- (NSString *)addressOfEntry:(NSString *)path;
/* The address a share entry connects to, nil for anything else. */
- (NSString *)URLOfShare:(NSString *)path;
@end

/* Posted on the main thread when the hosts of the shared folder changed. */
extern NSString *const GWNetworkHostsDidChangeNotification;

/* Runs tool without a shell, input on its standard input, ended after
 * deadline seconds.  Answers the exit status, -1 when it could not run
 * and -2 after the deadline, and its output (standard output and error). */
typedef int (^GWNetworkRunner)(NSString *tool, NSArray *arguments, NSString *input,
                               NSTimeInterval deadline, NSString **output);

typedef NS_ENUM(NSInteger, GWMountResult) {
  GWMountDone = 0,
  GWMountNeedsPassword,   /* refused without one: ask, then call again */
  GWMountNeedsShare,      /* an SMB address without a share */
  GWMountNeedsAlgorithms, /* the server offers only algorithms not allowed yet: ask
                             (S-NET-404), then call again with the proposal */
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

/* The defaults key of the algorithms allowed per server (S-NET-404): a
 * dictionary from "host:port" to a dictionary from ssh option
 * (KexAlgorithms, HostKeyAlgorithms, Ciphers, MACs) to algorithm names.
 * Removing it forgets every server. */
extern NSString *const GWApprovedAlgorithmsKey;

/* S-NET-301 to S-NET-309, S-NET-401, S-NET-402, S-NET-404. */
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
/* Where AVFS shows its tree, which holds the WebDAV servers (S-NET-309):
 * $AVFSBASE when set (the user's own, as mountavfs(1) reads it), else AVFS
 * in the application's folder. */
@property (nonatomic, copy) NSString *avfsFolder;
/* How long a mount may take to come up: 60 s (S-NET-307). */
@property (nonatomic) NSTimeInterval mountDeadline;
/* The algorithms allowed per server (S-NET-404), as GWApprovedAlgorithmsKey
 * describes; they default to the user defaults. */
@property (nonatomic, copy) NSDictionary * (^approvalReader)(void);
@property (nonatomic, copy) void (^approvalWriter)(NSDictionary *all);

/* Mounts address and answers the folder to open in mountPoint.  user and
 * password are nil on the first attempt (S-NET-401, S-NET-402); guest asks
 * an SMB server for guest access.  Blocks: call it off the main thread. */
- (GWMountResult)mount:(GWServerAddress *)address
                  user:(NSString *)user
              password:(NSString *)password
                 guest:(BOOL)guest
            mountPoint:(NSString **)mountPoint
                 error:(NSString **)message;

/* The same, for an SFTP server, with the algorithms (ssh option -> names)
 * the user allowed for this attempt added to those allowed for the server
 * before, kept for it on success when remember is set.  GWMountNeedsAlgorithms
 * answers in proposal the algorithms to ask about (all allowed for this
 * attempt and the ones the server needs next), ssh's line in message
 * (S-NET-404). */
- (GWMountResult)mount:(GWServerAddress *)address
                  user:(NSString *)user
              password:(NSString *)password
                 guest:(BOOL)guest
            algorithms:(NSDictionary *)algorithms
              remember:(BOOL)remember
              proposal:(NSDictionary **)proposal
            mountPoint:(NSString **)mountPoint
                 error:(NSString **)message;

/* S-NET-404: the algorithms allowed for the server of address, nil when
 * none; nil algorithms forget them. */
- (NSDictionary *)approvedAlgorithmsFor:(GWServerAddress *)address;
- (void)setApprovedAlgorithms:(NSDictionary *)algorithms for:(GWServerAddress *)address;
/* S-NET-404: ssh's line saying it found no algorithm in common, as
 * @{option, query (of ssh -Q), offer (the server's names), line}; nil when
 * log has none. */
+ (NSDictionary *)negotiationFailureIn:(NSString *)log;
/* algorithms with names added to option, each name once. */
+ (NSDictionary *)algorithms:(NSDictionary *)algorithms
                      adding:(NSArray *)names
                          to:(NSString *)option;
/* The question asked about algorithms for server (S-NET-404). */
+ (NSString *)questionForServer:(NSString *)server algorithms:(NSDictionary *)algorithms;

/* S-NET-204: the shares of an SMB server, nil when they cannot be listed. */
- (NSArray *)sharesOfServer:(GWServerAddress *)address;
/* S-NET-112: the same as user (nil: as guest), the password read from a
 * private file, never from the command line (S-NET-402). */
- (NSArray *)sharesOfServer:(GWServerAddress *)address
                       user:(NSString *)user
                   password:(NSString *)password;

/* S-NET-305: unmounts a share this mounter would have made. */
- (BOOL)unmountPath:(NSString *)path error:(NSString **)message;

/* The commands, for tests and for the unmount route. */
- (NSArray *)sshfsArgumentsFor:(GWServerAddress *)address
                    mountPoint:(NSString *)mountPoint
                  withPassword:(BOOL)password;
/* The same with ssh's messages written to sshLog (S-NET-503) and
 * algorithms (ssh option -> names) appended to the client's defaults
 * (S-NET-404). */
- (NSArray *)sshfsArgumentsFor:(GWServerAddress *)address
                    mountPoint:(NSString *)mountPoint
                  withPassword:(BOOL)password
                        sshLog:(NSString *)sshLog
                    algorithms:(NSDictionary *)algorithms;
/* S-NET-308: the smbnetfs configuration for user (nil or empty: the
 * guest), nil with the reason in message when a value cannot be passed. */
- (NSString *)smbnetfsConfigurationFor:(GWServerAddress *)address
                                  user:(NSString *)user
                              password:(NSString *)password
                                 error:(NSString **)message;
/* S-NET-309: the folder of a WebDAV address in the AVFS tree. */
- (NSString *)avfsPathFor:(GWServerAddress *)address;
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
