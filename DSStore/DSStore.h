/*
 * Copyright (c) 2025-26 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause
 */

#import <Foundation/Foundation.h>
#import "SimpleColor.h"
#import "DSBuddyAllocator.h"
#import "DSStoreEntry.h"
#import "DSStoreCodecs.h"

#ifdef __cplusplus
extern "C" {
#endif

// Global verbose flag for debug output
extern BOOL gDSStoreVerbose;

/**
 * DSStore - .DS_Store file interoperability library
 *
 * This library provides read/write access to .DS_Store files for
 * GNUstep/Workspace .DS_Store interoperability.
 *
 * Coordinate System Notes:
 *   .DS_Store format: origin top-left, y increases downward
 *   GNUstep format: origin bottom-left, y increases upward
 *
 * Use the coordinate conversion methods to translate between systems.
 */

// View style enums matching .DS_Store vstl field values
typedef NS_ENUM(NSInteger, DSStoreViewStyle) {
    DSStoreViewStyleIcon = 0,       // icnv
    DSStoreViewStyleList = 1,       // Nlsv
    DSStoreViewStyleColumn = 2,     // clmv
    DSStoreViewStyleGallery = 3,    // glyv
    DSStoreViewStyleFlow = 4   // Flwv
};

// Background type from BKGD field
typedef NS_ENUM(NSInteger, DSStoreBackgroundType) {
    DSStoreBackgroundDefault = 0,   // DefB
    DSStoreBackgroundColor = 1,     // ClrB
    DSStoreBackgroundPicture = 2    // PctB
};

// Icon arrangement from icvo/icvp
typedef NS_ENUM(NSInteger, DSStoreIconArrangement) {
    DSStoreIconArrangementNone = 0,
    DSStoreIconArrangementGrid = 1
};

// Label position from icvo/icvp
typedef NS_ENUM(NSInteger, DSStoreLabelPosition) {
    DSStoreLabelPositionBottom = 0,  // botm
    DSStoreLabelPositionRight = 1    // rght
};

// Label color indices (0-7)
typedef NS_ENUM(NSInteger, DSStoreLabelColor) {
    DSStoreLabelColorNone = 0,
    DSStoreLabelColorRed = 1,
    DSStoreLabelColorOrange = 2,
    DSStoreLabelColorYellow = 3,
    DSStoreLabelColorGreen = 4,
    DSStoreLabelColorBlue = 5,
    DSStoreLabelColorPurple = 6,
    DSStoreLabelColorGrey = 7
};

// Sort by options
typedef NS_ENUM(NSInteger, DSStoreSortBy) {
    DSStoreSortByNone = 0,
    DSStoreSortByName = 1,
    DSStoreSortByDateModified = 2,
    DSStoreSortByDateCreated = 3,
    DSStoreSortBySize = 4,
    DSStoreSortByKind = 5,
    DSStoreSortByLabel = 6,
    DSStoreSortByDateAdded = 7
};

#ifdef __cplusplus
}
#endif

#ifdef __cplusplus
extern "C" {
#endif

extern NSString * const DSStoreCommentErrorDomain;

@interface DSStore : NSObject
{
    NSString *_filePath;
    DSBuddyAllocator *_allocator;
    NSMutableArray *_entries;
    /* (filename, code) -> entry, built on the first lookup and dropped by
     * every change but -setEntry:; without it writing a folder of thousands
     * of icons scanned the whole list once per icon. */
    NSMutableDictionary *_entryIndex;
    BOOL _isLoaded;
    BOOL _dirty;
    
    // B-tree structure fields
    uint32_t _rootNode;
    uint32_t _levels;
    uint32_t _records;
    uint32_t _nodes;
    uint32_t _pageSize;

    // Block numbers already visited while walking the current load's
    // B-tree, so a file whose child/sibling links form a cycle aborts
    // instead of recursing forever.
    NSMutableIndexSet *_visitedBTreeBlocks;
}

// Factory methods
+ (id)storeWithPath:(NSString *)path;
+ (id)createStoreAtPath:(NSString *)path withEntries:(NSArray *)entries;

// Initialization
- (id)initWithPath:(NSString *)path;

// Properties
- (NSString *)filePath;
- (NSArray *)entries;

// File operations
- (BOOL)load;
- (BOOL)save;

// Entry access
- (DSStoreEntry *)entryForFilename:(NSString *)filename code:(NSString *)code;
- (void)setEntry:(DSStoreEntry *)entry;
- (void)removeEntryForFilename:(NSString *)filename code:(NSString *)code;
- (void)removeAllEntriesForFilename:(NSString *)filename;
/* All records of every file in @p filenames, in one pass over the store. */
- (void)removeAllEntriesForFilenames:(NSSet *)filenames;
/* Remove every entry for @p filename whose code is in @p codes, keeping all
 * other codes (unknown or not owned by the caller).  Used for a cooperative
 * merge where only the caller's known records are replaced. */
- (void)removeEntriesForFilename:(NSString *)filename codes:(NSSet *)codes;
- (NSArray *)allFilenames;
- (NSArray *)allCodesForFilename:(NSString *)filename;

// Icon position - raw .DS_Store coordinates (top-left origin)
- (NSPoint)iconLocationForFilename:(NSString *)filename;
- (void)setIconLocationForFilename:(NSString *)filename x:(int)x y:(int)y;

// Background
- (SimpleColor *)backgroundColorForDirectory;
- (void)setBackgroundColorForDirectory:(SimpleColor *)color;
// The path Workspace stores as a ustr "pict" record, or nil
- (NSString *)backgroundImagePathForDirectory;
// The alias record a native "pict" blob holds, or nil; resolving it takes
// FSNAlias, which lives above this library
- (NSData *)backgroundImageAliasForDirectory;
- (void)setBackgroundImagePathForDirectory:(NSString *)imagePath;

// View settings
- (NSString *)viewStyleForDirectory;
- (void)setViewStyleForDirectory:(NSString *)style;
- (int)iconSizeForDirectory;
- (void)setIconSizeForDirectory:(int)size;

// Icon view options
- (int)gridSpacingForDirectory;
- (void)setGridSpacingForDirectory:(int)spacing;
- (int)textSizeForDirectory;
- (void)setTextSizeForDirectory:(int)size;
- (DSStoreLabelPosition)labelPositionForDirectory;
- (void)setLabelPositionForDirectory:(DSStoreLabelPosition)position;
- (BOOL)showItemInfoForDirectory;
- (void)setShowItemInfoForDirectory:(BOOL)show;
- (BOOL)showIconPreviewForDirectory;
- (void)setShowIconPreviewForDirectory:(BOOL)show;
- (DSStoreIconArrangement)iconArrangementForDirectory;
- (void)setIconArrangementForDirectory:(DSStoreIconArrangement)arrangement;

// Sort options
- (NSString *)sortByForDirectory;
- (void)setSortByForDirectory:(NSString *)sortBy;

// Window chrome
- (int)sidebarWidthForDirectory;
- (void)setSidebarWidthForDirectory:(int)width;
- (BOOL)showToolbarForDirectory;
- (void)setShowToolbarForDirectory:(BOOL)show;
- (BOOL)showSidebarForDirectory;
- (void)setShowSidebarForDirectory:(BOOL)show;
- (BOOL)showPathBarForDirectory;
- (void)setShowPathBarForDirectory:(BOOL)show;
- (BOOL)showStatusBarForDirectory;
- (void)setShowStatusBarForDirectory:(BOOL)show;

// File label colors
- (DSStoreLabelColor)labelColorForFilename:(NSString *)filename;
- (void)setLabelColorForFilename:(NSString *)filename color:(DSStoreLabelColor)color;

// Column view configuration
- (BOOL)showRelativeDatesForDirectory;
- (void)setShowRelativeDatesForDirectory:(BOOL)show;
- (int)columnWidthForDirectory:(NSString *)columnName;
- (void)setColumnWidthForDirectory:(NSString *)columnName width:(int)width;
- (BOOL)columnVisibleForDirectory:(NSString *)columnName;
- (void)setColumnVisibleForDirectory:(NSString *)columnName visible:(BOOL)visible;
- (NSArray *)visibleColumnsForDirectory;
- (void)setVisibleColumnsForDirectory:(NSArray *)columns;

/* Replace the list-view settings record (lsvp) wholesale. */
- (void)setListViewSettings:(NSDictionary *)settings;

/* Window geometry.  Browser windows store their frame in the "bwsp" binary
 * plist (WindowBounds + SidebarWidth); legacy/spatial windows in the "fwi0"
 * 16-byte record (top/left/bottom/right + 4CC view style + flags). */
- (NSDictionary *)listViewSettingsForDirectory;
- (NSDictionary *)browserWindowDictionaryForDirectory;
- (NSRect)browserWindowBoundsForDirectory;
- (NSRect)windowGeometryRectForDirectory;

// File metadata
- (NSString *)commentsForFilename:(NSString *)filename;

/**
 * Store (or, for an empty comment, remove) the cmmt record of the item at
 * path in the .DS_Store of its parent folder, as Finder does next to the
 * comment attribute.  Only that record is touched, so positions and view
 * settings other tools keep in the store survive.  The store is created when
 * a comment is to be stored and none exists.  A store that cannot be read or
 * written is an error (domain DSStoreCommentErrorDomain); it is never
 * replaced.  The root has no parent folder and needs no record.
 */
+ (BOOL)setComment:(NSString *)comment
     forItemAtPath:(NSString *)path
             error:(NSError **)error;
- (void)setCommentsForFilename:(NSString *)filename comments:(NSString *)comments;
- (long long)logicalSizeForFilename:(NSString *)filename;
- (void)setLogicalSizeForFilename:(NSString *)filename size:(long long)size;
- (long long)physicalSizeForFilename:(NSString *)filename;
- (void)setPhysicalSizeForFilename:(NSString *)filename size:(long long)size;
- (NSDate *)modificationDateForFilename:(NSString *)filename;
- (void)setModificationDateForFilename:(NSString *)filename date:(NSDate *)date;

// Generic field access
- (BOOL)booleanValueForFilename:(NSString *)filename code:(NSString *)code;
- (void)setBooleanValueForFilename:(NSString *)filename code:(NSString *)code value:(BOOL)value;
- (int32_t)longValueForFilename:(NSString *)filename code:(NSString *)code;
- (void)setLongValueForFilename:(NSString *)filename code:(NSString *)code value:(int32_t)value;

// Coordinate conversion for .DS_Store interoperability
// viewHeight: the height of the containing view in pixels (REQUIRED)
// iconHeight: the height of the icon in pixels (REQUIRED)
+ (NSPoint)gnustepPointFromDSStorePoint:(NSPoint)dsPoint
                             viewHeight:(CGFloat)viewHeight
                             iconHeight:(CGFloat)iconHeight;
+ (NSPoint)dsStorePointFromGNUstepPoint:(NSPoint)gnustepPoint
                             viewHeight:(CGFloat)viewHeight
                             iconHeight:(CGFloat)iconHeight;

// Internal methods
- (void)readBTreeNode:(DSBuddyBlock *)block;

@end

#ifdef __cplusplus
}
#endif
