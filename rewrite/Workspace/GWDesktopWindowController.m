/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDesktopWindowController.h"
#import "GWAlert.h"
#import "GWAliasCommands.h"
#import "GWCommandTable.h"
#import "GWDesktopArea.h"
#import "GWDiskImageOpen.h"
#import "GWDiskRename.h"
#import "GWExtensionsManager.h"
#import "GWImageWriteOperation.h"
#import "GWInteractionRules.h"
#import "GWLauncher.h"
#import "GWLocalization.h"
#import "GWLookInsidePanel.h"
#import "GWOpenWith.h"
#import "GWOperations.h"
#import "GWOperationsQuestion.h"
#import "GWSavedSearchCommands.h"
#import "GWSidebar.h"
#import "GWViewerEffects.h"
#import "GWViewerWindowController.h"
#import "GWViewerWindowRules.h"
#import "GWVolumePictures.h"
#import <GNUstepGUI/GSTheme.h>
#import <GWPlatform/GWPlatform.h>

#include <unistd.h>

NSString *const GWDockReservationDidChangeNotification = @"GWDockReservationDidChange";
NSString *const GWDockEdgeKey = @"edge";
NSString *const GWDockThicknessKey = @"thickness";

/* The strip the menu bar takes at the top of the primary monitor. */
static const CGFloat MenuBarHeight = 22;
/* (T-039) The icon size of a desktop with no stored view options. */
/* Position writes are gathered for this long (S-DESK-022). */
static const NSTimeInterval PositionWriteDelay = 0.35;
/* A screen change is laid out once the backend has settled (S-DESK-012). */
static const NSTimeInterval ScreenSettleDelay = 0.5;

static NSString *const DesktopInfoKey = @"desktopinfo";

#pragma mark - Disks

/* A disk on the desktop: the root or a mounted volume, named by its label
 * and drawn with a disk's picture (S-DESK-016, S-DESK-017). */
@interface GWDesktopVolumeItem : GWItem <GWItemPicture>
- (instancetype)initWithMountPoint:(NSString *)path name:(NSString *)name;
@end

@implementation GWDesktopVolumeItem {
  NSString *_mountPoint;
  NSString *_volumeName;
}

- (instancetype)initWithMountPoint:(NSString *)path name:(NSString *)name
{
  NSString *key = [@"volume:" stringByAppendingString:path];
  self = [super initWithFolder:[path stringByDeletingLastPathComponent]
                          name:[path lastPathComponent]
                          kind:GWItemKindFolder
                      identity:[GWItemIdentity identityWithName:key]];
  if (self != nil) {
    _mountPoint = [path copy];
    _volumeName = [name copy];
    /* A disk is renamed through its own tool, never as a file. */
    self.nameLocked = YES;
  }
  return self;
}

- (NSString *)name
{
  return _volumeName;
}

- (NSString *)displayName
{
  return _volumeName;
}

- (NSString *)path
{
  return _mountPoint;
}

- (NSString *)kindDescription
{
  return GWLocalized(@"Volume", @"kind of a disk");
}

- (NSImage *)itemPicture
{
  /* (T-039) The system disk is a hard disk, not a computer (S-DESK-016);
   * so is every volume that is no disc and no share. */
  NSImage *picture = [_mountPoint isEqualToString:@"/"] ? GWThemeHardDiskPicture() : nil;
  /* A disc and a share wear the application's own pictures (S-DESK-050). */
  picture = picture ?: GWVolumePictureForPath(_mountPoint);
  return picture ?: [[NSWorkspace sharedWorkspace] iconForFile:_mountPoint];
}

@end

#pragma mark - Window

/* The desktop window takes the keyboard for its icons, and a click on it
 * makes Workspace the active application; focus that arrives because a
 * folder window went away does not (S-DESK-004). */
@interface GWDesktopWindow : NSWindow
@end

@implementation GWDesktopWindow

- (BOOL)canBecomeKeyWindow
{
  return YES;
}

- (BOOL)canBecomeMainWindow
{
  return NO;
}

- (void)sendEvent:(NSEvent *)event
{
  if (GWDesktopEventActivates([event type], [NSApp isActive])) {
    [NSApp activateIgnoringOtherApps:YES];
  }
  /* The window lies at the desktop level, where the toolkit leaves a click
   * from making it key; without a key window no menu command finds the
   * desktop's icons. */
  if (GWDesktopEventReportsFrontmost([event type])) {
    if (![self isKeyWindow]) {
      [self makeKeyWindow];
    }
    /* The window manager names the frontmost application, whose menus the
     * menu bar shows, and it never sees a press on the desktop: focus alone
     * left the menus of the application in front before.  The toolkit can
     * still believe it is active then, so every press is reported. */
    [[GWWindowServer sharedServer]
        activateApplicationWithPid:[[NSProcessInfo processInfo] processIdentifier]];
  }
  [super sendEvent:event];
}

@end

#pragma mark - Controller

@interface GWDesktopWindowController () <GWCollectionOwner, GWIconLayoutDelegate,
                                         GWFolderModelObserver>
@end

@implementation GWDesktopWindowController {
  NSString *_folder;
  GWFolderModel *_model;
  GWFolderViewState *_state;
  GWDesktopLayout *_layout;
  GWMonitors *_monitors;
  /* The scale factor last laid out with (S-DESK-009). */
  double _scale;
  GWVolumes *_volumes;
  NSArray *_volumeItems;
  /* Places of disks moved by hand; disks have no file in the folder to
   * keep them with. */
  NSMutableDictionary *_diskPlaces;
  /* Names whose grid place is held while the set of items changes. */
  NSMutableSet *_keptNames;
  /* Names a drop placed that its operation has not brought yet. */
  NSMutableSet *_awaitedNames;
  GWScreenEdge _dockEdge;
  CGFloat _dockThickness;
  NSDictionary *_backgroundInfo;
  BOOL _propertiesWritten;
}

- (instancetype)init
{
  self = [super initWithWindow:nil];
  if (self == nil) {
    return nil;
  }
  _folder = [NSHomeDirectory() stringByAppendingPathComponent:@"Desktop"];
  _diskPlaces = [NSMutableDictionary dictionary];
  _keptNames = [NSMutableSet set];
  _awaitedNames = [NSMutableSet set];
  _dockEdge = GWScreenEdgeBottom;
  _volumeItems = @[];
  _scale = [[GWSettings sharedSettings] scaleFactor];
  _monitors = [[GWMonitors alloc] initWithWindowServer:[GWWindowServer sharedServer]];
  [[GWWindowServer sharedServer]
      setApplicationActivationMessage:GWDesktopActivateApplicationMessage];
  /* A content rectangle has its place in device pixels and its size in
   * points (S-PLAT-206).  Given the screen's pixels as points, the window
   * was born larger than the screen and kept a minimum size one pixel
   * larger than the screen at a scale of 2. */
  NSRect frame = [self screenFrame];
  CGFloat scale = [[NSScreen mainScreen] userSpaceScaleFactor];
  NSRect content =
      NSMakeRect(NSMinX(frame), NSMinY(frame), NSWidth(frame) / scale, NSHeight(frame) / scale);
  GWDesktopWindow *window = [[GWDesktopWindow alloc] initWithContentRect:content
                                                               styleMask:NSBorderlessWindowMask
                                                                 backing:NSBackingStoreBuffered
                                                                   defer:NO];
  [window setReleasedWhenClosed:NO];
  [window setTitle:@"Desktop"];
  /* Not in the Window menu: that lists the folder windows. */
  [window setExcludedFromWindowsMenu:YES];
  [window setLevel:NSDesktopWindowLevel];
  [window setDelegate:self];
  [window setHasShadow:NO];
  [self setWindow:window];

  _layout = [[GWDesktopLayout alloc] initWithFrame:[[window contentView] bounds]];
  [_layout setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
  _collection = [[GWItemCollectionController alloc] init];
  _collection.owner = self;
  _collection.layout = _layout;
  _layout.collection = _collection;
  _layout.delegate = self;
  [window setContentView:_layout];
  [window makeFirstResponder:_layout];

  _model = [GWFolderModel modelForPath:_folder];
  [_model addObserver:self];
  _state = [[GWFolderViewState alloc] initWithFolder:_folder spatial:YES defaults:nil];
  [self applyIconOptions];
  [self readBackground];
  [self startVolumes];
  [self layOutScreen];

  NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
  [center addObserver:self
             selector:@selector(dockReservationChanged:)
                 name:GWDockReservationDidChangeNotification
               object:nil];
  [center addObserver:self
             selector:@selector(defaultsChanged:)
                 name:NSUserDefaultsDidChangeNotification
               object:nil];
  /* The Icons preferences announce the app's icon size here at once, the
   * defaults notice follows only when the defaults are next saved. */
  [center addObserver:self
             selector:@selector(settingChanged:)
                 name:GWSettingsDidChangeNotification
               object:nil];
  [center addObserver:self
             selector:@selector(screenChanged:)
                 name:NSApplicationDidChangeScreenParametersNotification
               object:nil];
  /* A disk renamed in its Info window shows its new name at once
   * (S-PLAT-611). */
  [center addObserver:self
             selector:@selector(diskDidRename:)
                 name:GWDiskDidRenameNotification
               object:nil];
  [center addObserver:self
             selector:@selector(diskWillRename:)
                 name:GWDiskWillRenameNotification
               object:nil];
  /* The eject button of a sidebar row ejects like the disk's icon does
   * (S-VIEW-372). */
  [center addObserver:self
             selector:@selector(sidebarEjectRequested:)
                 name:GWSidebarEjectRequestNotification
               object:nil];
  [self touch];
  return self;
}

- (void)sidebarEjectRequested:(NSNotification *)note
{
  [self ejectPaths:@[ [[note userInfo] objectForKey:GWSidebarEjectPathKey] ]];
}

/* A disk unmounted to write its label goes away for a moment: no
 * removal alert (S-PLAT-611). */
- (void)diskWillRename:(NSNotification *)note
{
  [_volumes.removals noteUserUnmountOfPath:[[note userInfo] objectForKey:@"path"] at:[NSDate date]];
}

- (void)diskDidRename:(NSNotification *)note
{
  NSDictionary *info = [note userInfo];
  if ([info objectForKey:@"newPath"] != nil) {
    [_volumes noteVolumeAtPath:[info objectForKey:@"newPath"]
                     renamedTo:[info objectForKey:@"name"]];
  }
  [self takeVolumes:[_volumes currentVolumes]];
  [self reloadItems];
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver:self];
  [_model removeObserver:self];
  [_volumes stopWatching];
}

- (void)touch
{
  _lastActivity = [NSDate date];
}

- (void)showDesktop
{
  [[self window] orderBack:nil];
  [self writeWindowProperties];
}

/* The type and the process id are written once the X window exists, after
 * the first order-front (S-DESK-002). */
- (void)writeWindowProperties
{
  if (_propertiesWritten) {
    return;
  }
  GWWindowServer *server = [GWWindowServer sharedServer];
  GWWindowID xid = [server windowIDForWindow:[self window]];
  if (xid == 0) {
    return;
  }
  [server setType:GWWindowTypeDesktop forWindow:xid];
  [server setPid:(int)getpid() forWindow:xid];
  _propertiesWritten = YES;
}

#pragma mark - Geometry

/* The whole screen from the X server, the toolkit's list as a fallback
 * (S-DESK-001). */
- (NSRect)screenFrame
{
  [_monitors refresh];
  NSRect frame = [_monitors desktopScreenFrame];
  if (NSIsEmptyRect(frame)) {
    frame = [[NSScreen mainScreen] frame];
  }
  return frame;
}

/* A screen rectangle (device pixels) in the layout's coordinates (points,
 * origin top left); the toolkit knows the window's scale (S-PLAT-206). */
- (NSRect)localRectForScreenRect:(NSRect)rect
{
  return [_layout convertRect:[[self window] convertRectFromScreen:rect] fromView:nil];
}

/* The primary monitor without the menu bar and the Dock's edge (S-DESK-011). */
- (NSRect)primaryUsableArea
{
  NSRect primary = [_monitors primaryScreenFrame];
  if (NSIsEmptyRect(primary)) {
    primary = [[self window] frame];
  }
  NSRect area = [self localRectForScreenRect:primary];
  return GWDesktopUsableArea(area, MenuBarHeight, _dockEdge, _dockThickness);
}

/* The primary usable area and the other monitors, where a stored place may
 * be (S-VIEW-033). */
- (NSRect)placeArea
{
  NSRect area = [self primaryUsableArea];
  for (NSValue *monitor in _layout.monitorRects) {
    if (!NSIntersectsRect([monitor rectValue], area)) {
      area = NSUnionRect(area, [monitor rectValue]);
    }
  }
  return area;
}

/* The usable area without the grid margins (S-DESK-011). */
- (NSRect)iconArea
{
  return GWDesktopIconArea([self primaryUsableArea]);
}

- (void)layOutScreen
{
  NSRect frame = [self screenFrame];
  if (!NSEqualRects(frame, [[self window] frame])) {
    [[self window] setFrame:frame display:NO];
  }
  NSMutableArray *monitors = [NSMutableArray array];
  for (NSValue *root in [_monitors monitors]) {
    NSRect screen = [_monitors screenRectForRootRect:[root rectValue]];
    [monitors addObject:[NSValue valueWithRect:[self localRectForScreenRect:screen]]];
  }
  if ([monitors count] == 0) {
    /* The screen list and the server disagree: one monitor (S-DESK-028). */
    [monitors addObject:[NSValue valueWithRect:[_layout bounds]]];
  }
  _layout.monitorRects = monitors;
  [_layout setIconArea:[self iconArea]];
  _layout.usableArea = [self placeArea];
  [_layout setFrame:[[[self window] contentView] bounds]];
  [_layout tileForVisibleSize:[_layout bounds].size];
  [self reloadItems];
}

- (void)screenChanged:(NSNotification *)note
{
  /* The grid follows the screen: held places would stay behind. */
  NSMutableDictionary *places = [_layout.storedPlaces mutableCopy];
  [places removeObjectsForKeys:[_keptNames allObjects]];
  _layout.storedPlaces = places;
  [_keptNames removeAllObjects];
  [NSObject cancelPreviousPerformRequestsWithTarget:self
                                           selector:@selector(layOutScreen)
                                             object:nil];
  [self performSelector:@selector(layOutScreen) withObject:nil afterDelay:ScreenSettleDelay];
}

- (void)dockReservationChanged:(NSNotification *)note
{
  GWScreenEdge edge = (GWScreenEdge)[[[note userInfo] objectForKey:GWDockEdgeKey] integerValue];
  CGFloat thickness = [[[note userInfo] objectForKey:GWDockThicknessKey] doubleValue];
  if (edge == _dockEdge && thickness == _dockThickness) {
    return;
  }
  _dockEdge = edge;
  _dockThickness = thickness;
  [self layOutScreen];
}

#pragma mark - Settings

/* The Desktop folder's own size, the desktopinfo default's before the
 * folder has a store, else the app's (S-DESK-024). */
- (CGFloat)chosenIconSize
{
  NSString *icons = GWViewRecordIcons;
  CGFloat own = [_state hasStoredOption:@"iconSize" ofRecord:icons]
                    ? [[_state option:@"iconSize" ofRecord:icons] doubleValue]
                    : 0;
  NSDictionary *info = _state.hasStoredState ? nil
                                             : [[NSUserDefaults standardUserDefaults]
                                                   dictionaryForKey:DesktopInfoKey];
  return GWDesktopIconSize(own, info, [[GWSettings sharedSettings] iconSize]);
}

/* The Desktop folder's own store first, the desktopinfo default for the
 * time before it has one (S-DESK-024). */
- (void)applyIconOptions
{
  NSDictionary *info = [[NSUserDefaults standardUserDefaults] dictionaryForKey:DesktopInfoKey];
  NSString *icons = GWViewRecordIcons;
  CGFloat textSize = [[_state option:@"textSize" ofRecord:icons] doubleValue];
  if (!_state.hasStoredState && [info objectForKey:@"labeltxtsize"] != nil) {
    textSize = [[info objectForKey:@"labeltxtsize"] doubleValue];
  }
  _layout.iconSize = [self chosenIconSize];
  _layout.textSize = textSize >= 8 ? textSize : 12;
  _layout.gridSpacing = [[_state option:@"gridSpacing" ofRecord:icons] doubleValue];
  _layout.labelOnRight = ![[_state option:@"labelOnBottom" ofRecord:icons] boolValue];
  if (!_state.hasStoredState) {
    _layout.labelOnRight = [[info objectForKey:@"iconposition"] integerValue] == 1;
  }
  _layout.showItemInfo = [[_state option:@"showItemInfo" ofRecord:icons] boolValue];
  [self applyStoredPlaces:_state.iconPositions];
}

/* The app's icon size, moved in the Icons preferences or written by
 * another tool, shows at once.  Stored places keep their cells: each takes
 * the same cell of the new grid, so larger icons never overlap and a
 * column that no longer fits goes on in the next, in the same order; the
 * new places are written, so they hold after a restart (S-DESK-024). */
- (void)followIconSize
{
  CGFloat size = [self chosenIconSize];
  if (size == _layout.iconSize) {
    return;
  }
  NSDictionary *stored = _layout.storedPlaces;
  NSDictionary *shown = [_layout shownPlaces];
  NSMutableDictionary *held = [NSMutableDictionary dictionary];
  for (NSString *name in stored) {
    NSValue *place = [shown objectForKey:name];
    if (place != nil) {
      [held setObject:place forKey:name];
    }
  }
  NSDictionary *cells = GWDesktopCellsOfPlaces(held, _layout.grid);
  _layout.iconSize = size;
  /* Lays the grid out at the new size before its cells are asked for. */
  [_layout reloadItems];
  if ([held count] > 0) {
    NSMutableDictionary *places = [stored mutableCopy];
    [places removeObjectsForKeys:[held allKeys]];
    [places addEntriesFromDictionary:GWDesktopPlacesOfCells(cells, _layout.grid)];
    _layout.storedPlaces = places;
    [_layout reloadItems];
    [self scheduleWrite];
  }
  [self touch];
}

- (void)settingChanged:(NSNotification *)note
{
  if ([[[note userInfo] objectForKey:GWSettingsKeyKey] isEqual:@"iconsize"]) {
    [self followIconSize];
  }
}

- (void)applyStoredPlaces:(NSDictionary *)stored
{
  /* (0, 0) and (-1, -1), which mean "none" (S-DESK-021), lie outside the
   * usable area and so take grid places like any unreachable one (S-VIEW-033). */
  NSMutableDictionary *places = [stored mutableCopy] ?: [NSMutableDictionary dictionary];
  [places addEntriesFromDictionary:_diskPlaces];
  _layout.storedPlaces = places;
}

/* The background (S-DESK-027, S-DESK-029), followed at once when another
 * tool changes it. */
- (void)readBackground
{
  /* The stored record over the defaults, so a removed key falls back. */
  NSDictionary *info =
      [GWPreferencesDescriptions desktopBackgroundIn:[NSUserDefaults standardUserDefaults]];
  if ([info isEqual:_backgroundInfo]) {
    return;
  }
  _backgroundInfo = [info copy];
  _layout.backgroundColor = GWBackgroundColorFromRecord([info objectForKey:@"backcolor"]);
  NSString *path = [info objectForKey:@"imagepath"];
  NSImage *picture = nil;
  if ([[info objectForKey:@"usebackimage"] boolValue] && [path isKindOfClass:[NSString class]]) {
    picture = [[NSImage alloc] initWithContentsOfFile:path];
  }
  _layout.pictureStyle = (GWBackgroundStyle)[[info objectForKey:@"imagestyle"] integerValue];
  _layout.picture = picture;
  [self touch];
}

- (void)defaultsChanged:(NSNotification *)note
{
  [self readBackground];
  /* Another tool's write arrives only as a defaults notice. */
  [self followIconSize];
  /* (T-035) A changed scale factor is laid out at once, not at the next
   * start (S-DESK-009). */
  double scale = [[GWSettings sharedSettings] scaleFactor];
  if (fabs(scale - _scale) > 0.001) {
    _scale = scale;
    [self screenChanged:nil];
  }
}

#pragma mark - Items

- (void)startVolumes
{
  _volumes = [GWVolumes systemVolumes];
  [self takeVolumes:[_volumes currentVolumes]];
  __weak GWDesktopWindowController *weakSelf = self;
  [_volumes startWatching:^(GWVolumeChanges *changes, NSArray *volumes) {
    [weakSelf volumesChanged:changes volumes:volumes];
  }];
}

/* The root first, then the volumes a user mounts: removable disks,
 * images and network shares, but none a program keeps under a dot folder
 * for itself (S-DESK-016). */
- (void)takeVolumes:(NSArray *)volumes
{
  NSMutableArray *items = [NSMutableArray array];
  [items addObject:[[GWDesktopVolumeItem alloc] initWithMountPoint:@"/" name:GWSystemDiskTitle()]];
  for (GWVolume *volume in volumes) {
    if (volume.userMounted && !volume.hidden) {
      [items addObject:[[GWDesktopVolumeItem alloc] initWithMountPoint:volume.mountPoint
                                                                  name:volume.name]];
    }
  }
  _volumeItems = items;
}

- (void)volumesChanged:(GWVolumeChanges *)changes volumes:(NSArray *)volumes
{
  [self takeVolumes:volumes];
  [self reloadItems];
  NSArray *gone = [changes.disappeared valueForKey:@"mountPoint"];
  [[NSNotificationCenter defaultCenter] postNotificationName:GWSidebarVolumesDidChangeNotification
                                                      object:nil
                                                    userInfo:@{GWSidebarVolumesGoneKey : gone}];
  for (GWVolume *gone in changes.disappeared) {
    if (!(gone.removable || gone.kind == GWVolumeKindImage)) {
      continue;
    }
    /* An announced removal is silent; network shares come and go
     * (S-DESK-043).  The alert waits until the watcher's call is over. */
    if (![_volumes.removals takeExpectedRemovalOfPath:gone.mountPoint at:[NSDate date]]) {
      [self performSelector:@selector(warnRemoval:) withObject:gone.name afterDelay:0];
    }
  }
}

- (void)warnRemoval:(NSString *)name
{
  GWShowAlert(GWLocalized(@"Volume Removed Unexpectedly", @"alert title"),
              GWRemovalWarningText(name));
}

- (BOOL)isDisk:(GWItem *)item
{
  return [item isKindOfClass:[GWDesktopVolumeItem class]];
}

- (NSArray *)fileItems
{
  return _model.items ?: @[];
}

- (void)reloadItems
{
  NSArray *items = [_volumeItems arrayByAddingObjectsFromArray:[self fileItems]];
  _layout.storedPlaces = GWDesktopKeptPlaces(_layout.storedPlaces, [_layout shownPlaces],
                                             [items valueForKey:@"name"], _keptNames);
  _collection.items = items;
  [_layout reloadItems];
  /* Dropped files that arrive after the write scheduled at the drop ran are
   * written too (S-DESK-022). */
  if ([GWDesktopTakeArrivals(_awaitedNames, [[self fileItems] valueForKey:@"name"]) count] > 0) {
    [self scheduleWrite];
  }
  [self touch];
}

- (void)folderModel:(GWFolderModel *)model didChange:(GWFolderChange *)change
{
  if (model == _model) {
    [self reloadItems];
  }
}

#pragma mark - Positions

- (void)iconLayoutDidMoveItems
{
  [self scheduleWrite];
}

- (void)scheduleWrite
{
  [NSObject cancelPreviousPerformRequestsWithTarget:self
                                           selector:@selector(writePositions)
                                             object:nil];
  [self performSelector:@selector(writePositions) withObject:nil afterDelay:PositionWriteDelay];
}

/* One writer for every position change, files to the folder's store and
 * disks kept in memory (S-DESK-022). */
- (void)writePositions
{
  NSDictionary *shown = [_layout shownPlaces];
  NSMutableDictionary *files = [NSMutableDictionary dictionary];
  NSSet *diskNames = [NSSet setWithArray:[_volumeItems valueForKey:@"name"]];
  for (NSString *name in shown) {
    if ([diskNames containsObject:name]) {
      [_diskPlaces setObject:[shown objectForKey:name] forKey:name];
    }
    else if ([_model itemNamed:name] != nil) {
      [files setObject:[shown objectForKey:name] forKey:name];
    }
  }
  [_state setIconPositions:files];
  [_state saveWithBarSnapshot:@{}];
  [self touch];
}

#pragma mark - Collection owner

- (BOOL)collectionOpenItems:(NSArray *)items
{
  BOOL committed = YES;
  /* An alias opens its original (S-ALIAS-204). */
  items = GWItemsOpeningAliases(items);
  for (GWItem *item in items) {
    if (GWOpenSavedSearchItem(item)) {
      continue;
    }
    /* (T-035) A disk image is attached and opened (S-PLAT-609). */
    if (GWOpenDiskImageItem(item)) {
      continue;
    }
    /* An archive is extracted beside itself (S-OPS-702). */
    if (GWOpenArchiveItem(item)) {
      continue;
    }
    if (item.kind == GWItemKindFolder && ![GWOperations isPackage:item.path]) {
      /* The window grows from the icon acted on, for this open only
       * (S-VIEW-339). */
      [GWViewerEffects armBirthFromScreenRect:[self screenRectOfPart:GWItemPartIcon forItem:item]];
      [_desktopOwner desktopOpenFolder:item.path];
      [GWViewerEffects disarmBirth];
    }
    else if (![GWOpenWith openPath:item.path]) {
      committed = NO;
    }
  }
  return committed;
}

- (void)collectionSelectionDidChange
{
  [self touch];
}

- (NSArray *)selectedFiles
{
  NSMutableArray *files = [NSMutableArray array];
  for (GWItem *item in [_collection selectedItems]) {
    if (![self isDisk:item]) {
      [files addObject:item];
    }
  }
  return files;
}

- (NSArray *)selectedDisks
{
  NSMutableArray *disks = [NSMutableArray array];
  for (GWItem *item in [_collection selectedItems]) {
    if ([self isDisk:item]) {
      [disks addObject:item];
    }
  }
  return disks;
}

/* The menus of folder windows, with the desktop's additions (S-DESK-030,
 * S-DESK-034). */
- (NSMenu *)collectionMenuForItems:(NSArray *)items
{
  NSMenu *menu = [[NSMenu alloc] initWithTitle:@""];
  NSArray *paths;
  /* The items of the old application's menus, in its order (see
   * GWCommandTable). */
  if (items == nil) {
    paths = @[
      @"File > New Folder", @"File > Open in Terminal", @"File > Get Info", @"-", @"Edit > Paste",
      @"-", @"View > Clean Up", @"View > Clean Up By"
    ];
  }
  else if ([[self selectedFiles] count] == 0) {
    NSMutableArray *list = [NSMutableArray arrayWithArray:@[
      @"File > Open", @"File > Open in Terminal", @"-", @"File > Eject", @"-", @"File > Get Info",
      @"File > Look Inside", @"-", @"Edit > Copy"
    ]];
    /* S-ISO-501: between Eject and Get Info, as the old application has it. */
    if ([self formattableVolume] != nil) {
      [list insertObjects:@[ @"-", @"Format Disk" ]
                atIndexes:[NSIndexSet indexSetWithIndexesInRange:NSMakeRange(4, 2)]];
    }
    paths = list;
  }
  else {
    NSArray *files = [self selectedFiles];
    GWItem *first = [files firstObject];
    NSMutableArray *list = [NSMutableArray arrayWithArray:@[
      @"File > Open", @"Open With", @"File > Open in Terminal", @"-", @"File > Move to Trash", @"-",
      @"File > Get Info", @"File > Duplicate", @"File > Make Alias", @"File > Look Inside", @"-",
      @"Edit > Copy", @"Edit > Cut", @"-", @"File > Label"
    ]];
    [list replaceObjectsInRange:NSMakeRange([list indexOfObject:@"File > Duplicate"], 0)
           withObjectsFromArray:[[self selectedDisks] count] == 0
                                    ? GWArchiveMenuPaths(files, first.name)
                                    : @[ [GWCommandTable compressTitleForCount:[files count]
                                                                     firstName:first.name] ]];
    if ([self validateAction:@selector(showOriginal:)]) {
      [list insertObject:@"File > Show Original"
                 atIndex:[list indexOfObject:@"File > Look Inside"]];
    }
    if ([[self selectedDisks] count] > 0) {
      [list addObjectsFromArray:@[ @"-", @"File > Eject" ]];
    }
    paths = list;
  }
  for (NSString *path in paths) {
    if ([path isEqualToString:@"-"]) {
      [menu addItem:(NSMenuItem *)[NSMenuItem separatorItem]];
      continue;
    }
    if ([path isEqualToString:@"Format Disk"]) {
      NSMenuItem *format =
          [[NSMenuItem alloc] initWithTitle:GWLocalized(@"Format Disk...", @"desktop menu item")
                                     action:@selector(formatDisk:)
                              keyEquivalent:@""];
      [format setTarget:self];
      [menu addItem:format];
      continue;
    }
    if ([path isEqualToString:@"Open With"]) {
      NSMenuItem *openWith =
          [GWOpenWith menuItemForPaths:[[self selectedFiles] valueForKey:@"path"]];
      if (openWith != nil) {
        [menu addItem:openWith];
      }
      continue;
    }
    NSMenuItem *item = [path hasPrefix:@"Compress"]
                           ? [GWCommandTable itemForPath:@"File > Compress" title:path]
                           : [GWCommandTable itemForPath:path title:nil];
    if (item == nil) {
      continue;
    }
    [item setTarget:self];
    for (NSMenuItem *sub in [[item submenu] itemArray]) {
      [sub setTarget:self];
    }
    [menu addItem:item];
  }
  if (items == nil) {
    [menu addItem:(NSMenuItem *)[NSMenuItem separatorItem]];
    if ([self backgroundPreferencesPath] != nil) {
      NSMenuItem *background = [[NSMenuItem alloc]
          initWithTitle:GWLocalized(@"Change Desktop Background...", @"desktop menu item")
                 action:@selector(changeDesktopBackground:)
          keyEquivalent:@""];
      [background setTarget:self];
      [menu addItem:background];
    }
    /* The application's own preferences, which the delegate shows. */
    NSMenuItem *preferences = [[NSMenuItem alloc]
        initWithTitle:GWLocalized(@"Workspace Preferences", @"desktop menu item")
               action:@selector(showPreferences:)
        keyEquivalent:@""];
    [preferences setTarget:[NSApp delegate]];
    [menu addItem:preferences];
  }
  /* Extensions add to the menu of the selected files (S-EXT-020). */
  if (items != nil) {
    [[GWExtensionsManager sharedManager] appendItemsToMenu:menu forPaths:[self selectedItemPaths]];
  }
  return menu;
}

- (NSString *)collectionFolderPath
{
  return _folder;
}

- (void)collectionMoveItems:(NSArray *)items by:(NSSize)offset
{
  [_layout moveItems:items by:offset];
}

- (void)collectionWillReceiveNames:(NSArray *)names atPoint:(NSPoint)point
{
  [_layout expectNames:names atPoint:point];
  [_awaitedNames addObjectsFromArray:names];
  [self scheduleWrite];
}

#pragma mark - Test protocol geometry

- (id<GWLayoutView>)layout
{
  return _layout;
}

- (NSArray *)protocolItems
{
  return _collection.items;
}

- (NSRect)screenRectOfPart:(GWItemPart)part forItem:(GWItem *)item
{
  NSRect local = [_layout rectOfPart:part forItem:item];
  if (NSIsEmptyRect(local)) {
    return NSZeroRect;
  }
  return [[self window] convertRectToScreen:[_layout convertRect:local toView:nil]];
}

- (BOOL)closeTargetWindowIsShown
{
  return [[self window] isVisible];
}

- (NSRect)iconScreenRectOfItem:(GWItem *)item
{
  return [self screenRectOfPart:GWItemPartIcon forItem:item];
}

- (BOOL)itemIsVisible:(GWItem *)item
{
  return NSIntersectsRect([_layout rectOfPart:GWItemPartWhole forItem:item], [_layout bounds]);
}

- (NSArray *)selectedPaths
{
  return [[_collection selectedItems] valueForKey:@"path"];
}

- (BOOL)hasSelectedPaths
{
  return [_collection hasSelectedItems];
}

- (NSString *)selectItemsNamed:(NSArray *)names
{
  NSMutableArray *items = [NSMutableArray array];
  for (NSString *name in names) {
    GWItem *item = [_collection itemNamed:name];
    if (item == nil) {
      return name;
    }
    [items addObject:item];
  }
  [_collection selectItems:items];
  [_desktopOwner desktopDidBecomeActive];
  return nil;
}

- (void)selectResultNames:(NSArray *)names
{
  [_model reload];
  [self reloadItems];
  NSMutableArray *items = [NSMutableArray array];
  for (NSString *name in names) {
    GWItem *item = [_collection itemNamed:name];
    if (item != nil) {
      [items addObject:item];
    }
  }
  [_collection selectItems:items];
}

- (NSPoint)documentPointForScreenPoint:(NSPoint)point
{
  return [_layout convertPoint:[[self window] convertScreenToBase:point] fromView:nil];
}

#pragma mark - Presses that put a Dock stack away

- (void)stackPutAwayByPressAt:(NSPoint)point window:(NSWindow *)window takesPointerIn:(NSRect)area
{
  NSMutableArray *frames = [NSMutableArray array];
  /* Windows of ours the pointer goes through, by ignoring it or beside the
   * part that takes it, are passed over in the window server's check,
   * which sees every mapped window. */
  NSMutableArray *passedOver = [NSMutableArray array];
  GWWindowServer *server = [GWWindowServer sharedServer];
  for (NSWindow *each in [NSApp windows]) {
    if (each == [self window] || ![each isVisible]) {
      continue;
    }
    if ([each ignoresMouseEvents] || (each == window && !NSPointInRect(point, area))) {
      GWWindowID xid = [server windowIDForWindow:each];
      if (xid != 0) {
        [passedOver addObject:@(xid)];
      }
      continue;
    }
    [frames addObject:[NSValue valueWithRect:[each frame]]];
  }
  BOOL foreign = [server pointerIsOverForeignWindowOfPid:getpid() skipping:passedOver];
  BOOL icon = [_layout itemAtPoint:[self documentPointForScreenPoint:point]] != nil;
  if (GWDesktopStackPressClearsSelection(point, frames, foreign, icon, [_collection isRenaming])) {
    [_collection.selection clear];
  }
}

- (NSView *)dropView
{
  return _layout;
}

#pragma mark - Validation

- (BOOL)validateAction:(SEL)action
{
  /* A selected disk enables every command a file does, as in the old
   * application (S-DESK-039); a label then marks only files. */
  if (sel_isEqual(action, @selector(copy:)) || sel_isEqual(action, @selector(cut:)) ||
      sel_isEqual(action, @selector(duplicate:)) || sel_isEqual(action, @selector(moveToTrash:)) ||
      sel_isEqual(action, @selector(compress:)) ||
      sel_isEqual(action, @selector(deleteImmediately:))) {
    return [_collection hasSelectedItems];
  }
  /* One archive, never a disk (S-OPS-702). */
  if (sel_isEqual(action, @selector(extract:)) || sel_isEqual(action, @selector(mountArchive:))) {
    NSArray *files = [self selectedFiles];
    GWItem *only =
        [files count] == 1 && [[self selectedDisks] count] == 0 ? [files firstObject] : nil;
    return GWIsExtractableItem(only) &&
           (sel_isEqual(action, @selector(extract:)) || GWIsMountableArchivePath(only.path));
  }
  /* Look Inside is always on offer, as in a folder window (S-LOOK-011). */
  if (sel_isEqual(action, @selector(setLabel:)) || sel_isEqual(action, @selector(find:)) ||
      sel_isEqual(action, @selector(lookInside:))) {
    return YES;
  }
  if (sel_isEqual(action, @selector(closeViewerWindow:))) {
    return [self closeWindowTarget] != nil;
  }
  if (sel_isEqual(action, @selector(openSelection:))) {
    return [[_collection selectedItems] count] > 0;
  }
  if (sel_isEqual(action, @selector(eject:))) {
    return [[self selectedDisks] count] > 0;
  }
  if (sel_isEqual(action, @selector(openAsFolder:))) {
    /* One folder or disk, as in a folder window. */
    return [_collection pathOfOnlySelectedFolder] != nil;
  }
  if (sel_isEqual(action, @selector(makeAlias:))) {
    /* The alias of a disk goes beside it, where the engine asks to
     * authenticate when it must. */
    return
        [[self selectedDisks] count] > 0 || ([[self selectedFiles] count] > 0 && _model.takesItems);
  }
  if (sel_isEqual(action, @selector(showOriginal:))) {
    NSArray *files = [self selectedFiles];
    return [files count] == 1 && [[files firstObject] isAlias];
  }
  if (sel_isEqual(action, @selector(paste:))) {
    /* Only with something cut or copied to put here, as in the old
     * application. */
    return [GWOperations hasPasteContent] && _model.takesItems;
  }
  if (sel_isEqual(action, @selector(newFolder:))) {
    return _model.takesItems;
  }
  return [self respondsToSelector:action];
}

- (BOOL)validateMenuItem:(NSMenuItem *)item
{
  if (sel_isEqual([item action], @selector(compress:))) {
    [item setTitle:[GWCommandTable
                       compressTitleForCount:_collection.selection.count
                                   firstName:[[[[_collection selectedItemsUpTo:1] firstObject] path]
                                                 lastPathComponent]]];
  }
  return [self validateAction:[item action]];
}

#pragma mark - Commands

/* The Desktop itself is never closed; with it key, Close Window closes the
 * frontmost folder window instead, as in the old application (S-DESK-034). */
- (NSWindow *)frontmostViewerWindow
{
  for (NSWindow *window in [NSApp orderedWindows]) {
    if ([window isVisible] && [[window delegate] isKindOfClass:[GWViewerWindowController class]]) {
      return window;
    }
  }
  return nil;
}

/* The commands reach the Desktop whenever it is main or was clicked last,
 * also while another window such as Preferences is key. */
- (NSWindow *)closeWindowTarget
{
  return GWDesktopCloseWindowTarget([NSApp keyWindow], [self window], [self frontmostViewerWindow]);
}

- (void)closeViewerWindow:(id)sender
{
  [[self closeWindowTarget] performClose:sender];
}

- (void)openSelection:(id)sender
{
  [_collection openItems:[_collection selectedItems]];
}

- (void)openAsFolder:(id)sender
{
  [_desktopOwner desktopOpenFolder:[_collection pathOfOnlySelectedFolder]];
}

- (NSArray *)selectedFilePaths
{
  return [[self selectedFiles] valueForKey:@"path"];
}

/* The disks too: what Duplicate, Compress, Make Alias and the extensions act
 * on, as in folder windows. */
- (NSArray *)selectedItemPaths
{
  return [[_collection selectedItems] valueForKey:@"path"];
}

- (void)newFolder:(id)sender
{
  /* The engine makes the folder; it is selected for renaming once it is
   * there. */
  __weak GWDesktopWindowController *weakSelf = self;
  [[GWOperations sharedOperations] newFolderIn:_folder
                                    completion:^(NSString *created) {
                                      [weakSelf selectNewFolder:created];
                                    }];
}

- (void)selectNewFolder:(NSString *)created
{
  if (created == nil) {
    return;
  }
  [_model reload];
  [self reloadItems];
  GWItem *item = [_collection itemNamed:[created lastPathComponent]];
  if (item != nil) {
    [_collection selectItems:@[ item ]];
    [_collection beginRenameOfItem:item];
  }
}

- (void)duplicate:(id)sender
{
  [[GWOperations sharedOperations] duplicatePaths:[self selectedItemPaths]];
}

/* For the context menu of an icon; the menu bar's Look Inside goes through
 * the application. */
- (void)lookInside:(id)sender
{
  [[GWLookInsidePanel sharedPreviewPanel] toggleForCollection:_collection sender:sender];
}

- (void)moveToTrash:(id)sender
{
  /* Disks are never moved by a file command (S-DESK-039). */
  [[GWOperations sharedOperations] trashPaths:[self selectedFilePaths]];
}

- (void)deleteImmediately:(id)sender
{
  /* Disks are never deleted by a file command (S-DESK-039). */
  [[GWOperations sharedOperations] deletePaths:[self selectedFilePaths]];
}

- (void)compress:(id)sender
{
  [GWOperations compressPaths:[self selectedItemPaths]];
}

- (void)extract:(id)sender
{
  [GWOperations extractPaths:[self selectedItemPaths]];
}

- (void)mountArchive:(id)sender
{
  GWMountArchiveAtPath([[self selectedItemPaths] firstObject]);
}

- (void)setLabel:(id)sender
{
  for (GWItem *item in [self selectedFiles]) {
    if ([GWOperations setLabel:(GWLabel)[sender tag] ofPath:item.path]) {
      item.label = (GWLabel)[sender tag];
    }
  }
  [_layout refreshSelection];
}

- (void)cut:(id)sender
{
  [[GWCutSet sharedCutSet] setPaths:[NSSet setWithArray:[self selectedFilePaths]]];
}

- (void)find:(id)sender
{
  [_desktopOwner desktopFindInFolder:_folder];
}

- (void)copy:(id)sender
{
  NSPasteboard *board = [NSPasteboard generalPasteboard];
  [board declareTypes:@[ NSFilenamesPboardType ] owner:nil];
  [board setPropertyList:[[_collection selectedItems] valueForKey:@"path"]
                 forType:NSFilenamesPboardType];
  [[GWCutSet sharedCutSet] clear];
}

- (void)paste:(id)sender
{
  NSArray *cut = [[GWCutSet sharedCutSet] takePathsForPasteInto:_folder];
  GWOperations *operations = [GWOperations sharedOperations];
  if (cut != nil) {
    if ([cut count] > 0) {
      [operations transferPaths:cut toFolder:_folder operation:NSDragOperationMove error:NULL];
    }
    return;
  }
  NSArray *paths = [[NSPasteboard generalPasteboard] propertyListForType:NSFilenamesPboardType];
  [operations transferPaths:paths toFolder:_folder operation:NSDragOperationCopy error:NULL];
}

- (void)selectAll:(id)sender
{
  [_collection.selection selectAll];
}

/* Clean Up keeps the disks first, the root before the others (S-VIEW-021). */
- (void)placeCleanUp:(NSArray *)others
{
  NSArray *order = GWDesktopCleanUpOrder(_volumeItems, others, ^BOOL(id disk) {
    return [[disk path] isEqualToString:@"/"];
  });
  [_diskPlaces removeAllObjects];
  [_layout placeOnGridInOrder:order];
  [self writePositions];
}

- (void)cleanUp:(id)sender
{
  NSMutableArray *others = [NSMutableArray array];
  for (GWItem *item in [_layout displayedItems]) {
    if (![self isDisk:item]) {
      [others addObject:item];
    }
  }
  /* In name order (S-VIEW-019): the order on screen would reshuffle. */
  [self placeCleanUp:GWSortedItems(others, GWSortByName, YES)];
}

- (void)cleanUpBy:(id)sender
{
  [self placeCleanUp:GWSortedItems([self fileItems], (GWSortKey)[sender tag], YES)];
}

/* The one selected disk when it may be formatted (S-ISO-501), else nil. */
- (GWVolume *)formattableVolume
{
  NSArray *disks = [self selectedDisks];
  GWVolume *volume = [disks count] == 1 ? [_volumes volumeAtPath:[[disks firstObject] path]] : nil;
  return GWVolumeCanBeFormatted(volume) ? volume : nil;
}

- (void)formatDisk:(id)sender
{
  GWVolume *volume = [self formattableVolume];
  if (volume != nil) {
    [GWImageWriter formatVolume:volume volumes:_volumes];
  }
}

- (void)eject:(id)sender
{
  [self ejectPaths:[[self selectedDisks] valueForKey:@"path"]];
}

/* The root is never ejected; other disks of the list are not touched by
 * the refusal (S-DESK-035).  Also the end of a drop of disks on the
 * Trash (S-DOCK-040). */
- (void)ejectPaths:(NSArray *)paths
{
  for (NSString *path in paths) {
    if ([path isEqualToString:@"/"]) {
      GWShowAlert(GWLocalized(@"Eject", @"alert title"),
                  GWRootEjectRefusalText(GWSystemDiskTitle()));
      continue;
    }
    GWVolume *volume = [_volumes volumeAtPath:path];
    if (volume != nil) {
      [NSThread detachNewThreadSelector:@selector(ejectInBackground:)
                               toTarget:self
                             withObject:volume];
    }
  }
}

/* Unmounting runs tools and waits for them, so it stays off the main
 * thread; the answer comes back to it. */
- (void)ejectInBackground:(GWVolume *)volume
{
  @autoreleasepool {
    NSString *message = nil;
    GWUnmountStatus status = [_volumes ejectVolume:volume error:&message];
    NSString *why = status == GWUnmountDone ? nil : GWEjectFailureText(status, message);
    if (why != nil) {
      NSDictionary *result = @{ @"name" : volume.name ?: @"", @"message" : why };
      [self performSelectorOnMainThread:@selector(ejectFailed:) withObject:result waitUntilDone:NO];
    }
  }
}

- (void)ejectFailed:(NSDictionary *)result
{
  /* Queued, not run from this main thread performer: a modal loop started
   * here can open while the main thread waits for a Distributed Objects
   * reply, and holds that reply back until the alert is closed. */
  [GWOperationsQuestion tellTitle:[NSString stringWithFormat:@"\"%@\" could not be ejected.",
                                                             [result objectForKey:@"name"]]
                             text:[result objectForKey:@"message"]];
}

- (NSString *)backgroundPreferencesPath
{
  NSArray *candidates = @[
    @"/System/Library/Bundles/SystemPreferences/Desktop.prefPane",
    @"/System/Applications/SystemPreferences.app"
  ];
  for (NSString *path in candidates) {
    if ([[NSFileManager defaultManager] fileExistsAtPath:path]) {
      return path;
    }
  }
  return nil;
}

- (void)changeDesktopBackground:(id)sender
{
  NSString *path = [self backgroundPreferencesPath];
  if (path != nil) {
    [GWLauncher openFile:path];
  }
}

#pragma mark - Window delegate

- (void)windowDidBecomeKey:(NSNotification *)note
{
  [_desktopOwner desktopDidBecomeActive];
  [_layout refreshSelection];
}

- (void)windowDidResignKey:(NSNotification *)note
{
  [_layout refreshSelection];
}

@end
