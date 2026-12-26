/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* What other processes ask of the application (S-PLAT-701 to S-PLAT-707):
 * the freedesktop FileManager1 bus service, the launcher entry signals and
 * the Distributed Objects registrations, all served from the run loop.
 * Window work is left to a delegate on the main thread. */

#ifndef GW_SERVICES_H
#define GW_SERVICES_H

#import <Foundation/Foundation.h>

/* S-PLAT-701: the path a FileManager1 URI names, or nil.  Takes
 * file:///path, file://host/path with host localhost or hostName,
 * file:/path and a bare absolute path.  Percent escapes are decoded to
 * bytes, read as UTF-8 first and then in the default C encoding. */
NSString *GWPathFromFileURI(NSString *uri, NSString *hostName);

/* S-SHELL-160: the paths a selected text names, one a line, each once:
 * an absolute path, one from the home folder ("~") or a file URL as
 * GWPathFromFileURI takes it, without the blanks around it. */
NSArray *GWPathsFromServiceText(NSString *text, NSString *hostName);

/* S-PLAT-701: parent folder -> items in it, in the order given. */
NSDictionary *GWItemsByParent(NSArray *paths);

/* The decisions of the three FileManager1 methods, made on the main
 * thread after the reply has gone out. */
@protocol GWFileManagerDelegate <NSObject>
/* Existing directories only. */
- (void)showFolders:(NSArray *)paths;
/* Existing items, grouped by parent folder. */
- (void)showItems:(NSDictionary *)itemsByParent;
/* Existing items. */
- (void)showItemProperties:(NSArray *)paths;
@optional
/* S-PLAT-706: a launcher entry update for application://name.desktop,
 * with the properties it carried (count, count-visible, progress,
 * progress-visible, urgent). */
- (void)launcherEntry:(NSString *)applicationURI didUpdate:(NSDictionary *)properties;
@end

/* The method names, object path and interface other applications depend
 * on. */
extern NSString *const GWFileManagerBusName;
extern NSString *const GWFileManagerObjectPath;
extern NSString *const GWLauncherEntryInterface;

/* S-PLAT-701 to S-PLAT-703, S-PLAT-706: one session bus connection. */
@interface GWFileManagerService : NSObject
- (instancetype)initWithDelegate:(id<GWFileManagerDelegate>)delegate;
/* Connects to the session bus at address (nil: the session's own),
 * claims the name and serves it from the current run loop.  NO without a
 * bus or the bus library. */
- (BOOL)registerAtAddress:(NSString *)address;
- (void)unregister;
@property (nonatomic, weak, readonly) id<GWFileManagerDelegate> delegate;
/* The answer of a call: the paths a URI list names that exist (and are
 * directories when asked), as the service hands them to the delegate. */
+ (NSArray *)existingPathsForURIs:(NSArray *)uris directoriesOnly:(BOOL)directoriesOnly;
@end

/* S-PLAT-704, S-PLAT-705, S-PLAT-707: Distributed Objects names. */
@interface GWServices : NSObject
/* Vends object under name, served in the default, modal and event
 * tracking modes so it answers while a panel is up.  nil when the name is
 * taken. */
+ (NSConnection *)vendObject:(id)object name:(NSString *)name;
/* Vends the test protocol object only when arguments hold "-d". */
+ (NSConnection *)vendTestObject:(id)object name:(NSString *)name arguments:(NSArray *)arguments;
@end

#endif
