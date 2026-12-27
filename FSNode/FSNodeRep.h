/* FSNodeRep.h
 *  
 * Copyright (C) 2004-2024 Free Software Foundation, Inc.
 *
 * Authors: Enrico Sersale
 *          Riccardo Mottola
 * Date: March 2004
 *
 * This file is part of the GNUstep FSNode framework
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 * 
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 * 
 * You should have received a copy of the GNU General Public License
 * along with this program; if not, write to the Free Software
 * Foundation, Inc., 31 Milk Street #960789 Boston, MA 02196 USA.
 */

#ifndef FSNODE_REP_H
#define FSNODE_REP_H

#import <Foundation/Foundation.h>
/* Icons and cell positions are AppKit types. */
#import <AppKit/AppKit.h>
#import "FSNode.h"
#import "FSNBoundedCache.h"

/* User defaults keys for the info shown under icons. */
extern NSString * const FSNInfoTypeDefaultsKey;
extern NSString * const FSNExtendedInfoTypeDefaultsKey;
extern NSString * const FSNLabelTextSizeDefaultsKey;
/* Whether a name under an icon too wide for one line goes on two (YES when
 * unset); a Workspace preference, see -[FSNIconsView setWrapsLabels:]. */
extern NSString *const FSNWrapsIconLabelsDefaultsKey;

/* Posted by the application when the name its volume naming gives a disk
 * has changed (the disk was renamed); the object is the mount point. */
extern NSString *const FSNVolumeNameDidChangeNotification;

/* Posted, possibly on another thread, when an application bundle's icon
 * is about to be shown; the object is the bundle's path. Workspace then
 * makes sure the application list knows it. */
extern NSString *const FSNApplicationShownNotification;

typedef enum FSNInfoType {   
  FSNInfoNameType = 0,
  FSNInfoKindType = 1,
  FSNInfoDateType = 2,
  FSNInfoSizeType = 3,
  FSNInfoOwnerType = 4,
  FSNInfoParentType = 5,
  FSNInfoExtendedType = 6,
  FSNInfoDescriptionType = 7
} FSNInfoType;

typedef enum FSNSelectionMask {
  NSSingleSelectionMask = 0,
  FSNMultipleSelectionMask = 1,
  FSNCreatingSelectionMask = 2
} FSNSelectionMask;

@class NSImage;
@class NSColor;
@class NSBezierPath;
@class NSFont;
@class FSNDirEntry;
@class GWThumbnailStore;

@protocol FSNodeRep

- (void)setNode:(FSNode *)anode;

- (void)setNode:(FSNode *)anode
   nodeInfoType:(FSNInfoType)type
   extendedType:(NSString *)exttype;

- (FSNode *)node;

- (void)showSelection:(NSArray *)selnodes;

- (BOOL)isShowingSelection;

- (NSArray *)selection;

- (void)setFont:(NSFont *)fontObj;

- (NSFont *)labelFont;

- (void)setLabelTextColor:(NSColor *)acolor;

- (void)setIconSize:(int)isize;

- (int)iconSize;

- (void)setIconPosition:(NSCellImagePosition)ipos;

- (NSCellImagePosition)iconPosition;

- (NSRect)labelRect;

- (void)setNodeInfoShowType:(FSNInfoType)type;

- (BOOL)setExtendedShowType:(NSString *)type;

- (FSNInfoType)nodeInfoShowType;

- (NSString *)shownInfo;

- (void)setNameEdited:(BOOL)value;

- (void)setLeaf:(BOOL)flag;

- (BOOL)isLeaf;

- (void)select;

- (void)unselect;

- (BOOL)isSelected;

- (void)setOpened:(BOOL)value;

- (BOOL)isOpened;

- (void)setLocked:(BOOL)value;

- (BOOL)isLocked;

- (void)checkLocked;

- (void)setGridIndex:(NSUInteger)index;

- (NSUInteger)gridIndex;

- (int)compareAccordingToName:(id)aObject;

- (int)compareAccordingToKind:(id)aObject;

- (int)compareAccordingToDate:(id)aObject;

- (int)compareAccordingToSize:(id)aObject;

- (int)compareAccordingToOwner:(id)aObject;

- (int)compareAccordingToGroup:(id)aObject;

- (int)compareAccordingToIndex:(id)aObject;

@end


@protocol FSNodeRepContainer

- (void)showContentsOfNode:(FSNode *)anode;
- (NSDictionary *)readNodeInfo;
- (NSMutableDictionary *)updateNodeInfo:(BOOL)ondisk;
- (void)reloadContents;
- (void)reloadFromNode:(FSNode *)anode;
- (FSNode *)baseNode;
- (FSNode *)shownNode;
- (BOOL)isShowingNode:(FSNode *)anode;
- (BOOL)isShowingPath:(NSString *)path;
- (void)sortTypeChangedAtPath:(NSString *)path;
- (void)nodeContentsWillChange:(NSDictionary *)info;
- (void)nodeContentsDidChange:(NSDictionary *)info;
- (void)watchedPathChanged:(NSDictionary *)info;
- (void)setShowType:(FSNInfoType)type;
- (void)setExtendedShowType:(NSString *)type;
- (FSNInfoType)showType;
- (id)repOfSubnode:(FSNode *)anode;
- (id)repOfSubnodePath:(NSString *)apath;
- (id)addRepForSubnode:(FSNode *)anode;
- (void)removeRepOfSubnode:(FSNode *)anode;
- (void)removeRepOfSubnodePath:(NSString *)apath;
- (void)unloadFromNode:(FSNode *)anode;
- (void)unselectOtherReps:(id)arep;
- (void)selectReps:(NSArray *)reps;
- (void)selectRepsOfSubnodes:(NSArray *)nodes;
- (void)selectRepsOfPaths:(NSArray *)paths;
- (void)selectAll;
- (NSArray *)reps;
- (NSArray *)selectedReps;
- (NSArray *)selectedNodes;
- (NSArray *)selectedPaths;
- (void)selectionDidChange;
- (void)checkLockedReps;
- (void)openSelectionInNewViewer:(BOOL)newv;
- (void)setLastShownNode:(FSNode *)anode;
- (BOOL)needsDndProxy;
- (BOOL)involvedByFileOperation:(NSDictionary *)opinfo;
- (BOOL)validatePasteOfFilenames:(NSArray *)names
                       wasCut:(BOOL)cut;
- (void)stopRepNameEditing;

@optional

/* What only some containers can do: callers ask respondsToSelector:. */
- (BOOL)isSingleNode;
- (void)setIconSize:(int)size;
- (int)iconSize;
- (void)setLabelTextSize:(int)size;
- (int)labelTextSize;
- (void)setIconPosition:(int)pos;
- (int)iconPosition;
- (void)updateIcons;
- (id)addRepForSubnodePath:(NSString *)apath;
- (void)removeRep:(id)arep;
- (void)removeUndepositedRep:(id)arep;
- (void)repSelected:(id)arep;
- (void)scrollSelectionToVisible;
- (void)setSelectionMask:(FSNSelectionMask)mask;
- (FSNSelectionMask)selectionMask;
- (void)restoreLastSelection;
- (void)setNameEditorForRep:(id)arep;
- (BOOL)canStartRepNameEditing;
- (void)setFocusedRep:(id)arep;
- (void)setBackgroundColor:(NSColor *)acolor;
- (NSColor *)backgroundColor;
- (void)setTextColor:(NSColor *)acolor;
- (NSColor *)textColor;
- (NSColor *)disabledTextColor;

/* YES while a container keeps its selection but another window has the focus:
 * the icons then draw it grey. Containers that do not say are never inactive. */
- (BOOL)drawsSelectionInactive;

@end


@protocol DesktopApplication

- (void)selectionChanged:(NSArray *)newsel;

- (void)openSelectionInNewViewer:(BOOL)newv;

- (void)openSelectionWithApp:(id)sender;

- (BOOL)openFile:(NSString *)fullPath;

- (void)newViewerAtPath:(NSString *)path;

- (void)performFileOperation:(NSDictionary *)opinfo;

- (BOOL)filenamesWasCutted;

- (void)setFilenamesCutted:(BOOL)value;

- (void)performFileOperation:(NSString *)operation
		                  source:(NSString *)source
		             destination:(NSString *)destination
		                   files:(NSArray *)files;

- (void)concludeRemoteFilesDragOperation:(NSData *)opinfo
                             atLocalPath:(NSString *)localdest;

- (void)addWatcherForPath:(NSString *)path;

- (void)removeWatcherForPath:(NSString *)path;

- (void)connectDDBd;

- (NSString *)ddbdGetAnnotationsForPath:(NSString *)path;

- (NSString *)trashPath;

/* Whether the disk mounted at "path" can be given a new name: its file
 * system type has a labeling program installed on this system. */
- (BOOL)canRenameVolumeAtPath:(NSString *)path;

/* Gives the disk mounted at "path" the file system label "name"; on
 * failure "message" says why, in words for the user. */
- (BOOL)renameVolumeAtPath:(NSString *)path toName:(NSString *)name error:(NSString **)message;

- (oneway void)terminateApplication;

- (BOOL)terminating;

@end


@protocol FSNViewer

- (void)setSelectableNodesRange:(NSRange)range;

- (void)multipleNodeViewDidSelectSubNode:(FSNode *)node;

@end


@protocol FSNViewerManager

- (void)viewer:(id)aviewer didShowNode:(FSNode *)node;

- (void)openSelectionInViewer:(id)viewer
                   closeSender:(BOOL)close;
                   
@end


/* Generic, application-injected hook letting external bundles decorate the
 * icon/label of a node (e.g. a git-repo badge) without FSNode knowing
 * anything about the particular extension.  Mirrors the metadataProvider /
 * iconPositionStore injection pattern already used by FSNodeRep. */
@protocol FSNodeRepDecorationDelegate <NSObject>

/* Return a small overlay image (e.g. 16x16) to draw on the node's icon, or
 * nil for no badge.  Called from -setNode: and -updateIcons. */
- (NSImage *)badgeImageForNode:(FSNode *)node;

/* Return the number to show on a red count badge for this node (e.g. the count
 * of changed / unpushed files in a git repository), or 0 for none.  Called only
 * for icons rendered at 48px or larger. */
- (NSInteger)badgeCountForNode:(FSNode *)node;

@optional

/* Tells the delegate that an icon for `node` is now on screen (or has been
 * assigned to this node) so it can begin watching that node's backing
 * repository for external changes.  Called from FSNIcon's init/setNode. */
- (void)startWatchingNode:(FSNode *)node;

/* Tells the delegate that an icon for `node` is going away (reused for another
 * node, or deallocated) so it can stop watching.  Called from FSNIcon's
 * setNode/dealloc. */
- (void)stopWatchingNode:(FSNode *)node;

@end

/* Names disks by their file system label. FSNode cannot read labels
 * itself: that takes the mount table and the system's device directories,
 * which the application knows about, so the application supplies them. */
@protocol FSNVolumeNaming <NSObject>

/* The label of the file system mounted at "path"; nil when nothing is
 * mounted there or the file system has no label. Called for every path
 * whose name is shown, possibly off the main thread, so it must be cheap
 * and thread-safe. */
- (NSString *)nameOfVolumeAtPath:(NSString *)path;

/* The type of the file system mounted at "path" as the mount table names
 * it ("ext4", "vfat"); nil when nothing is mounted there. */
- (NSString *)fileSystemTypeOfVolumeAtPath:(NSString *)path;

@end

/* How many entries the icon caches keep (types, applications and custom
 * icons; thumbnails per file).  Every image kept there holds a hidden X
 * window once it has been drawn, so the caches must stay bounded; an icon
 * dropped from them is read again from the thumbnail store or the theme. */
enum
{
  FSNIconCacheCapacity = 128,
  FSNThumbnailCacheCapacity = 64,
  /* Pictures shown for image files, per file and size. */
  FSNPreviewCacheCapacity = 512
};

@interface FSNodeRep : NSObject 
{
  NSArray *extInfoModules;
  
  FSNInfoType defSortOrder;
  BOOL hideSysFiles;

  NSMutableArray *lockedPaths;
  NSArray *hiddenPaths;
  NSMutableSet *reservedNames;
  NSMutableSet *volumes;
  NSMutableSet *diskImageVolumes;  /* Tracks which volumes are disk images (DMG/ISO) */
  NSString *rootPath;
    
  FSNBoundedCache *iconsCache;
  FSNBoundedCache *tumbsCache;
  BOOL usesThumbnails;  

  NSImage *multipleSelIcon;
  NSImage *openFolderIcon;
  NSImage *hardDiskIcon;
  NSImage *openHardDiskIcon;
  NSImage *trashIcon;
  NSImage *trashFullIcon;
  
  float labelWFactor;

  NSFileManager *fm;

  id _metadataProvider;   /* id <FSNMetadataProvider>, set by the application */
  id _iconPositionStore;  /* id <FSNIconPositionStore>, set by the application */
  id _decorationDelegate; /* id <FSNodeRepDecorationDelegate>, set by the application */
  id _volumeNaming;       /* id <FSNVolumeNaming>, set by the application */
  NSString *_trashPath;   /* set by the application */
}

+ (FSNodeRep *)sharedInstance;

/* Metadata files of other systems that are never shown to the user. */
+ (BOOL)isInternalMetadataName:(NSString *)name;

/* YES when a change names files and they are all such metadata, as when a
 * folder's .DS_Store is saved: nothing the user sees has changed. */
+ (BOOL)namesAreAllInternalMetadata:(NSArray *)names;

/* Finder-metadata provider (label colour, invisibility, custom icon, icon
 * position).  Injected by the application; nil in a plain FSNode client. */
- (void)setMetadataProvider:(id)provider;
- (id)metadataProvider;

/* Finder flags answered by the metadata provider; NO without one. */
- (BOOL)isExtensionHiddenForPath:(NSString *)path;
- (BOOL)isNameLockedForPath:(NSString *)path;

/* Icon-position store (persists dragged/cleaned-up positions).  Injected by
 * the application; nil in a plain FSNode client (positions not persisted). */
- (void)setIconPositionStore:(id)store;
- (id)iconPositionStore;

/* Decoration delegate (badge overlay for nodes).  Injected by the
 * application; nil in a plain FSNode client. */
- (void)setDecorationDelegate:(id<FSNodeRepDecorationDelegate>)delegate;
- (id<FSNodeRepDecorationDelegate>)decorationDelegate;

/* Volume naming (disk names from file system labels). Injected by the
 * application; without one, disks go by their mount point's name. */
- (void)setVolumeNaming:(id<FSNVolumeNaming>)naming;
- (NSString *)nameOfVolumeAtPath:(NSString *)path;
- (NSString *)fileSystemTypeOfVolumeAtPath:(NSString *)path;

/* The user's Trash, so that views can show it as the Trash rather than as
 * the hidden folder it is. Set by the application. */
- (void)setTrashPath:(NSString *)path;
- (BOOL)isTrashPath:(NSString *)path;

- (NSArray *)directoryContentsAtPath:(NSString *)path;

/* One readdir(3) pass returning FSNDirEntry objects (name + d_type kind),
 * filtered exactly like -directoryContentsAtPath:.  Lets viewers lay out
 * lazy-loaded cells without a stat() per entry. */
- (NSArray *)directorySnapshotAtPath:(NSString *)path;

- (int)labelMargin;

- (float)labelWFactor;

- (void)setLabelWFactor:(float)f;

- (float)heightOfFont:(NSFont *)font;

- (void)setDefaultSortOrder:(int)order;

- (unsigned int)defaultSortOrder;

- (unsigned int)sortOrderForDirectory:(NSString *)dirpath;

/* Stores the order in the folder itself, so every window showing it and the
 * folder Inspector agree, and tells them to re-sort. Returns NO for a folder
 * the user cannot write, which keeps the default order. */
- (BOOL)setSortOrder:(FSNInfoType)order forDirectory:(NSString *)dirpath;

- (SEL)compareSelectorForDirectory:(NSString *)dirpath;

- (void)setHideSysFiles:(BOOL)value;

- (BOOL)hideSysFiles;

- (void)setHiddenPaths:(NSArray *)paths;

- (NSArray *)hiddenPaths;

- (void)lockPaths:(NSArray *)paths;

- (void)unlockPaths:(NSArray *)paths;

- (BOOL)isNodeLocked:(FSNode *)node;

- (void)setVolumes:(NSArray *)vls;

- (void)addVolumeAt:(NSString *)path;

- (void)addVolumeAt:(NSString *)path isDiskImage:(BOOL)isDiskImage;

- (void)removeVolumeAt:(NSString *)path;

- (BOOL)isDiskImageVolume:(NSString *)path;

- (NSSet *)volumes;

- (void)setReservedNames:(NSArray *)names;

- (NSSet *)reservedNames;

- (BOOL)isReservedName:(NSString *)name;

- (void)setUseThumbnails:(BOOL)value;

- (BOOL)usesThumbnails;

- (void)thumbnailsDidChange:(NSDictionary *)info;

- (NSArray *)availableExtendedInfoNames;

/* Returns name if it is one of the available extended info names, else nil. */
- (NSString *)validExtendedInfoName:(id)name;

/* Reads the global display defaults for the info shown under icons. An
 * extended type whose name is not available (any more) falls back to the
 * name type. */
- (void)loadInfoType:(FSNInfoType *)type
    extendedInfoType:(NSString **)extType
        fromDefaults:(NSUserDefaults *)defaults;

- (NSDictionary *)extendedInfoOfType:(NSString *)type
                             forNode:(FSNode *)anode;

@end


@interface FSNodeRep (Icons)

- (NSImage *)iconOfSize:(int)size 
                forNode:(FSNode *)node;

- (NSImage *)cachedIconOfSize:(int)size 
                       forKey:(NSString *)key;

- (NSImage *)cachedIconOfSize:(int)size
                       forKey:(NSString *)key
                  addBaseIcon:(NSImage *)baseIcon;

/* The image every size of the cache entry for key is made from; nil when
 * there is no entry. */
- (NSImage *)cachedBaseIconForKey:(NSString *)key;

- (NSImage *)multipleSelectionIconOfSize:(int)size;

- (NSImage *)openFolderIconOfSize:(int)size 
                          forNode:(FSNode *)node;

- (NSImage *)trashIconOfSize:(int)size;

- (NSImage *)trashFullIconOfSize:(int)size;

- (NSBezierPath *)highlightPathOfSize:(NSSize)size;

- (float)highlightHeightFactor;

- (NSImage *)resizedIcon:(NSImage *)icon 
                  ofSize:(int)size;

- (NSImage *)darkerIcon:(NSImage *)icon;

- (void)prepareThumbnailsCache;

- (NSImage *)thumbnailForPath:(NSString *)apath;

/* An icon kept in the thumbnail store, for icons that are expensive to
 * make (AppImage, application and custom icons): from memory at this
 * size, else decoded from the store for exactly this size. key is the
 * iconsCache key, path the source the entry is indexed by, source the
 * file it is validated against (nil: path). nil when there is no valid
 * entry. */
- (NSImage *)storedIconOfSize:(int)size
                       forKey:(NSString *)key
                         path:(NSString *)path
                       source:(NSString *)source;

/* Hands icon to the thumbnail store in the background and returns it for
 * this size as cachedIconOfSize:forKey:addBaseIcon: does. */
- (NSImage *)storeIcon:(NSImage *)icon
                ofSize:(int)size
                forKey:(NSString *)key
                  path:(NSString *)path
                source:(NSString *)source
            watchCTime:(BOOL)watchCTime;

- (GWThumbnailStore *)thumbnailStore;

@end


#endif // FSNODE_REP_H

