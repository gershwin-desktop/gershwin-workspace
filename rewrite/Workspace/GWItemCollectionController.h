/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Selection gestures, type-ahead, keyboard navigation, the rename session,
 * drop negotiation and Escape, written once for every layout (Core.md
 * section 2).  A layout reports pointer and key events in its own
 * coordinates and is told what to show. */

#import "GWLayoutHost.h"
#import <GWCore/GWCore.h>

/* Posted on the local center, object the collection, after its selection
 * changed; Look Inside follows any window's selection (S-LOOK-005). */
extern NSString *const GWItemCollectionSelectionDidChangeNotification;

@protocol GWCollectionOwner <NSObject>
/* Open: folders in the window's way, other items through the system.  YES
 * once every open is committed; NO when one was cancelled, is still being
 * asked about, or failed (S-VIEW-339). */
- (BOOL)collectionOpenItems:(NSArray *)items;
- (void)collectionSelectionDidChange;
/* The context menu for the selection, or for empty space (items nil). */
- (NSMenu *)collectionMenuForItems:(NSArray *)items;
/* The folder a drop on empty space goes into. */
- (NSString *)collectionFolderPath;
/* Icons dragged inside a free layout move, no file operation (S-CORE-087). */
- (void)collectionMoveItems:(NSArray *)items by:(NSSize)offset;
/* A drop from outside landed; positions of new icons are remembered. */
- (void)collectionWillReceiveNames:(NSArray *)names atPoint:(NSPoint)point;
@optional
/* The window shows path again: a folder a drag sprang open is left when
 * the drag ends without a drop there (S-CORE-096). */
- (void)collectionShowFolder:(NSString *)path;
/* (T-035) YES while the items are not a folder's, so nothing may be
 * dropped among them: search results (S-SRCH-006, S-SRCH-402). */
- (BOOL)collectionRefusesDrops;
@end

/* Runs open and plays the open animation from the icons the collection
 * shows of paths, once open answered YES; with no collection (nil) it only
 * runs open.  What open answered. */
BOOL GWOpenAnimated(GWItemCollectionController *collection, NSArray *paths, BOOL (^open)(void));

/* An item renamed in a way of its own instead of as a file: a disk takes a
 * new label (S-DESK-053).  Its name field opens unless it is nameLocked, and
 * the name typed there goes to the item. */
@protocol GWItemRenaming <NSObject>
- (void)renameTo:(NSString *)name;
@end

@interface GWItemCollectionController : NSObject <GWSelectionObserver, GWSelectionOrder>

@property (nonatomic, weak) id<GWCollectionOwner> owner;
@property (nonatomic, weak) id<GWLayoutView> layout;
@property (nonatomic, readonly, strong) GWSelection *selection;
/* The shown items in the folder's order. */
@property (nonatomic, copy) NSArray *items;
/* The same for the items of a folder model as they are after change, which
 * is nil for another folder or another order of them.  What the change
 * names is all that is looked at: nothing is done per shown item
 * (S-CORE-150). */
- (void)setItems:(NSArray *)items ofModel:(GWFolderModel *)model change:(GWFolderChange *)change;
/* For a window that closes: lets go of the items and the selection
 * without a word to the owner, the layout or anyone listening, who are
 * going too (S-VIEW-434). */
- (void)forgetItems;
/* The model the items were last set with, nil for none: the items are its
 * own while model.items is items. */
@property (nonatomic, readonly) GWFolderModel *itemsModel;
/* Every item shown, in display order, when the layout shows other rows than
 * items (a list sorted by a column of its own, the rows of expanded
 * folders); nil when it shows items as they are.  Setting items asks the
 * layout for its rows (-rowsShowingItems:). */
@property (nonatomic, copy) NSArray *shownItems;
- (NSArray *)allShownItems;

- (NSArray *)selectedItems;
- (NSUInteger)selectedCount;
/* The shown items in ascending name order, kept until the items change
 * (S-CORE-151). */
- (NSArray *)itemsInNameOrder;
/* Opens items through the owner, the one way every open of shown items
 * goes (a double click, Command-Down, File > Open), so each grows from its
 * icon once the open is committed (S-PLAT-311).  Whether it was. */
- (BOOL)openItems:(NSArray *)items;
/* The same for an open of another kind (Open With, Look Inside, a drop on
 * an application): open runs it and says whether it was committed; the
 * items are the shown ones that grow. */
- (BOOL)openItems:(NSArray *)items by:(BOOL (^)(void))open;
/* The shown items at paths, in display order. */
- (NSArray *)shownItemsAtPaths:(NSArray *)paths;
/* The first selected items in display order, at most limit of them. */
- (NSArray *)selectedItemsUpTo:(NSUInteger)limit;
- (BOOL)hasSelectedItems;
/* The path of the one selected item when it is a folder or a disk, else nil. */
- (NSString *)pathOfOnlySelectedFolder;
/* The first selected item the test accepts, nil when none; the walk ends there. */
- (GWItem *)firstSelectedItemPassing:(BOOL (^)(GWItem *item))test;
- (BOOL)isSelected:(GWItem *)item;
- (GWItem *)itemNamed:(NSString *)name;
/* The items -itemNamed: finds for names, in their order; nil, and the first
 * name without an item in *missing, when one has none. */
- (NSArray *)itemsNamed:(NSArray *)names missing:(NSString **)missing;
- (void)selectItems:(NSArray *)items;

/* Pointer gestures, points in the layout's document view. */
- (void)pressAt:(NSPoint)point clickCount:(NSInteger)clicks modifiers:(NSUInteger)modifiers;
/* NO when the press was on an item: the drag is a drag-and-drop session
 * the layout runs itself. */
- (BOOL)dragTo:(NSPoint)point;
/* Selects the range from anchor to item, as a drag across list rows does. */
- (void)sweepFrom:(GWItem *)anchor to:(GWItem *)item;
/* A drag event of the view: the band follows and the view scrolls. */
- (void)dragBandWithEvent:(NSEvent *)event inView:(NSView *)view;
- (void)releaseAt:(NSPoint)point;
/* The press about to arrive brought its window forward. */
- (void)noteActivatingEvent:(NSEvent *)event;
/* Selects as a right click there does and builds its menu (S-CORE-062). */
- (NSMenu *)contextMenuAt:(NSPoint)point;

/* A key typed anywhere in the window; YES when the items took it. */
- (BOOL)handleKeyDown:(NSEvent *)event;

/* Rename session (Core.md 2.5); one per application. */
- (void)beginRenameOfItem:(GWItem *)item;
- (BOOL)isRenaming;
/* The item whose name is being edited, nil when none: its view leaves the name undrawn
 * under the field (S-CORE-076). */
- (GWItem *)renamedItem;
- (void)endRename:(BOOL)commit;
/* Renames the item at path; its icon keeps its place under the new name. */
- (void)renamePath:(NSString *)path toName:(NSString *)name;
/* Tells the user why a rename was refused. */
- (void)reportRenameRefusal:(NSString *)text;

/* Drops (S-CORE-088): the operation a drop of paths onto destination
 * would run with modifiers held, judging disks by mounts, NSDragOperationNone when refused. */
- (NSDragOperation)operationForPaths:(NSArray *)paths
                     ontoDestination:(NSString *)destination
                           modifiers:(NSUInteger)modifiers
                              mounts:(NSArray *)mounts;
/* S-ISO-005: one image dropped on a volume's icon is written to its disk
 * after the erase question (with Option or Command it is copied); YES when
 * the drop is taken care of. */
- (BOOL)writeImagePaths:(NSArray *)paths
        ontoDestination:(NSString *)destination
              modifiers:(NSUInteger)modifiers;

/* Carries the drop out; point (document view) is where new icons land,
 * nil for a drop on a folder icon.  NO when refused. */
- (BOOL)dropPaths:(NSArray *)paths
    ontoDestination:(NSString *)destination
          operation:(NSDragOperation)operation
            atPoint:(NSValue *)point
              error:(NSString **)error;
/* A link (or text that is one) dropped from another program becomes a
 * location file in destination (S-CORE-092); always a copy.  NO with
 * error set when it is refused. */
- (BOOL)dropLink:(NSString *)link
    ontoDestination:(NSString *)destination
            atPoint:(NSValue *)point
              error:(NSString **)error;
/* The pasteboard types the item views take in a drop. */
+ (NSArray *)dropTypes;
/* The destination of a drop at point: a folder icon or the window's folder. */
- (NSString *)destinationAtPoint:(NSPoint)point;

/* Drops on a folder that is no item of the view (the sidebar's places): the
 * answer for the toolkit, and the drop itself.  Spring-loading hears of the
 * place through the caller. */
- (NSDragOperation)operationForDrag:(id<NSDraggingInfo>)info ontoFolder:(NSString *)folder;
- (BOOL)performDrag:(id<NSDraggingInfo>)info ontoFolder:(NSString *)folder;
/* The drag has left the view. */
- (void)dragLeft;

/* Drag and drop for the layouts, points in the document view.  The drag
 * carries the selection as file names; a drop runs as negotiated above. */
- (void)beginDragFromView:(NSView *)view event:(NSEvent *)event imageAt:(NSPoint)point;
- (NSDragOperation)operationForDrag:(id<NSDraggingInfo>)info atPoint:(NSPoint)point;
/* A drag update that a view answers itself; spring-loading still hears of
 * it (T-034). */
- (void)noteDragOver:(id<NSDraggingInfo>)info atPoint:(NSPoint)point;
/* A drag of the view's own items over its own background, which only moves
 * them there; spring-loading still hears of it (T-034, S-CORE-087). */
- (NSDragOperation)operationForMoveInside:(id<NSDraggingInfo>)info atPoint:(NSPoint)point;
- (BOOL)performDrag:(id<NSDraggingInfo>)info atPoint:(NSPoint)point;

@end
