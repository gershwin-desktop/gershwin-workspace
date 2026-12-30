/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWSidebar.h"
#import "GWExtensionsManager.h"
#import "GWImageDrawing.h"
#import "GWLayoutHost.h"
#import "GWLocalization.h"
#import "GWPlaceCounterpart.h"
#import "GWSavedSearchCommands.h"
#import "GWSidebarSearches.h"
#import "GWVolumePictures.h"
#import <GNUstepGUI/GSTheme.h>
#import <GWCore/GWStallGuard.h>
#import <GWPlatform/GWNetwork.h>
#import <GWPlatform/GWVolumes.h>

/* Measured on the old app's window (S-VIEW-345, S-VIEW-346). */
static const CGFloat RowHeight = 20;
static const CGFloat TriangleX = 3;
static const CGFloat SectionTitleX = 16.5;
static const CGFloat RowIconX = 17;
static const CGFloat RowIconSize = 16;
static const CGFloat RowTitleX = 40;
/* The eject button at the right end of a volume row, as in the old app. */
static const CGFloat EjectSize = 14;
static const CGFloat EjectRightInset = 19;
static const CGFloat PathIconSize = 20;
static const CGFloat PathLeft = 8;
static const CGFloat PathIconGap = 3;
static const CGFloat PathSeparatorGap = 5;
static const CGFloat PathSeparatorWidth = 6;
static const CGFloat PathComponentGap = 12;

NSString *const GWSidebarVolumesDidChangeNotification = @"GWSidebarVolumesDidChange";
NSString *const GWSidebarVolumesGoneKey = @"GWSidebarVolumesGone";
NSString *const GWSidebarEjectRequestNotification = @"GWSidebarEjectRequest";
NSString *const GWSidebarEjectPathKey = @"GWSidebarEjectPath";
NSString *const GWSidebarServerEjectRequestNotification = @"GWSidebarServerEjectRequest";

/* S-NET-114: so many servers are listed; the rest are behind "All...". */
static const NSUInteger SharedRowsShown = 8;

static NSArray * (^MountsOfServer)(NSString *server);

void GWSidebarSetServerMountsSource(NSArray * (^mountsOfServer)(NSString *server))
{
  MountsOfServer = [mountsOfServer copy];
}

NSArray *GWSidebarSharedRows(NSArray *servers, NSArray *volumes)
{
  NSMutableArray *rows = [NSMutableArray array];
  NSMutableSet *claimed = [NSMutableSet set];
  for (NSString *server in servers) {
    NSArray *mounts = MountsOfServer != nil ? MountsOfServer(server) : nil;
    [claimed addObjectsFromArray:mounts ?: @[]];
    if ([rows count] == SharedRowsShown) {
      [rows addObject:@{
        @"title" : GWLocalized(@"All...", @"sidebar row: all shared servers"),
        @"path" : [[GWNetworkFolder sharedFolder] path],
        @"all" : @YES
      }];
      continue;
    }
    if ([rows count] > SharedRowsShown) {
      continue;
    }
    [rows addObject:@{
      @"title" : [server lastPathComponent],
      @"path" : server,
      @"server" : @YES,
      @"eject" : @([mounts count] > 0)
    }];
  }
  for (GWVolume *volume in volumes) {
    BOOL own = [claimed containsObject:volume.mountPoint];
    for (NSString *point in claimed) {
      /* An smbnetfs share is a folder inside the mount of its server. */
      own = own || [point hasPrefix:[volume.mountPoint stringByAppendingString:@"/"]];
    }
    if (volume.kind == GWVolumeKindNetwork && volume.userMounted && !volume.ofAnotherUser &&
        !volume.hidden && !own) {
      /* A share is always disconnected by its eject button, though it is
       * no medium the system ejects. */
      [rows addObject:@{@"title" : volume.name, @"path" : volume.mountPoint, @"eject" : @YES}];
    }
  }
  return rows;
}

static NSFont *PlaceFont(void)
{
  return [NSFont systemFontOfSize:12];
}

NSString *GWSystemDiskTitle(void)
{
  return GWLocalized(@"System Disk", @"name of the disk the system runs from");
}

BOOL GWIsTrashFolder(NSString *path)
{
  return [path isEqualToString:[[GWTrash defaultTrash] path]];
}

static NSString *PlaceTitle(NSString *path)
{
  if (GWIsTrashFolder(path)) {
    return GWLocalized(@"Trash", @"sidebar row");
  }
  return [path isEqualToString:@"/"] ? GWSystemDiskTitle() : [path lastPathComponent];
}

/* The theme's picture of a standard folder; nil for any other path. */
static NSString *ThemeImageNameOfPath(NSString *path)
{
  NSString *home = NSHomeDirectory();
  if ([path isEqualToString:home]) {
    return @"common_HomeDirectory";
  }
  if ([path isEqualToString:@"/System"]) {
    return @"common_GSFolder";
  }
  if (![[path stringByDeletingLastPathComponent] isEqualToString:home]) {
    return nil;
  }
  /* Pictures has no picture of its own in the old application. */
  NSDictionary *names = @{
    @"Desktop" : @"common_Desktop",
    @"Applications" : @"common_ApplicationFolder",
    @"Documents" : @"common_DocsFolder",
    @"Downloads" : @"common_DownloadFolder",
    @"Music" : @"common_MusicFolder",
    @"Videos" : @"common_VideoFolder"
  };
  return [names objectForKey:[path lastPathComponent]];
}

/* The pictures of places, shared by every sidebar and path bar: a window
 * that opens draws the pictures the last one drew, and the toolkit keeps
 * what it made to draw them, instead of making each anew (S-VIEW-435).
 * Emptied when what they show may have changed: with the theme, whose
 * pictures they are, when volumes or servers come and go, and when an
 * item is given an icon of its own.  A picture that changed without any
 * of these shows after a while at the latest. */
static const NSTimeInterval PlaceImageAge = 300.0;
static const NSUInteger PlaceImageLimit = 256;

static NSMutableDictionary *PlaceImages(void)
{
  static NSMutableDictionary *images;
  if (images == nil) {
    images = [[NSMutableDictionary alloc] init];
    /* The custom icon notice by its text: the sidebar is built alone by
     * tests and does not pull the icons into their link. */
    for (NSString *notice in @[
           GSThemeDidActivateNotification, GWSidebarVolumesDidChangeNotification,
           GWNetworkHostsDidChangeNotification, @"GWCustomIconDidChangeNotification"
         ]) {
      [[NSNotificationCenter defaultCenter] addObserverForName:notice
                                                        object:nil
                                                         queue:nil
                                                    usingBlock:^(NSNotification *note) {
                                                      [images removeAllObjects];
                                                    }];
    }
  }
  return images;
}

static NSImage *MakePlaceImage(NSString *path, CGFloat size);

/* The picture of a saved search's row, one for all rows. */
static NSImage *SavedSearchImage(void)
{
  NSString *key = @"saved search";
  NSImage *image = [PlaceImages() objectForKey:key];
  if (image == nil) {
    image = [[NSImage imageNamed:@"SmartFolder"] copy];
    [image setSize:NSMakeSize(RowIconSize, RowIconSize)];
    if (image != nil) {
      [PlaceImages() setObject:image forKey:key];
    }
  }
  return image;
}

NSImage *GWPlaceImage(NSString *path, CGFloat size)
{
  if (path == nil) {
    return nil;
  }
  NSMutableDictionary *images = PlaceImages();
  /* The Trash has two pictures. */
  BOOL full = GWIsTrashFolder(path) && ![[GWTrash defaultTrash] isEmpty];
  NSString *key = [NSString stringWithFormat:@"%d:%d:%@", (int)size, (int)full, path];
  NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
  NSArray *kept = [images objectForKey:key];
  if (kept != nil && now - [[kept objectAtIndex:0] doubleValue] < PlaceImageAge) {
    return [kept objectAtIndex:1];
  }
  NSImage *image = MakePlaceImage(path, size);
  if (image == nil) {
    return nil;
  }
  if ([images count] >= PlaceImageLimit) {
    [images removeAllObjects];
  }
  [images setObject:@[ @(now), image ] forKey:key];
  return image;
}

static NSImage *MakePlaceImage(NSString *path, CGFloat size)
{
  NSImage *image = nil;
  if ([path isEqualToString:@"/"]) {
    image = GWThemeHardDiskPicture();
  }
  else if (GWIsTrashFolder(path)) {
    image =
        [[NSImage imageNamed:GWDockTrashPictureName([[GWTrash defaultTrash] isEmpty], NO)] copy];
  }
  else {
    NSString *name = ThemeImageNameOfPath(path);
    image = name != nil ? [[NSImage imageNamed:name] copy] : nil;
  }
  /* A disc and a share wear the application's own pictures (S-DESK-050). */
  image = image ?: GWVolumePictureForPath(path);
  if (image == nil && [GWStallGuard mayStallAtPath:path]) {
    /* A place is a folder; one on a share is not looked at, which would
     * wait for a share that stops answering. */
    image = [([NSImage imageNamed:@"Folder"] ?: [NSImage imageNamed:@"common_Folder"]) copy];
  }
  if (image == nil) {
    image = [GWIconForItem([GWItem itemAtPath:path], size) copy];
  }
  /* A copy: a named image is shared, and its size is everybody's. */
  [image setSize:NSMakeSize(size, size)];
  return image;
}

void GWWarmPlaceImages(void)
{
  NSMutableArray *images = [NSMutableArray array];
  for (NSDictionary *section in GWSidebarSections()) {
    for (NSDictionary *row in [section objectForKey:@"rows"]) {
      NSString *path = [row objectForKey:@"path"];
      NSImage *image =
          path != nil && [row objectForKey:@"saved"] == nil ? GWPlaceImage(path, RowIconSize) : nil;
      if (image != nil) {
        [images addObject:image];
      }
    }
  }
  GWDrawImagesOnce(images);
}

static NSDictionary *PlaceRow(NSString *path)
{
  return @{ @"title" : PlaceTitle(path), @"path" : path };
}

static BOOL IsFolder(NSString *path)
{
  BOOL folder = NO;
  return [[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&folder] && folder;
}

NSArray *GWSidebarVolumeRows(NSArray *volumes)
{
  NSMutableArray *rows = [NSMutableArray array];
  for (GWVolume *volume in volumes) {
    if (volume.listedInSidebar) {
      [rows addObject:@{
        @"title" : volume.name,
        @"path" : volume.mountPoint,
        @"eject" : @(volume.ejectable)
      }];
    }
  }
  /* By name, whatever the order the disks were mounted in. */
  [rows sortUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
    return [[a objectForKey:@"title"] caseInsensitiveCompare:[b objectForKey:@"title"]];
  }];
  return rows;
}

NSArray *GWSidebarSections(void)
{
  NSString *home = NSHomeDirectory();
  NSMutableArray *user = [NSMutableArray array];
  for (NSString *name in @[
         @"Desktop", @"", @"Applications", @"Documents", @"Downloads", @"Music", @"Pictures",
         @"Videos"
       ]) {
    NSString *path = [name length] > 0 ? [home stringByAppendingPathComponent:name] : home;
    /* The home folder is always listed (S-VIEW-312). */
    if ([name length] == 0) {
      /* The home folder goes by the user's name (S-VIEW-345). */
      [user addObject:@{ @"title" : NSUserName(), @"path" : home }];
    }
    else if (IsFolder(path)) {
      [user addObject:PlaceRow(path)];
    }
  }
  NSMutableArray *domains = [NSMutableArray array];
  for (NSString *path in @[ @"/Local", @"/Network", @"/System" ]) {
    if (IsFolder(path)) {
      [domains addObject:PlaceRow(path)];
    }
  }
  NSMutableArray *volumes = [NSMutableArray arrayWithObject:PlaceRow(@"/")];
  /* The disks of the user, as the old sidebar lists them; the desktop
   * also shows discs and shares (S-DESK-016). */
  [volumes addObjectsFromArray:GWSidebarVolumeRows([[GWVolumes systemVolumes] currentVolumes])];
  NSMutableArray *searches = [NSMutableArray array];
  for (NSString *title in GWSidebarBuiltInSearchTitles()) {
    [searches addObject:@{ @"title" : GWLocalizedKey(title), @"search" : title }];
  }
  for (NSString *path in GWSidebarSavedSearchPaths()) {
    [searches addObject:@{
      @"title" : [[path lastPathComponent] stringByDeletingPathExtension],
      @"path" : path,
      @"saved" : @YES
    }];
  }
  return @[
    @{ @"title" : GWLocalized(@"LOCAL USER", @"sidebar section"), @"rows" : user },
    @{ @"title" : GWLocalized(@"DOMAINS", @"sidebar section"), @"rows" : domains },
    @{ @"title" : GWLocalized(@"VOLUMES", @"sidebar section"), @"rows" : volumes }, @{
      @"title" : GWLocalized(@"SHARED", @"sidebar section"),
      @"rows" : GWSidebarSharedRows([[GWNetworkFolder sharedFolder] hostEntries],
                                    [[GWVolumes systemVolumes] currentVolumes])
    },
    @{ @"title" : GWLocalized(@"SEARCH FOR", @"sidebar section"), @"rows" : searches }
  ];
}

BOOL GWSidebarRowShows(NSString *rowPath, NSString *shownPath)
{
  if ([rowPath isEqualToString:shownPath]) {
    return YES;
  }
  return [rowPath isEqualToString:@"/Network"] && GWPathIsNetworkPlace(shownPath);
}

/* A small solid triangle in a flipped view: pointing down when open,
 * right when folded. */
static void FillTriangle(NSRect box, BOOL open)
{
  NSBezierPath *triangle = [NSBezierPath bezierPath];
  CGFloat top = NSMinY(box);
  CGFloat bottom = NSMaxY(box);
  if (open) {
    [triangle moveToPoint:NSMakePoint(NSMinX(box), top)];
    [triangle lineToPoint:NSMakePoint(NSMaxX(box), top)];
    [triangle lineToPoint:NSMakePoint(NSMidX(box), bottom)];
  }
  else {
    [triangle moveToPoint:NSMakePoint(NSMinX(box), top)];
    [triangle lineToPoint:NSMakePoint(NSMaxX(box), NSMidY(box))];
    [triangle lineToPoint:NSMakePoint(NSMinX(box), bottom)];
  }
  [triangle closePath];
  [[NSColor darkGrayColor] set];
  [triangle fill];
}

#pragma mark - Sidebar

@implementation GWSidebar {
  /* Shown rows top to bottom; a section title row has "section". */
  NSArray *_rows;
  /* Titles of folded sections, shared by every window of the session. */
  NSMutableSet *_folded;
  /* The place a drag is over. */
  NSString *_dropPath;
}

static NSMutableSet *FoldedSections(void)
{
  static NSMutableSet *folded;
  if (folded == nil) {
    folded = [NSMutableSet set];
  }
  return folded;
}

- (instancetype)initWithFrame:(NSRect)frame
{
  self = [super initWithFrame:frame];
  if (self != nil) {
    _folded = FoldedSections();
    [self registerForDraggedTypes:@[ NSFilenamesPboardType, NSURLPboardType, NSStringPboardType ]];
    [self rebuild];
    /* (T-036) Listing or unlisting a saved search, and mounting or
     * unmounting a volume, update every sidebar (S-SRCH-505, S-VIEW-313). */
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(rebuildFromNotification:)
                                                 name:GWSidebarSearchesDidChangeNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(rebuildFromNotification:)
                                                 name:GWSidebarVolumesDidChangeNotification
                                               object:nil];
    /* S-NET-114: servers come and go as discovery finds them. */
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(rebuildFromNotification:)
                                                 name:GWNetworkHostsDidChangeNotification
                                               object:nil];
    /* Its pictures are the theme's, fetched once per row (Q-A-0285). */
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(themeDidActivate:)
                                                 name:GSThemeDidActivateNotification
                                               object:nil];
  }
  return self;
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (BOOL)isFlipped
{
  return YES;
}

- (void)rebuildFromNotification:(NSNotification *)notification
{
  [self rebuild];
}

/* On the next turn of the loop, once the icon caches, which observe the
 * same notice, are emptied. */
- (void)themeDidActivate:(NSNotification *)notification
{
  [self performSelector:@selector(rebuild) withObject:nil afterDelay:0];
}

- (void)rebuild
{
  NSMutableArray *rows = [NSMutableArray array];
  for (NSDictionary *section in GWSidebarSections()) {
    NSString *title = [section objectForKey:@"title"];
    [rows addObject:@{ @"title" : title, @"section" : @YES }];
    if (![_folded containsObject:title]) {
      for (NSDictionary *row in [section objectForKey:@"rows"]) {
        NSString *path = [row objectForKey:@"path"];
        NSImage *image = path != nil && [row objectForKey:@"saved"] == nil
                             ? GWPlaceImage(path, RowIconSize)
                             : SavedSearchImage();
        NSMutableDictionary *shown = [row mutableCopy];
        if (image != nil) {
          [shown setObject:image forKey:@"image"];
        }
        [rows addObject:shown];
      }
    }
  }
  _rows = rows;
  [self setNeedsDisplay:YES];
}

- (void)setHighlightedPath:(NSString *)path
{
  /* Told on every change of the window's bars: drawn again only for
   * another path. */
  if (path == _highlightedPath || [path isEqualToString:_highlightedPath]) {
    return;
  }
  _highlightedPath = [path copy];
  [self setNeedsDisplay:YES];
}

- (NSDictionary *)rowAtPoint:(NSPoint)point
{
  NSInteger index = (NSInteger)floor(point.y / RowHeight);
  return index >= 0 && index < (NSInteger)[_rows count] ? [_rows objectAtIndex:(NSUInteger)index]
                                                        : nil;
}

/* The row's box, so the button is found where it is drawn. */
- (NSUInteger)rowIndex:(NSDictionary *)row
{
  return [_rows indexOfObjectIdenticalTo:row];
}

- (NSRect)ejectRectInRow:(NSUInteger)index
{
  CGFloat top = index * RowHeight + (RowHeight - EjectSize) / 2;
  return NSMakeRect(NSWidth([self bounds]) - EjectRightInset, top, EjectSize, EjectSize);
}

- (void)mouseDown:(NSEvent *)event
{
  NSDictionary *row = [self rowAtPoint:[self convertPoint:[event locationInWindow] fromView:nil]];
  if (row == nil) {
    return;
  }
  NSString *title = [row objectForKey:@"title"];
  if ([row objectForKey:@"section"] != nil) {
    if ([_folded containsObject:title]) {
      [_folded removeObject:title];
    }
    else {
      [_folded addObject:title];
    }
    [self rebuild];
  }
  else if ([row objectForKey:@"search"] != nil) {
    [_target
        showSearchFromChrome:GWSidebarBuiltInSearch([row objectForKey:@"search"], [NSDate date])
                       title:title];
  }
  else if ([row objectForKey:@"saved"] != nil) {
    GWOpenSavedSearchItem([GWItem itemAtPath:[row objectForKey:@"path"]]);
  }
  else if ([[row objectForKey:@"eject"] boolValue] &&
           NSPointInRect([self convertPoint:[event locationInWindow] fromView:nil],
                         [self ejectRectInRow:[self rowIndex:row]])) {
    [[NSNotificationCenter defaultCenter]
        postNotificationName:[row objectForKey:@"server"] != nil
                                 ? GWSidebarServerEjectRequestNotification
                                 : GWSidebarEjectRequestNotification
                      object:self
                    userInfo:@{ GWSidebarEjectPathKey : [row objectForKey:@"path"] }];
  }
  else {
    /* Option goes to the same place of the other domain (S-VIEW-363). */
    [_target
        showFolderFromChrome:GWPlaceForOption([row objectForKey:@"path"],
                                              ([event modifierFlags] & NSAlternateKeyMask) != 0)];
  }
}

#pragma mark - Drops

/* The folder of the place row at the drag, nil on a title or a search. */
- (NSString *)placeAtDrag:(id<NSDraggingInfo>)info
{
  NSDictionary *row = [self rowAtPoint:[self convertPoint:[info draggingLocation] fromView:nil]];
  return [row objectForKey:@"saved"] == nil ? [row objectForKey:@"path"] : nil;
}

- (void)setDropPath:(NSString *)path
{
  if (path != _dropPath && ![path isEqualToString:_dropPath]) {
    _dropPath = [path copy];
    [self setNeedsDisplay:YES];
  }
}

- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)info
{
  NSString *path = [self placeAtDrag:info];
  if (path == nil || ![_target respondsToSelector:@selector(dragFromChrome:
                                                                overFolder:inView:rect:)]) {
    [self setDropPath:nil];
    return NSDragOperationNone;
  }
  NSPoint point = [self convertPoint:[info draggingLocation] fromView:nil];
  NSRect row = NSMakeRect(RowIconX, [self rowIndex:[self rowAtPoint:point]] * RowHeight,
                          RowIconSize, RowHeight);
  NSDragOperation operation = [_target dragFromChrome:info overFolder:path inView:self rect:row];
  [self setDropPath:operation != NSDragOperationNone ? path : nil];
  return operation;
}

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)info
{
  return [self draggingUpdated:info];
}

- (void)draggingExited:(id<NSDraggingInfo>)info
{
  [self setDropPath:nil];
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)info
{
  NSString *path = [self placeAtDrag:info];
  [self setDropPath:nil];
  return path != nil && [_target respondsToSelector:@selector(dropFromChrome:intoFolder:)] &&
         [_target dropFromChrome:info intoFolder:path];
}

- (NSMenu *)menuForEvent:(NSEvent *)event
{
  NSDictionary *row = [self rowAtPoint:[self convertPoint:[event locationInWindow] fromView:nil]];
  if ([row objectForKey:@"saved"] == nil) {
    return nil;
  }
  NSMenu *menu = [[NSMenu alloc] initWithTitle:@""];
  NSMenuItem *remove =
      [[NSMenuItem alloc] initWithTitle:GWLocalized(@"Remove from Sidebar", @"context menu item")
                                 action:@selector(removeSavedSearch:)
                          keyEquivalent:@""];
  [remove setTarget:self];
  [remove setRepresentedObject:[row objectForKey:@"path"]];
  [menu addItem:remove];
  return menu;
}

- (NSArray *)rowDescriptions
{
  NSMutableArray *descriptions = [NSMutableArray array];
  NSString *section = nil;
  for (NSDictionary *row in _rows) {
    if ([row objectForKey:@"section"] != nil) {
      section = [row objectForKey:@"title"];
      continue;
    }
    NSMutableDictionary *d = [NSMutableDictionary dictionary];
    [d setObject:section ?: @"" forKey:@"section"];
    [d setObject:[row objectForKey:@"title"] forKey:@"title"];
    if ([row objectForKey:@"path"] != nil) {
      [d setObject:[row objectForKey:@"path"] forKey:@"path"];
    }
    [d setObject:@([[row objectForKey:@"eject"] boolValue]) forKey:@"eject"];
    [descriptions addObject:d];
  }
  return descriptions;
}

- (void)removeSavedSearch:(NSMenuItem *)sender
{
  GWSidebarRemoveSavedSearch([sender representedObject]);
}

- (void)drawRect:(NSRect)dirty
{
  [[NSColor windowBackgroundColor] set];
  NSRectFill(dirty);
  /* Entries use a point less than the path bar, as in the old sidebar. */
  NSDictionary *plain = @{ NSFontAttributeName : [NSFont systemFontOfSize:11] };
  NSDictionary *section = @{
    NSFontAttributeName : [NSFont boldSystemFontOfSize:11],
    NSForegroundColorAttributeName : [NSColor darkGrayColor]
  };
  CGFloat width = NSWidth([self bounds]);
  for (NSUInteger i = 0; i < [_rows count]; i++) {
    NSDictionary *row = [_rows objectAtIndex:i];
    NSRect box = NSMakeRect(0, i * RowHeight, width, RowHeight);
    if (!NSIntersectsRect(box, dirty)) {
      continue;
    }
    NSString *title = [row objectForKey:@"title"];
    if ([row objectForKey:@"section"] != nil) {
      FillTriangle(NSMakeRect(TriangleX, NSMinY(box) + 5, 6, 6), ![_folded containsObject:title]);
      NSSize size = [title sizeWithAttributes:section];
      [title drawAtPoint:NSMakePoint(SectionTitleX, NSMidY(box) - size.height / 2)
          withAttributes:section];
      continue;
    }
    /* (T-036) Only places highlight; saved searches never do (S-SRCH-005). */
    NSString *path = [row objectForKey:@"path"];
    if (path != nil && [row objectForKey:@"saved"] == nil &&
        (GWSidebarRowShows(path, _highlightedPath) || [path isEqualToString:_dropPath])) {
      [[NSColor selectedControlColor] set];
      NSRectFill(box);
    }
    GWDrawImageUpright([row objectForKey:@"image"],
                       NSMakeRect(RowIconX, NSMinY(box) + 2, RowIconSize, RowIconSize), 1.0);
    NSSize size = [title sizeWithAttributes:plain];
    BOOL ejectable = [[row objectForKey:@"eject"] boolValue];
    CGFloat titleRight = ejectable ? NSMinX([self ejectRectInRow:i]) - 2 : width - 4;
    [title drawInRect:NSMakeRect(RowTitleX, NSMidY(box) - size.height / 2, titleRight - RowTitleX,
                                 size.height)
        withAttributes:plain];
    if (ejectable) {
      GWDrawImageUpright([NSImage imageNamed:@"GWToolbarEject"], [self ejectRectInRow:i], 1.0);
    }
  }
}

@end

#pragma mark - Path bar

GWVolume *GWUserVolumeOfPath(NSString *path, NSArray *volumes)
{
  GWVolume *found = nil;
  for (GWVolume *volume in volumes) {
    NSString *root = volume.mountPoint;
    if (volume.userMounted && !volume.ofAnotherUser &&
        ([path isEqualToString:root] || [path hasPrefix:[root stringByAppendingString:@"/"]]) &&
        [root length] > [found.mountPoint length]) {
      found = volume;
    }
  }
  return found;
}

@implementation GWPathBar {
  NSArray *_components; /* {title, path, image, frame} */
  GWItem *_selected;
  /* Where the selected item's part starts, after the folders. */
  CGFloat _itemX;
  /* The item pictures made for the bar, by the picture they copy. */
  NSMutableDictionary *_itemPictures;
}

/* The extension manager is looked up by name, and its notice by its
 * name's text, so the sidebar, which several tests build alone, does not
 * pull the extensions into their link; its header only declares them. */
static NSString *const ExtensionBadgesNotice = @"GWExtensionBadgesDidChangeNotification";

- (instancetype)initWithFrame:(NSRect)frame
{
  self = [super initWithFrame:frame];
  if (self != nil) {
    /* A folder's emblem comes once its extension has looked (S-EXT-027). */
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(extensionBadgesDidChange:)
                                                 name:ExtensionBadgesNotice
                                               object:nil];
    /* Its pictures are the theme's, fetched once per path (Q-A-0285). */
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(themeDidActivate:)
                                                 name:GSThemeDidActivateNotification
                                               object:nil];
  }
  return self;
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)extensionBadgesDidChange:(NSNotification *)note
{
  [self setNeedsDisplay:YES];
}

/* As the sidebar: on the next turn, after the icon caches are emptied. */
- (void)themeDidActivate:(NSNotification *)note
{
  [self performSelector:@selector(fetchPictures) withObject:nil afterDelay:0];
}

/* The same path and item built again, which fetches their pictures. */
- (void)fetchPictures
{
  NSString *path = _path;
  _path = nil;
  _itemPictures = nil;
  if (path != nil) {
    [self setPath:path selectedItem:_selected];
  }
}

- (BOOL)isFlipped
{
  return YES;
}

/* The picture of a selected item at the bar's size.  The item's own
 * picture is shared and may be of another size, so a copy is made, once
 * per picture and not per selection: the toolkit keeps what it made to
 * draw an image with the image. */
- (NSImage *)pictureOfItem:(GWItem *)item
{
  NSImage *source = GWIconForItem(item, PathIconSize);
  if (source == nil) {
    return nil;
  }
  NSValue *key = [NSValue valueWithNonretainedObject:source];
  NSArray *kept = [_itemPictures objectForKey:key];
  if (kept != nil) {
    return [kept objectAtIndex:1];
  }
  NSImage *image = [source copy];
  [image setSize:NSMakeSize(PathIconSize, PathIconSize)];
  if (_itemPictures == nil || [_itemPictures count] >= 64) {
    _itemPictures = [NSMutableDictionary dictionary];
  }
  /* The source is kept with its copy, so its address names it alone. */
  [_itemPictures setObject:@[ source, image ] forKey:key];
  return image;
}

- (NSDictionary *)componentOfItem:(GWItem *)item at:(CGFloat)x
{
  NSString *title = item.displayName;
  NSDictionary *attributes = @{ NSFontAttributeName : PlaceFont() };
  CGFloat width = PathIconSize + PathIconGap + ceil([title sizeWithAttributes:attributes].width);
  NSMutableDictionary *component = [NSMutableDictionary dictionary];
  [component setObject:title forKey:@"title"];
  [component setObject:item.path forKey:@"path"];
  [component setObject:@YES forKey:@"item"];
  [component setObject:[NSValue valueWithRect:NSMakeRect(x, 0, width, NSHeight([self bounds]))]
                forKey:@"frame"];
  NSImage *image = [self pictureOfItem:item];
  if (image != nil) {
    [component setObject:image forKey:@"image"];
  }
  return component;
}

- (void)setPath:(NSString *)path selectedItem:(GWItem *)item
{
  /* Rebuilt only for another folder or item (S-VIEW-311). */
  if ([path isEqualToString:_path] && (item == _selected || [item isEqual:_selected])) {
    return;
  }
  if ([path isEqualToString:_path] && _components != nil) {
    /* Another item of the same folder: the folders stay as they are and
     * only what follows them is made and drawn again. */
    NSMutableArray *components = [_components mutableCopy];
    if ([[components lastObject] objectForKey:@"item"] != nil) {
      [components removeLastObject];
    }
    _selected = item;
    if (item != nil) {
      [components addObject:[self componentOfItem:item at:_itemX]];
    }
    _components = components;
    /* From the separator before the item on. */
    CGFloat from = _itemX - PathSeparatorGap - PathSeparatorWidth - PathComponentGap;
    [self setNeedsDisplayInRect:NSMakeRect(from, 0, NSWidth([self bounds]) - from,
                                           NSHeight([self bounds]))];
    return;
  }
  _path = [path copy];
  _selected = item;
  NSMutableArray *chain = [NSMutableArray array];
  /* On a mounted volume the path starts at the volume (S-VIEW-346). */
  GWVolume *volume = GWUserVolumeOfPath(path, [[GWVolumes systemVolumes] currentVolumes]);
  /* The Network window and its servers start at Network, not where its
   * folder lives (S-NET-110). */
  for (NSString *p = path;[p length] > 0;) {
    [chain insertObject:p atIndex:0];
    if ([p isEqualToString:@"/"] || [p isEqualToString:volume.mountPoint] ||
        GWPathIsNetworkPlace(p)) {
      break;
    }
    p = [p stringByDeletingLastPathComponent];
  }
  NSDictionary *attributes = @{ NSFontAttributeName : PlaceFont() };
  NSMutableArray *components = [NSMutableArray array];
  CGFloat x = PathLeft;
  for (NSString *p in chain) {
    NSString *title = [p isEqualToString:volume.mountPoint] ? volume.name : PlaceTitle(p);
    CGFloat width = PathIconSize + PathIconGap + ceil([title sizeWithAttributes:attributes].width);
    NSMutableDictionary *component = [NSMutableDictionary dictionary];
    [component setObject:title forKey:@"title"];
    [component setObject:p forKey:@"path"];
    [component setObject:[NSValue valueWithRect:NSMakeRect(x, 0, width, NSHeight([self bounds]))]
                  forKey:@"frame"];
    NSImage *image = GWPlaceImage(p, PathIconSize);
    if (image != nil) {
      [component setObject:image forKey:@"image"];
    }
    [components addObject:component];
    x += width + PathSeparatorGap + PathSeparatorWidth + PathComponentGap;
  }
  _itemX = x;
  if (item != nil) {
    [components addObject:[self componentOfItem:item at:x]];
  }
  _components = components;
  [self setNeedsDisplay:YES];
}

- (NSArray *)componentDescriptions
{
  NSMutableArray *descriptions = [NSMutableArray array];
  for (NSDictionary *component in _components) {
    [descriptions addObject:@{
      @"title" : [component objectForKey:@"title"],
      @"path" : [component objectForKey:@"path"],
      @"item" : [component objectForKey:@"item"] ?: @NO,
      @"frame" : [component objectForKey:@"frame"]
    }];
  }
  return descriptions;
}

- (void)mouseDown:(NSEvent *)event
{
  NSPoint point = [self convertPoint:[event locationInWindow] fromView:nil];
  for (NSDictionary *component in _components) {
    if (NSPointInRect(point, [[component objectForKey:@"frame"] rectValue]) &&
        [component objectForKey:@"item"] == nil) {
      [_target showFolderFromChrome:[component objectForKey:@"path"]];
      return;
    }
  }
}

- (void)drawRect:(NSRect)dirty
{
  [[NSColor windowBackgroundColor] set];
  NSRectFill(dirty);
  [[NSColor colorWithCalibratedWhite:0.66 alpha:1] set];
  NSRectFill(NSMakeRect(0, 0, NSWidth([self bounds]), 1));
  [[NSColor colorWithCalibratedWhite:0.855 alpha:1] set];
  NSRectFill(NSMakeRect(0, NSHeight([self bounds]) - 1, NSWidth([self bounds]), 1));
  NSDictionary *attributes = @{ NSFontAttributeName : PlaceFont() };
  /* The components sit two points above the middle, as in the old bar. */
  CGFloat middle = floor(NSHeight([self bounds]) / 2) - 2;
  for (NSDictionary *component in _components) {
    NSRect frame = [[component objectForKey:@"frame"] rectValue];
    /* A part outside what is drawn again, its separator included, is left. */
    if (NSMaxX(frame) + PathSeparatorGap + PathSeparatorWidth < NSMinX(dirty) ||
        NSMinX(frame) > NSMaxX(dirty)) {
      continue;
    }
    NSRect icon =
        NSMakeRect(NSMinX(frame), middle - PathIconSize / 2 + 1, PathIconSize, PathIconSize);
    GWDrawImageUpright([component objectForKey:@"image"], icon, 1.0);
    /* A working tree's folder wears its emblem here too, as in the old
     * bar (S-EXT-029). */
    [(GWExtensionsManager *)[NSClassFromString(@"GWExtensionsManager") sharedManager]
        drawBadgesForPath:[component objectForKey:@"path"]
               inIconRect:icon
                  flipped:YES];
    NSString *title = [component objectForKey:@"title"];
    NSSize size = [title sizeWithAttributes:attributes];
    [title drawAtPoint:NSMakePoint(NSMinX(frame) + PathIconSize + PathIconGap,
                                   middle - floor(size.height / 2))
        withAttributes:attributes];
    if (component != [_components lastObject]) {
      FillTriangle(NSMakeRect(NSMaxX(frame) + PathSeparatorGap, middle - 3, PathSeparatorWidth, 7),
                   NO);
    }
  }
}

@end
