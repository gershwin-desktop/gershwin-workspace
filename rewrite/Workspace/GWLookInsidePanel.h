/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Look Inside panel (Search.md 2.1) with the shape of QLPreviewPanel
 * (10.6, reference page "QLPreviewPanel Class Reference", S-LOOK-300): one
 * shared panel, a data source answering the items, and -reloadData when
 * the selection changes.  The data source is the item collection of a
 * folder window or the desktop; the panel itself knows no folder.  It is
 * an ordinary titled window named after the shown item (S-LOOK-004). */

#import "GWItemCollectionController.h"
#import <AppKit/AppKit.h>

@class GWLookInsidePanel;

@protocol GWLookInsideDataSource <NSObject>
- (NSInteger)numberOfPreviewItemsInPreviewPanel:(GWLookInsidePanel *)panel;
/* A path. */
- (id)previewPanel:(GWLookInsidePanel *)panel previewItemAtIndex:(NSInteger)index;
@end

@interface GWLookInsidePanel : NSWindowController <NSWindowDelegate>

+ (instancetype)sharedPreviewPanel;
+ (BOOL)sharedPreviewPanelExists;

@property (nonatomic, weak) id<GWLookInsideDataSource> dataSource;
@property (nonatomic) NSInteger currentPreviewItemIndex;
- (void)reloadData;
- (BOOL)isOpen;

/* The one toggle rule for Space, Command-Y and the toolbar (S-LOOK-001),
 * from a folder window's or the desktop's items. */
- (void)toggleForCollection:(GWItemCollectionController *)collection;
/* File > Look Inside (S-LOOK-011): also with nothing selected, when it
 * shows the folder of the collection itself. */
- (void)toggleFromMenuForCollection:(GWItemCollectionController *)collection;
/* Asked of the class: validating the menu item must not make the panel,
 * whose window exists from its creation on (S-LOOK-012). */
+ (BOOL)canToggleFromMenuForCollection:(GWItemCollectionController *)collection;
/* The action's two senders: the collection itself for the Space key, which
 * keeps the rule of the key; the menu or a button otherwise. */
- (void)toggleForCollection:(GWItemCollectionController *)collection sender:(id)sender;
/* Option-Space (S-LOOK-002): opens the panel on the selection straight
 * into full screen, or switches full screen when it is open. */
- (void)fullScreenForCollection:(GWItemCollectionController *)collection;

@end
