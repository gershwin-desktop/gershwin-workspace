/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The places of a browsing window (Views.md 4.2): the sidebar with its
 * sections and the path bar under the items. */

#import <AppKit/AppKit.h>
#import <GWCore/GWCore.h>

@protocol GWPathTarget <NSObject>
- (void)showFolderFromChrome:(NSString *)path;
/* (T-036) A search the sidebar lists under "Search For" (S-SRCH-001). */
- (void)showSearchFromChrome:(GWSearchSpec *)spec title:(NSString *)title;
@optional
/* A drag over the place at path, shown at rect of view, and its drop: the
 * answer of a folder window, spring-loading included (S-VIEW-373). */
- (NSDragOperation)dragFromChrome:(id<NSDraggingInfo>)info
                       overFolder:(NSString *)path
                           inView:(NSView *)view
                             rect:(NSRect)rect;
- (BOOL)dropFromChrome:(id<NSDraggingInfo>)info intoFolder:(NSString *)path;
@end

/* Posted when the mounted volumes change, so every sidebar lists them
 * again (S-VIEW-313); the desktop's volume watch posts it. */
extern NSString *const GWSidebarVolumesDidChangeNotification;
/* In its userInfo: the mount points of the volumes that went (S-VIEW-322). */
extern NSString *const GWSidebarVolumesGoneKey;

/* Posted when the eject button of a volume row is pressed; the desktop
 * ejects the volume, as for its own icons (S-VIEW-372).  The userInfo has
 * the mount point under GWSidebarEjectPathKey. */
extern NSString *const GWSidebarEjectRequestNotification;
extern NSString *const GWSidebarEjectPathKey;

/* Posted when the eject button of a server in the SHARED section is
 * pressed; the network commands unmount its shares (S-NET-114).  The
 * userInfo has the server's entry under GWSidebarEjectPathKey. */
extern NSString *const GWSidebarServerEjectRequestNotification;

/* S-NET-114: the network commands answer which mount points of shares
 * belong to a server (an entry of the Network folder); a server with any
 * gets an eject button.  Without an answer no server has any. */
void GWSidebarSetServerMountsSource(NSArray * (^mountsOfServer)(NSString *server));

/* S-NET-114: the rows of the SHARED section: the servers found, each with
 * "eject" when one of its shares is mounted, past the first few an "All..."
 * row that leads to the Network window, then the shares mounted from
 * servers not found (typed into Connect to Server), with their eject. */
NSArray *GWSidebarSharedRows(NSArray *servers, NSArray *volumes);

/* The root's name, "System Disk" in the user's language. */
NSString *GWSystemDiskTitle(void);
/* Whether path is the user's Trash folder itself. */
BOOL GWIsTrashFolder(NSString *path);

/* The picture of a place at a square size (S-VIEW-345): the system disk is
 * the theme's hard disk, the standard folders wear the theme's folder of
 * their role, everything else the picture of its item. */
NSImage *GWPlaceImage(NSString *path, CGFloat size);

/* Makes the pictures of the places a sidebar lists and draws them once, so
 * the first folder window finds them ready; asked for once the start has
 * come to rest (S-VIEW-437). */
void GWWarmPlaceImages(void);

/* The sections, top to bottom (S-VIEW-345): dictionaries with "title" and
 * "rows", each row a dictionary with "title" and either "path" (a place)
 * or "search" (a built-in search title).  Searches saved by the user carry
 * both "path" and "saved". */
NSArray *GWSidebarSections(void);

/* S-VIEW-312, S-VIEW-372: the rows of the volumes section after the system
 * disk, from GWVolume objects: those the sidebar lists, each with "eject"
 * when it can be ejected. */
NSArray *GWSidebarVolumeRows(NSArray *volumes);

@class GWVolume;

/* The mount point of the volume of volumes (GWVolume) that a user mounts and
 * that holds path, the deepest; nil when path is on no such volume. */
GWVolume *GWUserVolumeOfPath(NSString *path, NSArray *volumes);

/* Whether the row of a place stands for the folder shown: its own path, and
 * for the Network domain row also the folder Go > Network shows (S-NET-101),
 * which takes the place the old /Network had. */
BOOL GWSidebarRowShows(NSString *rowPath, NSString *shownPath);

/* Places, then domains, volumes, shared servers and searches (S-VIEW-312,
 * S-VIEW-345, S-SRCH-505, S-NET-114). */
@interface GWSidebar : NSView
@property (nonatomic, weak) id<GWPathTarget> target;
@property (nonatomic, copy) NSString *highlightedPath;
/* The rows shown, top down, without the section titles: "section" (its
 * title), "title", "path" (none for a search) and "eject" (YES or NO). */
- (NSArray *)rowDescriptions;
@end

/* Path components at their natural width, with separators (S-VIEW-314,
 * S-VIEW-346). */
@interface GWPathBar : NSView
@property (nonatomic, weak) id<GWPathTarget> target;
@property (nonatomic, copy, readonly) NSString *path;
/* The folder, and after it the one selected item, if any, which shows its
 * name and picture but leads nowhere. */
- (void)setPath:(NSString *)path selectedItem:(GWItem *)item;
/* The components left to right: "title", "path" and "frame" (NSValue), and
 * "item" (YES) for the selected item's. */
- (NSArray *)componentDescriptions;
@end
