/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Dock icon service (S-PLAT-705, S-PLAT-706, S-DOCK-057 to
 * S-DOCK-059): what an application shows on its own Dock tile, a count,
 * a progress bar and urgency, set over Distributed Objects under the
 * name DockIcon or over the session bus as a launcher entry.  Both paths
 * end in the same property dictionary, so the Dock applies one format. */

#ifndef GW_DOCK_ICON_H
#define GW_DOCK_ICON_H

#import <Foundation/Foundation.h>

/* The Distributed Objects name (S-PLAT-705). */
extern NSString *const GWDockIconServiceName;

/* The launcher entry property names (S-DOCK-058), used for both paths. */
extern NSString *const GWDockCountKey;           /* int64 */
extern NSString *const GWDockCountVisibleKey;    /* bool */
extern NSString *const GWDockProgressKey;        /* double */
extern NSString *const GWDockProgressVisibleKey; /* bool */
extern NSString *const GWDockUrgentKey;          /* bool */

/* What one tile shows besides its icon.  Starts with nothing shown. */
@interface GWDockIndicators : NSObject
@property (nonatomic) long long count;
@property (nonatomic) BOOL countVisible;
/* -1 is indeterminate, else 0 to 1. */
@property (nonatomic) double progress;
@property (nonatomic) BOOL progressVisible;
@property (nonatomic) BOOL urgent;

/* Applies the properties present, each checked for its type and range:
 * a count below 0 is 0, progress is clamped to -1..1 (S-DOCK-058).
 * Answers whether anything that is drawn changed. */
- (BOOL)applyProperties:(NSDictionary *)properties;
/* Clear all (S-DOCK-057).  Answers whether anything changed. */
- (BOOL)clear;
/* Whether nothing is drawn. */
@property (nonatomic, readonly) BOOL isEmpty;
/* The text of the count badge, nil when no badge is drawn. */
@property (nonatomic, readonly, copy) NSString *badgeText;
@end

/* S-DOCK-059: the count as the badge shows it, capped at "99+". */
NSString *GWDockBadgeText(long long count);

/* S-DOCK-058: the application name of a launcher entry id, with the
 * application:// prefix and the .desktop suffix stripped; nil when
 * nothing is left. */
NSString *GWLauncherEntryApplicationName(NSString *applicationID);

/* S-PLAT-705: the process at the other end of a Distributed Objects
 * connection, 0 when the transport does not tell.  A message port is
 * named after the process that made it. */
int GWPeerProcessOfConnection(NSConnection *connection);

/* The six calls (S-PLAT-705), with the selectors and types existing
 * clients such as the window manager send.  One-way, because the window
 * manager reports its progress here and must never wait for the Dock. */
@protocol GWDockIconProtocol
- (oneway void)setBadgeCount:(int64_t)count;
- (oneway void)setCountVisible:(BOOL)visible;
- (oneway void)setProgressValue:(double)value;
- (oneway void)setProgressVisible:(BOOL)visible;
- (oneway void)setUrgent:(BOOL)urgent;
- (oneway void)clearAll;
@end

@protocol GWDockIconDelegate <NSObject>
/* properties holds the keys above; an empty dictionary from clearAll
 * means clear everything.  Runs on the main thread. */
- (void)dockIconProcess:(int)pid didUpdate:(NSDictionary *)properties cleared:(BOOL)cleared;
/* The client's connection ended: what it showed must go (S-PLAT-705). */
- (void)dockIconProcessDidDisconnect:(int)pid;
@end

@interface GWDockIconService : NSObject <GWDockIconProtocol>
- (instancetype)initWithDelegate:(id<GWDockIconDelegate>)delegate;
/* Vends the service under name (GWDockIconServiceName in the
 * application), served in the modal modes too.  NO when it is taken. */
- (BOOL)registerName:(NSString *)name;
- (void)unregister;
@property (nonatomic, weak, readonly) id<GWDockIconDelegate> delegate;
@end

#endif
