/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* One window that shows one folder: the model, the selection and the
 * commands.  The two layouts (icons, list) are interchangeable views over
 * the same state, so switching never loses the selection. */

#import "GWLayoutHost.h"
#import <AppKit/AppKit.h>
#import <GWCore/GWCore.h>

typedef NS_ENUM(NSInteger, GWViewType) { GWViewTypeIcon = 0, GWViewTypeList };

@class GWViewerWindowController;

@protocol GWViewerOwner <NSObject>
- (void)viewerDidBecomeActive:(GWViewerWindowController *)viewer;
- (void)viewerWillClose:(GWViewerWindowController *)viewer;
- (void)viewer:(GWViewerWindowController *)viewer openFolderAtPath:(NSString *)path;
@end

@interface GWViewerWindowController : NSWindowController <GWFolderModelObserver,
                                                           GWSelectionObserver,
                                                           GWLayoutHost,
                                                           NSWindowDelegate>
@property (nonatomic, weak) id<GWViewerOwner> viewerOwner;
@property (nonatomic, readonly, copy) NSString *path;
@property (nonatomic) GWViewType viewType;
/* When something last changed on screen; the test protocol's idle check
 * lets a change settle first. */
@property (nonatomic, readonly, strong) NSDate *lastActivity;

- (instancetype)initWithPath:(NSString *)path frameIndex:(NSUInteger)frameIndex;

- (NSArray *)items;
- (NSArray *)selectedPaths;
/* Selects exactly the items with these displayed (or file) names; the
 * name of the first one not found is returned, nil when all were. */
- (NSString *)selectItemsNamed:(NSArray *)names;
- (NSString *)viewTypeName;
- (BOOL)setViewTypeNamed:(NSString *)name;

/* Geometry for the test protocol, in screen coordinates. */
- (NSRect)screenRectOfPart:(GWItemPart)part forItemAtIndex:(NSUInteger)index;
- (BOOL)itemAtIndexIsVisible:(NSUInteger)index;
- (NSView *)layoutView;
- (NSScrollView *)activeScrollView;
- (void)scrollToOffset:(NSPoint)offset;

/* Commands, reached through the responder chain or the test protocol. */
- (void)cut:(id)sender;
- (void)copy:(id)sender;
- (void)selectAll:(id)sender;
- (void)viewAsIcons:(id)sender;
- (void)viewAsList:(id)sender;
- (void)closeViewerWindow:(id)sender;
- (void)toggleViewerFullScreen:(id)sender;
- (BOOL)validateMenuItem:(NSMenuItem *)item;
@end
