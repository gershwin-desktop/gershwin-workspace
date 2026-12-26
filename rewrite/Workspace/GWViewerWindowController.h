/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* One viewer window (Views.md section 4): one folder in one of four views
 * under a spatial or browsing policy.  It owns the folder model, the item
 * collection controller, the chrome and the folder's stored state; the
 * layouts are interchangeable views over the same collection, so a view
 * change keeps the selection. */

#import "GWFlowPane.h"
#import "GWHistoryWindow.h"
#import "GWItemCollectionController.h"
#import "GWViewerChrome.h"
#import <AppKit/AppKit.h>
#import <GWCore/GWCore.h>

@class GWViewerWindowController;

extern NSString *const GWViewTypeIcon;
extern NSString *const GWViewTypeList;
extern NSString *const GWViewTypeColumn;
extern NSString *const GWViewTypeFlow;

@protocol GWViewerOwner <NSObject>
- (void)viewerDidBecomeActive:(GWViewerWindowController *)viewer;
- (void)viewerWillClose:(GWViewerWindowController *)viewer;
/* Folders opened from a spatial window open in windows of their own. */
- (void)viewer:(GWViewerWindowController *)viewer openFolder:(NSString *)path;
/* View > View Behavior: replace viewer by one of the other kind. */
- (void)viewer:(GWViewerWindowController *)viewer switchToSpatial:(BOOL)spatial;
/* View > Hide Toolbar and Show Toolbar: replace viewer by a window of the
 * other kind without changing the default kind (S-VIEW-304). */
- (void)viewer:(GWViewerWindowController *)viewer setToolbarShown:(BOOL)shown;
/* The toolbar's Eject: disks among paths are ejected, the rest is left. */
- (void)viewer:(GWViewerWindowController *)viewer ejectPaths:(NSArray *)paths;
@end

/* A window's Back and Forward list is what the History window lists. */
@interface GWViewerWindowController : NSWindowController <NSWindowDelegate, GWHistorySource>
@property (nonatomic, weak) id<GWViewerOwner> viewerOwner;
@property (nonatomic, readonly, copy) NSString *path;
@property (nonatomic, readonly) BOOL spatial;
/* The uniquing number of the window's settings (S-VIEW-333); 0 for the first window of a folder. */
@property (nonatomic, readonly) NSUInteger uniqueNumber;
@property (nonatomic, readonly, copy) NSString *viewType;
@property (nonatomic, readonly, strong) GWItemCollectionController *collection;
/* When something last changed on screen; the idle check waits for quiet. */
@property (nonatomic, readonly, strong) NSDate *lastActivity;
@property (nonatomic, readonly) BOOL toolbarShown;
@property (nonatomic, readonly) BOOL sidebarShown;
@property (nonatomic, readonly) BOOL pathBarShown;
@property (nonatomic, readonly) BOOL statusBarShown;
@property (nonatomic, readonly) BOOL fullScreen;

/* A window for path.  state: what is stored for the folder when the caller
 * already read it for this kind of window (S-VIEW-324), else nil.  frame
 * nil: the stored frame, else a cascade from cascadeFrom (the key window),
 * else the default place.  viewType nil:
 * the stored type or icons. */
- (instancetype)initWithPath:(NSString *)path
                     spatial:(BOOL)spatial
                       state:(GWFolderViewState *)state
                       frame:(NSValue *)frame
                    viewType:(NSString *)viewType
                 cascadeFrom:(NSWindow *)cascadeFrom;

/* Browsing windows show another folder in place (S-VIEW-301). */
- (void)showFolder:(NSString *)path selecting:(NSArray *)names;

- (BOOL)setViewTypeNamed:(NSString *)name;
- (NSArray *)selectedPaths;
- (BOOL)hasSelectedPaths;
/* Selects exactly the named items; answers the first name not found. */
- (NSString *)selectItemsNamed:(NSArray *)names;
/* Reads the folder again and selects the names a finished operation made. */
- (void)selectResultNames:(NSArray *)names;

/* Geometry for the test protocol.  The items it reports: those shown,
 * in a column view those of the last listing column. */
- (NSArray *)protocolItems;
- (id<GWLayoutView>)layout;
- (NSScrollView *)itemScrollView;
/* The Item Flow pane, while the window shows Item Flow (S-VIEW-344). */
- (GWFlowPane *)flowPane;
- (NSRect)screenRectOfPart:(GWItemPart)part forItem:(GWItem *)item;
- (BOOL)itemIsVisible:(GWItem *)item;
- (NSPoint)scrollOffset;
- (void)scrollToOffset:(NSPoint)offset;
/* Screen point to the layout's document coordinates. */
- (NSPoint)documentPointForScreenPoint:(NSPoint)point;
- (NSArray *)columnDescriptions;
- (NSArray *)toolbarItemDescriptions;
/* The sidebar's rows (GWSidebar -rowDescriptions), empty when hidden. */
- (NSArray *)sidebarRowDescriptions;
- (void)typeIntoSearchField:(NSString *)text;

/* View options, as the panel and the test protocol set them. */
- (id)viewOption:(NSString *)key ofRecord:(NSString *)code;
- (void)setViewOption:(id)value forKey:(NSString *)key ofRecord:(NSString *)code;
- (NSArray *)visibleListColumns;
- (void)setVisibleListColumns:(NSArray *)names;
- (void)setBackgroundPicture:(NSString *)path;
- (NSString *)backgroundPicture;

/* The list as the test protocol shows it (T-033). */
- (void)setListSortColumn:(NSString *)column;
- (NSInteger)listLevelOfItem:(GWItem *)item;
- (NSDictionary *)listCellsOfItem:(GWItem *)item;
/* "Always open in" for the view shown (S-PREF-304). */
@property (nonatomic) BOOL alwaysOpensInViewType;

/* The frame was set as the user would set it (the test protocol). */
- (void)noteUserFrameChange;
/* This window replaces one of the other kind at the user's choice. */
- (void)noteKindChosen;
/* Where a window of the other kind that replaces this one opens: the place
 * the folder's record held for state, else the default of that kind. */
- (NSValue *)placeForReplacementState:(GWFolderViewState *)state spatial:(BOOL)spatial;

/* Writes what the user changed; called on close and before a switch. */
- (void)saveState;

- (BOOL)validateMenuItem:(NSMenuItem *)item;
/* Starts a search of this window's folder (File > Find). */
- (void)find:(id)sender;
/* Shows a saved search in this window and runs it (S-SRCH-007). */
- (void)showSavedSearch:(GWSearchSpec *)spec title:(NSString *)title;
/* (T-036) The saved search file shown, so opening it again brings this
 * window to the front (S-SRCH-007); nil once the search is left. */
@property (nonatomic, copy) NSString *savedSearchPath;
@end
