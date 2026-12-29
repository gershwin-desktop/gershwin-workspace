/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The column view (Views.md section 3): one column per folder from the
 * window's column root down to the folder it shows, then the contents of a
 * selected folder or the preview of a selected file.  The deepest folder's
 * column holds the items of the collection; a click in an earlier column
 * moves the window there.  A custom layout, not NSBrowser, so empty
 * columns fill the view and the preview column is one of them (S-VIEW-202). */

#import "GWLayoutHost.h"

@class GWColumnLayout;

@protocol GWColumnLayoutDelegate <NSObject>
/* Show folder, with the item called name selected (nil for none). */
- (void)columnLayout:(GWColumnLayout *)layout
          showFolder:(NSString *)folder
           selecting:(NSString *)name;
@end

@interface GWColumnLayout : NSView <GWLayoutView>
@property (nonatomic, weak) id<GWColumnLayoutDelegate> delegate;
/* The first column; the folder shown is the collection's. */
@property (nonatomic, copy) NSString *rootPath;
@property (nonatomic, copy) NSString *folderPath;
@property (nonatomic) CGFloat columnWidth;
/* The options every column view shares (S-PREF-303): text size, whether
 * the rows show icons, and the order (a GWSortKey). */
@property (nonatomic) CGFloat textSize;
@property (nonatomic) BOOL showsIcons;
/* Off draws type icons instead of content previews (S-VIEW-212). */
@property (nonatomic) BOOL showsIconPreview;
@property (nonatomic) NSInteger sortKey;
/* One selected file gets a preview column unless this is off. */
@property (nonatomic) BOOL showsPreviewColumn;

/* Left to right: path, preview (BOOL) and frame (document coordinates). */
- (NSArray *)columnDescriptions;
/* The facts under the preview column's picture, empty without a preview. */
- (NSArray *)previewLines;
/* The items of the rightmost listing column, which the test protocol
 * reports; -rectOfPart:forItem: finds them too. */
- (NSArray *)lastListingItems;
/* Lets go of every column, its rows and its folder: for a window that
 * closes (S-VIEW-434). */
- (void)releaseColumns;
@end
