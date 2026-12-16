/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWDockWindowController.h"
#import "GWDesktopWindowController.h"
#import "GWDockTile.h"
#import "GWOperations.h"
#import <GWCore/GWCore.h>
#import <GWPlatform/GWPlatform.h>

#include <errno.h>
#include <signal.h>
#include <unistd.h>

/* Tile metrics in points (S-DOCK-008). */
static const CGFloat RestIcon = 48;
static const CGFloat SmallestIcon = 16;
static const CGFloat IconStep = 4;
static const CGFloat Pad = 4;
static const CGFloat DotSpace = 6;
static const CGFloat DividerLength = 12;
/* Magnification (S-DOCK-048 to S-DOCK-052). */
static const CGFloat DefaultLargeIcon = 96;
static const CGFloat LargestIcon = 128;
static const CGFloat Spread = 3;
static const NSTimeInterval EaseTime = 0.2;
static const NSTimeInterval FrameInterval = 1.0 / 30;
static const NSTimeInterval SlowReadInterval = 0.25;
static const CGFloat NearDistance = 120;
/* A launch that never reports stops bouncing (S-DOCK-023). */
static const NSTimeInterval LaunchTimeout = 30;
static const NSTimeInterval BouncePeriod = 0.9;
static const CGFloat BounceHeight = 14;
/* How often the processes of running tiles are checked as a fallback. */
static const NSTimeInterval LivenessInterval = 1.0;
static const CGFloat DragThreshold = 4;

/* Defaults keys (S-DOCK-003, S-DOCK-006, S-DOCK-017, S-DOCK-031, S-DOCK-048). */
static NSString *const PositionKey = @"dockposition";
static NSString *const HiddenKey = @"hidedock";
static NSString *const MagnifyKey = @"dockmagnification";
static NSString *const LargeSizeKey = @"docklargesize";
static NSString *const SingleClickKey = @"singleclicklaunch";
static NSString *const StyleKey = @"dockstyle";
static NSString *const ApplicationsKey = @"applications";
static NSString *const FoldersKey = @"folders";

/* Whether pid is a live process and not a zombie waiting to be reaped. */
static BOOL ProcessIsAlive(int pid)
{
  if (pid <= 0 || (kill(pid, 0) != 0 && errno == ESRCH)) {
    return NO;
  }
  NSString *stat =
      [NSString stringWithContentsOfFile:[NSString stringWithFormat:@"/proc/%d/stat", pid]
                                encoding:NSUTF8StringEncoding
                                   error:NULL];
  NSRange close = [stat rangeOfString:@")" options:NSBackwardsSearch];
  if (close.location != NSNotFound && close.location + 2 < [stat length]) {
    return [stat characterAtIndex:close.location + 2] != 'Z';
  }
  return YES;
}

static BOOL IsApplicationPath(NSString *path)
{
  BOOL folder = NO;
  return [[path pathExtension] isEqualToString:@"app"] &&
         [[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&folder] && folder;
}

static BOOL IsPlainFolder(NSString *path)
{
  BOOL folder = NO;
  return [[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&folder] && folder &&
         ![GWOperations isPackage:path];
}

#pragma mark - Window and view

/* Never key or main: a click on the Dock leaves the focus where it is
 * (S-DOCK-001). */
@interface GWDockPanel : NSPanel
@end

@implementation GWDockPanel

- (BOOL)canBecomeKeyWindow
{
  return NO;
}

- (BOOL)canBecomeMainWindow
{
  return NO;
}

@end

@class GWDockView;

@interface GWDockWindowController ()
- (void)drawTilesInView:(GWDockView *)view dirty:(NSRect)dirty;
- (void)pressAt:(NSPoint)point;
- (void)dragTo:(NSPoint)point;
- (void)releaseAt:(NSPoint)point clicks:(NSInteger)clicks;
- (NSMenu *)menuAt:(NSPoint)point;
- (NSDragOperation)dropOperation:(id<NSDraggingInfo>)info;
- (BOOL)performDrop:(id<NSDraggingInfo>)info;
@end

@interface GWDockView : NSView
@property (nonatomic, weak) GWDockWindowController *controller;
@end

@implementation GWDockView

- (instancetype)initWithFrame:(NSRect)frame
{
  self = [super initWithFrame:frame];
  if (self != nil) {
    [self registerForDraggedTypes:@[ NSFilenamesPboardType ]];
  }
  return self;
}

- (BOOL)isOpaque
{
  return NO;
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event
{
  return YES;
}

- (void)drawRect:(NSRect)dirty
{
  [_controller drawTilesInView:self dirty:dirty];
}

- (NSPoint)localPoint:(NSEvent *)event
{
  return [self convertPoint:[event locationInWindow] fromView:nil];
}

- (void)mouseDown:(NSEvent *)event
{
  [_controller pressAt:[self localPoint:event]];
}

- (void)mouseDragged:(NSEvent *)event
{
  [_controller dragTo:[self localPoint:event]];
}

- (void)mouseUp:(NSEvent *)event
{
  [_controller releaseAt:[self localPoint:event] clicks:[event clickCount]];
}

- (NSMenu *)menuForEvent:(NSEvent *)event
{
  return [_controller menuAt:[self localPoint:event]];
}

- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)info
{
  return [_controller dropOperation:info];
}

- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)info
{
  return [_controller dropOperation:info];
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)info
{
  return [_controller performDrop:info];
}

@end

#pragma mark - Controller

@interface GWDockWindowController () <GWFolderModelObserver>
@end

@implementation GWDockWindowController {
  GWDockView *_view;
  NSMutableArray *_tiles;
  GWMonitors *_monitors;
  GWFolderModel *_trashModel;

  /* Settings as last applied. */
  GWScreenEdge _edge;
  BOOL _hidden;
  BOOL _magnify;
  CGFloat _largeIcon;

  /* Geometry in window coordinates. */
  CGFloat _icon;
  NSRect _monitor;
  NSMutableArray *_restFrames;
  NSMutableArray *_frames;
  CGFloat _dividerAlong;
  BOOL _shown;

  /* Magnification. */
  NSTimer *_timer;
  CGFloat _progress;
  CGFloat _pointerAlong;
  BOOL _armed;
  NSPoint _lastPointer;
  NSTimeInterval _lastRead;
  BOOL _readSoon;
  NSTimeInterval _lastTick;
  NSTimeInterval _lastLiveness;
  NSRect _inputRect;

  /* A press on a tile, until it is a click or a drag. */
  GWDockTile *_pressed;
  NSPoint _pressPoint;
  BOOL _dragging;
}

- (instancetype)init
{
  self = [super initWithWindow:nil];
  if (self == nil) {
    return nil;
  }
  _tiles = [NSMutableArray array];
  _restFrames = [NSMutableArray array];
  _frames = [NSMutableArray array];
  _edge = GWScreenEdgeBottom;
  double scale = [[GWSettings sharedSettings] scaleFactor];
  _monitors = [[GWMonitors alloc] initWithWindowServer:[GWWindowServer sharedServer]
                                                 scale:scale > 0 ? scale : 1.0];
  GWDockPanel *panel = [[GWDockPanel alloc] initWithContentRect:NSMakeRect(0, 0, 100, 60)
                                                      styleMask:NSBorderlessWindowMask
                                                        backing:NSBackingStoreBuffered
                                                          defer:NO];
  [panel setReleasedWhenClosed:NO];
  [panel setTitle:@"Dock"];
  [panel setHidesOnDeactivate:NO];
  [panel setFloatingPanel:YES];
  [panel setHasShadow:NO];
  [panel setOpaque:NO];
  [panel setBackgroundColor:[NSColor clearColor]];
  _view = [[GWDockView alloc] initWithFrame:[[panel contentView] bounds]];
  _view.controller = self;
  [_view setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
  [panel setContentView:_view];
  [self setWindow:panel];

  [self readSettings];
  [self buildTiles];
  [self adoptRunningApplications];

  NSString *trash = [[GWTrash defaultTrash] path];
  _trashModel = [GWFolderModel modelForPath:trash];
  [_trashModel addObserver:self];
  [self updateTrashImage];

  NSNotificationCenter *workspace = [[NSWorkspace sharedWorkspace] notificationCenter];
  [workspace addObserver:self
                selector:@selector(applicationDidLaunch:)
                    name:NSWorkspaceDidLaunchApplicationNotification
                  object:nil];
  [workspace addObserver:self
                selector:@selector(applicationDidTerminate:)
                    name:NSWorkspaceDidTerminateApplicationNotification
                  object:nil];
  NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
  [center addObserver:self
             selector:@selector(defaultsChanged:)
                 name:NSUserDefaultsDidChangeNotification
               object:nil];
  [center addObserver:self
             selector:@selector(screenChanged:)
                 name:NSApplicationDidChangeScreenParametersNotification
               object:nil];
  [self touch];
  return self;
}

- (void)dealloc
{
  [_timer invalidate];
  [_trashModel removeObserver:self];
  [[[NSWorkspace sharedWorkspace] notificationCenter] removeObserver:self];
  [[NSNotificationCenter defaultCenter] removeObserver:self];
}

- (void)touch
{
  _lastActivity = [NSDate date];
}

#pragma mark - Settings

- (void)readSettings
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  id position = [defaults objectForKey:PositionKey];
  if (position != nil) {
    /* The stored codes never change; an unknown one leaves the edge
     * (S-DOCK-003). */
    switch ([position integerValue]) {
      case 0:
        _edge = GWScreenEdgeLeft;
        break;
      case 1:
        _edge = GWScreenEdgeRight;
        break;
      case 2:
        _edge = GWScreenEdgeBottom;
        break;
      default:
        break;
    }
  }
  else {
    _edge = GWScreenEdgeRight;
  }
  _hidden = [defaults boolForKey:HiddenKey];
  _magnify = [defaults objectForKey:MagnifyKey] == nil || [defaults boolForKey:MagnifyKey];
  id large = [defaults objectForKey:LargeSizeKey];
  _largeIcon = large != nil ? MIN([large doubleValue], LargestIcon) : DefaultLargeIcon;
}

/* Another tool, the preferences or the divider menu changed a setting: it
 * is applied at once, and only a real change re-lays out (S-DOCK-006). */
- (void)defaultsChanged:(NSNotification *)note
{
  GWScreenEdge edge = _edge;
  BOOL hidden = _hidden, magnify = _magnify;
  CGFloat large = _largeIcon;
  [self readSettings];
  if (edge != _edge || hidden != _hidden || magnify != _magnify || large != _largeIcon) {
    _progress = 0;
    _armed = NO;
    [self layOut];
    [self show];
  }
}

- (void)screenChanged:(NSNotification *)note
{
  [self layOut];
}

- (BOOL)singleClickLaunches
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  return [defaults objectForKey:SingleClickKey] == nil || [defaults boolForKey:SingleClickKey];
}

- (NSInteger)style
{
  NSInteger style = [[NSUserDefaults standardUserDefaults] integerForKey:StyleKey];
  /* An unknown value is Classic (S-DOCK-053). */
  return (style >= 0 && style <= 2) ? style : 0;
}

#pragma mark - Tiles and persistence

- (NSImage *)imageForTile:(GWDockTile *)tile
{
  switch (tile.kind) {
    case GWDockTileWorkspace:
      return [NSApp applicationIconImage];
    case GWDockTileTrash:
      return [NSImage imageNamed:[[GWTrash defaultTrash] isEmpty] ? @"common_RecyclerEmpty"
                                                                  : @"common_RecyclerFull"];
    default:
      return tile.path != nil ? [[NSWorkspace sharedWorkspace] iconForFile:tile.path] : nil;
  }
}

- (NSString *)pathForApplicationNamed:(NSString *)name
{
  NSString *path = [[NSWorkspace sharedWorkspace] fullPathForApplication:name];
  return IsApplicationPath(path) ? path : nil;
}

/* Kept applications by position, then kept folders (S-DOCK-017,
 * S-DOCK-019).  Entries that find no application are dropped and the
 * stored list is rewritten without them. */
- (void)buildTiles
{
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  GWDockTile *workspace = [[GWDockTile alloc] initWithKind:GWDockTileWorkspace
                                                      name:@"Workspace"
                                                      path:[[NSBundle mainBundle] bundlePath]];
  [workspace handleLaunchEvent:GWLaunchEventDidLaunch];
  [_tiles addObject:workspace];

  NSDictionary *stored = [defaults dictionaryForKey:ApplicationsKey];
  NSArray *keys = [[stored allKeys] sortedArrayUsingComparator:^NSComparisonResult(id a, id b) {
    NSInteger x = [a integerValue], y = [b integerValue];
    return x < y ? NSOrderedAscending : (x > y ? NSOrderedDescending : NSOrderedSame);
  }];
  BOOL dropped = NO;
  for (NSString *key in keys) {
    id entry = [stored objectForKey:key];
    NSString *name = nil, *path = nil;
    if ([entry isKindOfClass:[NSDictionary class]]) {
      name = [entry objectForKey:@"name"];
      path = [entry objectForKey:@"path"];
    }
    else if ([entry isKindOfClass:[NSString class]]) {
      name = entry;
    }
    if (!IsApplicationPath(path)) {
      path = name != nil ? [self pathForApplicationNamed:name] : nil;
    }
    if (path == nil || [self applicationTileFor:name path:path] != nil) {
      dropped = YES;
      continue;
    }
    if (name == nil) {
      name = [[path lastPathComponent] stringByDeletingPathExtension];
    }
    GWDockTile *tile = [[GWDockTile alloc] initWithKind:GWDockTileApplication name:name path:path];
    tile.pinned = YES;
    [_tiles addObject:tile];
  }
  for (id path in [defaults arrayForKey:FoldersKey]) {
    if ([path isKindOfClass:[NSString class]] && IsPlainFolder(path)) {
      GWDockTile *tile = [[GWDockTile alloc] initWithKind:GWDockTileFolder
                                                     name:[path lastPathComponent]
                                                     path:path];
      tile.pinned = YES;
      [_tiles addObject:tile];
    }
    else {
      dropped = YES;
    }
  }
  [_tiles addObject:[[GWDockTile alloc] initWithKind:GWDockTileTrash
                                                name:@"Trash"
                                                path:[[GWTrash defaultTrash] path]]];
  for (GWDockTile *tile in _tiles) {
    tile.image = [self imageForTile:tile];
  }
  if (dropped) {
    [self saveConfiguration];
  }
}

/* Saved at once after every change, never at quit; only the keys of the
 * configuration are written (S-DOCK-018). */
- (void)saveConfiguration
{
  NSMutableDictionary *applications = [NSMutableDictionary dictionary];
  NSMutableArray *folders = [NSMutableArray array];
  NSUInteger position = 0;
  for (GWDockTile *tile in _tiles) {
    if (tile.kind == GWDockTileApplication && tile.pinned) {
      [applications setObject:@{ @"name" : tile.name, @"path" : tile.path ?: @"" }
                       forKey:[NSString stringWithFormat:@"%lu", (unsigned long)position++]];
    }
    else if (tile.kind == GWDockTileFolder && tile.pinned) {
      [folders addObject:tile.path];
    }
  }
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  if ([applications count] > 0) {
    [defaults setObject:applications forKey:ApplicationsKey];
  }
  else {
    [defaults removeObjectForKey:ApplicationsKey];
  }
  [defaults setObject:folders forKey:FoldersKey];
  [defaults synchronize];
}

- (GWDockTile *)applicationTileFor:(NSString *)name path:(NSString *)path
{
  for (GWDockTile *tile in _tiles) {
    if ([tile matchesApplicationName:name path:path]) {
      return tile;
    }
  }
  return nil;
}

- (GWDockTile *)tileWithPid:(int)pid
{
  for (GWDockTile *tile in _tiles) {
    if (tile.kind == GWDockTileApplication && pid > 0 && tile.pid == pid) {
      return tile;
    }
  }
  return nil;
}

/* The index after the last application tile, where the divider is. */
- (NSUInteger)applicationSectionEnd
{
  NSUInteger end = 1;
  for (NSUInteger i = 0; i < [_tiles count]; i++) {
    if ([(GWDockTile *)[_tiles objectAtIndex:i] kind] == GWDockTileApplication) {
      end = i + 1;
    }
  }
  return end;
}

- (NSUInteger)folderSectionEnd
{
  return [_tiles count] - 1;
}

- (void)tilesChanged
{
  [self layOut];
  [_view setNeedsDisplay:YES];
  [self touch];
}

- (void)updateTrashImage
{
  GWDockTile *trash = [_tiles lastObject];
  trash.image = [self imageForTile:trash];
  [_view setNeedsDisplay:YES];
}

- (void)folderModel:(GWFolderModel *)model didChange:(GWFolderChange *)change
{
  [self updateTrashImage];
}

#pragma mark - Running applications

/* Workspace itself, tools without a bundle and applications that ask for
 * no icon get no tile (S-DOCK-012). */
- (BOOL)wantsTileForPath:(NSString *)path pid:(int)pid
{
  if (pid == (int)getpid() || ![[path pathExtension] isEqualToString:@"app"]) {
    return NO;
  }
  if ([[[path lastPathComponent] stringByDeletingPathExtension]
          isEqualToString:[[NSProcessInfo processInfo] processName]]) {
    return NO;
  }
  NSString *identifier =
      [[[NSBundle bundleWithPath:path] infoDictionary] objectForKey:@"CFBundleIdentifier"];
  if (identifier != nil) {
    NSDictionary *domain =
        [[NSUserDefaults standardUserDefaults] persistentDomainForName:identifier];
    if ([[domain objectForKey:@"GSSuppressAppIcon"] boolValue]) {
      return NO;
    }
  }
  return YES;
}

/* A launch notice, or an application found running at start-up
 * (S-DOCK-028, S-DOCK-029).  One tile per application (S-DOCK-014). */
- (void)noteLaunchOf:(NSString *)name path:(NSString *)path pid:(int)pid
{
  if (![self wantsTileForPath:path pid:pid]) {
    return;
  }
  if (name == nil) {
    name = [[path lastPathComponent] stringByDeletingPathExtension];
  }
  GWDockTile *tile = [self applicationTileFor:name path:path];
  if (tile == nil) {
    /* A newly started application goes after the last application. */
    tile = [[GWDockTile alloc] initWithKind:GWDockTileApplication name:name path:path];
    tile.image = [self imageForTile:tile];
    [_tiles insertObject:tile atIndex:[self applicationSectionEnd]];
  }
  /* The process of the launch is recorded only when none is known
   * (S-DOCK-022). */
  if (tile.pid == 0 && pid > 0) {
    tile.pid = pid;
    __weak GWDockWindowController *weakSelf = self;
    tile.processWatch = [GWProcessWatch watchProcess:pid
                                             handler:^(int ended) {
                                               [weakSelf processEnded:ended];
                                             }];
  }
  [tile handleLaunchEvent:GWLaunchEventDidLaunch];
  [self tilesChanged];
}

- (void)applicationDidLaunch:(NSNotification *)note
{
  NSDictionary *info = [note userInfo];
  [self noteLaunchOf:[info objectForKey:@"NSApplicationName"]
                path:[info objectForKey:@"NSApplicationPath"]
                 pid:[[info objectForKey:@"NSApplicationProcessIdentifier"] intValue]];
}

- (void)applicationDidTerminate:(NSNotification *)note
{
  NSDictionary *info = [note userInfo];
  int pid = [[info objectForKey:@"NSApplicationProcessIdentifier"] intValue];
  GWDockTile *tile = [self tileWithPid:pid];
  if (tile == nil && pid == 0) {
    tile = [self applicationTileFor:[info objectForKey:@"NSApplicationName"]
                               path:[info objectForKey:@"NSApplicationPath"]];
  }
  [self applicationEnded:tile];
}

- (void)processEnded:(int)pid
{
  [self applicationEnded:[self tileWithPid:pid]];
}

/* Every way an application ends is handled once: the first one moves the
 * tile to idle and the others find nothing to do (S-DOCK-027). */
- (void)applicationEnded:(GWDockTile *)tile
{
  if (tile == nil || tile.launchState == GWLaunchStateIdle) {
    return;
  }
  [tile handleLaunchEvent:GWLaunchEventEnded];
  if (!tile.pinned) {
    [_tiles removeObjectIdenticalTo:tile];
  }
  [self tilesChanged];
}

- (void)adoptRunningApplications
{
  for (NSDictionary *info in [[NSWorkspace sharedWorkspace] launchedApplications]) {
    [self noteLaunchOf:[info objectForKey:@"NSApplicationName"]
                  path:[info objectForKey:@"NSApplicationPath"]
                   pid:[[info objectForKey:@"NSApplicationProcessIdentifier"] intValue]];
  }
}

/* The exit watch is the primary source; this catches a process whose end
 * no watch reported, and a launch that never came (S-DOCK-023). */
- (void)checkLiveness:(NSTimeInterval)now
{
  if (now - _lastLiveness < LivenessInterval) {
    return;
  }
  _lastLiveness = now;
  for (GWDockTile *tile in [_tiles copy]) {
    if (tile.kind != GWDockTileApplication) {
      continue;
    }
    if (tile.launchState == GWLaunchStateRunning && tile.pid > 0 && !ProcessIsAlive(tile.pid)) {
      [self applicationEnded:tile];
    }
    else if (tile.launchState == GWLaunchStateLaunching &&
             -[tile.launchStarted timeIntervalSinceNow] > LaunchTimeout) {
      [self applicationEnded:tile];
    }
  }
}

#pragma mark - Launching

- (void)activateTile:(GWDockTile *)tile
{
  switch (tile.kind) {
    case GWDockTileWorkspace:
      [_dockOwner dockOpenFolder:@"/"];
      return;
    case GWDockTileTrash:
    case GWDockTileFolder:
      [_dockOwner dockOpenFolder:tile.path];
      return;
    case GWDockTileApplication:
      break;
  }
  if (tile.launchState == GWLaunchStateLaunching) {
    return;
  }
  BOOL wasRunning = tile.running;
  [tile handleLaunchEvent:GWLaunchEventRequest];
  [self tilesChanged];
  [self ensureTimer];
  /* After this pass, so the bounce shows before the launch work. */
  [self performSelector:wasRunning ? @selector(bringToFront:) : @selector(launch:)
             withObject:tile
             afterDelay:0];
}

- (void)launch:(GWDockTile *)tile
{
  NSString *target = tile.path ?: tile.name;
  if (![[NSWorkspace sharedWorkspace] launchApplication:target]) {
    [self applicationEnded:tile];
  }
}

/* A running application comes to the front; the workspace activates the
 * copy that runs and starts no second one (S-DOCK-014). */
- (void)bringToFront:(GWDockTile *)tile
{
  NSRunningApplication *running =
      tile.pid > 0 ? [NSRunningApplication runningApplicationWithProcessIdentifier:tile.pid] : nil;
  if (running == nil || ![running activateWithOptions:NSApplicationActivateIgnoringOtherApps]) {
    [[NSWorkspace sharedWorkspace] launchApplication:tile.path ?: tile.name];
  }
}

#pragma mark - Geometry

/* The length of the screen along the bar. */
- (CGFloat)monitorLength
{
  return _edge == GWScreenEdgeBottom ? NSWidth(_monitor) : NSHeight(_monitor);
}

- (CGFloat)room
{
  return _magnify && _largeIcon > _icon ? _largeIcon - _icon : 0;
}

- (CGFloat)restThickness
{
  return _icon + 2 * Pad + DotSpace;
}

- (NSRect)windowFrame
{
  CGFloat thickness = [self restThickness] + [self room];
  switch (_edge) {
    case GWScreenEdgeLeft:
      return NSMakeRect(NSMinX(_monitor), NSMinY(_monitor), thickness, NSHeight(_monitor));
    case GWScreenEdgeRight:
      return NSMakeRect(NSMaxX(_monitor) - thickness, NSMinY(_monitor), thickness,
                        NSHeight(_monitor));
    default:
      return NSMakeRect(NSMinX(_monitor), NSMinY(_monitor), NSWidth(_monitor), thickness);
  }
}

/* A tile's rectangle in the window from its place along the bar; the
 * bar's own edge is the screen edge. */
- (NSRect)rectAlong:(CGFloat)along length:(CGFloat)length
{
  NSRect window = [self windowFrame];
  CGFloat across = length + DotSpace;
  switch (_edge) {
    case GWScreenEdgeLeft:
      return NSMakeRect(0, NSHeight(window) - along - length, across, length);
    case GWScreenEdgeRight:
      return NSMakeRect(NSWidth(window) - across, NSHeight(window) - along - length, across,
                        length);
    default:
      return NSMakeRect(along, 0, length, across);
  }
}

/* The place along the bar of a point in the window. */
- (CGFloat)alongOfPoint:(NSPoint)point
{
  if (_edge == GWScreenEdgeBottom) {
    return point.x;
  }
  return NSHeight([self windowFrame]) - point.y;
}

/* Icons shrink in steps only when the bar would take more than 95 percent
 * of the screen's length (S-DOCK-008). */
- (CGFloat)restIconForLength:(CGFloat)length
{
  CGFloat icon = RestIcon;
  NSUInteger count = [_tiles count];
  while (icon > SmallestIcon && count * (icon + 2 * Pad) + DividerLength > 0.95 * length) {
    icon -= IconStep;
  }
  return icon;
}

- (void)layOut
{
  [_monitors refresh];
  _monitor = [_monitors primaryScreenFrame];
  if (NSIsEmptyRect(_monitor)) {
    _monitor = [[NSScreen mainScreen] frame];
  }
  _icon = [self restIconForLength:[self monitorLength]];
  NSRect frame = [self windowFrame];
  if (!NSEqualRects(frame, [[self window] frame])) {
    [[self window] setFrame:frame display:NO];
  }
  [self computeFramesInto:_restFrames progress:0];
  [self computeFramesInto:_frames progress:_progress];
  [self reserveEdge];
  [_view setNeedsDisplay:YES];
}

/* Rest places, then the magnified lengths about the pointer, laid edge to
 * edge so there are no gaps or overlaps (S-DOCK-049, S-DOCK-050). */
- (void)computeFramesInto:(NSMutableArray *)frames progress:(CGFloat)progress
{
  NSUInteger count = [_tiles count];
  NSUInteger divider = [self applicationSectionEnd];
  CGFloat rest = _icon + 2 * Pad;
  CGFloat total = count * rest + DividerLength;
  CGFloat barStart = floor(([self monitorLength] - total) / 2);
  CGFloat starts[count], centres[count], lengths[count];
  for (NSUInteger i = 0; i < count; i++) {
    starts[i] = barStart + i * rest + (i >= divider ? DividerLength : 0);
    centres[i] = starts[i] + rest / 2;
  }
  /* A pointer past an end counts as at that end, so the end stays put
   * and the icons do not walk off (S-DOCK-050). */
  CGFloat pointer = count > 0 ? MIN(MAX(_pointerAlong, starts[0]), starts[count - 1] + rest) : 0;
  GWDockMagnifiedLengths(centres, count, rest, _largeIcon + 2 * Pad, Spread, pointer, progress,
                         lengths);
  CGFloat start = barStart - GWDockGrowthBefore(starts, lengths, count, rest, pointer);
  CGFloat span = DividerLength;
  for (NSUInteger i = 0; i < count; i++) {
    span += lengths[i];
  }
  start = MAX(0, MIN(start, [self monitorLength] - span));
  [frames removeAllObjects];
  CGFloat along = start;
  for (NSUInteger i = 0; i < count; i++) {
    if (i == divider) {
      if (frames == _restFrames) {
        _dividerAlong = along;
      }
      along += DividerLength;
    }
    [frames addObject:[NSValue valueWithRect:[self rectAlong:along length:lengths[i]]]];
    along += lengths[i];
  }
}

- (NSRect)unionOfFrames:(NSArray *)frames
{
  NSRect bar = NSZeroRect;
  for (NSValue *value in frames) {
    bar = NSIsEmptyRect(bar) ? [value rectValue] : NSUnionRect(bar, [value rectValue]);
  }
  return bar;
}

- (NSRect)restBar
{
  return [self unionOfFrames:_restFrames];
}

/* The bar only, not the room for magnification (S-DOCK-004); the desktop
 * leaves the same edge free (S-DESK-011). */
- (void)reserveEdge
{
  CGFloat thickness = _hidden ? 0 : [self restThickness];
  GWWindowServer *server = [GWWindowServer sharedServer];
  GWWindowID xid = _shown ? [server windowIDForWindow:[self window]] : 0;
  if (xid != 0) {
    NSRect bar = [self restBar];
    NSRect frame = [self windowFrame];
    NSRect screenBar = NSOffsetRect(bar, NSMinX(frame), NSMinY(frame));
    NSRect root = _hidden ? NSZeroRect : [_monitors rootRectForScreenRect:screenBar];
    [server reserveRect:root atEdge:_edge forWindow:xid];
    [self updateInputShape];
  }
  [[NSNotificationCenter defaultCenter]
      postNotificationName:GWDockReservationDidChangeNotification
                    object:self
                  userInfo:@{ GWDockEdgeKey : @(_edge), GWDockThicknessKey : @(thickness) }];
}

/* At rest only the bar takes the pointer; once magnification is armed
 * the whole room does (S-DOCK-005).  Set only when it changes. */
- (void)updateInputShape
{
  NSRect frame = [self windowFrame];
  NSRect local = _armed ? NSMakeRect(0, 0, NSWidth(frame), NSHeight(frame)) : [self restBar];
  CGFloat scale = [_monitors scale] > 0 ? [_monitors scale] : 1;
  NSRect pixels = NSMakeRect(NSMinX(local) * scale, (NSHeight(frame) - NSMaxY(local)) * scale,
                             NSWidth(local) * scale, NSHeight(local) * scale);
  if (NSEqualRects(pixels, _inputRect)) {
    return;
  }
  GWWindowServer *server = [GWWindowServer sharedServer];
  GWWindowID xid = [server windowIDForWindow:[self window]];
  if (xid != 0 && [server setInputRect:pixels forWindow:xid]) {
    _inputRect = pixels;
  }
}

#pragma mark - Showing

- (void)showDock
{
  [self layOut];
  _shown = YES;
  [self show];
  [self ensureTimer];
}

- (void)show
{
  if (!_shown) {
    return;
  }
  NSWindow *window = [self window];
  if (_hidden) {
    [window orderOut:nil];
    [self reserveEdge];
    return;
  }
  /* The type and state go on before the window is mapped where the X
   * window already exists, and again after (S-DOCK-001). */
  GWWindowServer *server = [GWWindowServer sharedServer];
  GWWindowID xid = [server windowIDForWindow:window];
  if (xid != 0) {
    [server setType:GWWindowTypeDock forWindow:xid];
  }
  [window orderFront:nil];
  xid = [server windowIDForWindow:window];
  if (xid != 0) {
    [server setType:GWWindowTypeDock forWindow:xid];
  }
  /* The window manager may reset the level; it is set after each
   * order-front. */
  [window setLevel:NSDockWindowLevel];
  _inputRect = NSZeroRect;
  [self reserveEdge];
  [self touch];
}

- (void)applicationDidActivate
{
  if (_shown && !_hidden) {
    [self show];
  }
}

#pragma mark - Pointer and animation

- (void)ensureTimer
{
  if (_timer != nil) {
    return;
  }
  /* The pointer is read in every run loop mode, so a Dock left half
   * grown under a menu or an alert is brought back (S-DOCK-052). */
  _timer = [NSTimer timerWithTimeInterval:FrameInterval
                                   target:self
                                 selector:@selector(tick:)
                                 userInfo:nil
                                  repeats:YES];
  /* Each mode by name, as not every runtime expands the common modes. */
  for (NSString *mode in
       @[ NSDefaultRunLoopMode, NSModalPanelRunLoopMode, NSEventTrackingRunLoopMode ]) {
    [[NSRunLoop currentRunLoop] addTimer:_timer forMode:mode];
  }
}

- (BOOL)anyLaunching
{
  for (GWDockTile *tile in _tiles) {
    if (tile.launchState == GWLaunchStateLaunching) {
      return YES;
    }
  }
  return NO;
}

/* The pointer in window coordinates; NO when it cannot be read. */
- (BOOL)readPointer:(NSPoint *)point
{
  NSPoint root;
  if (![[GWWindowServer sharedServer] getPointerLocation:&root]) {
    return NO;
  }
  NSRect screen = [_monitors screenRectForRootRect:NSMakeRect(root.x, root.y, 0, 0)];
  NSRect frame = [[self window] frame];
  *point = NSMakePoint(NSMinX(screen) - NSMinX(frame), NSMinY(screen) - NSMinY(frame));
  return YES;
}

- (void)tick:(NSTimer *)timer
{
  NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
  NSTimeInterval elapsed = _lastTick > 0 ? MIN(now - _lastTick, 0.1) : FrameInterval;
  _lastTick = now;
  [self checkLiveness:now];
  if ([self anyLaunching]) {
    [_view setNeedsDisplay:YES];
  }
  if (!_magnify || _hidden || !_shown) {
    return;
  }
  /* Each reading is a round trip to the server: once a frame near the
   * Dock, far less often when the pointer is far and slow (S-DOCK-052). */
  NSRect bar = [self unionOfFrames:_frames];
  BOOL busy = _armed || _progress > 0;
  if (!busy && !_readSoon && now - _lastRead < SlowReadInterval) {
    return;
  }
  NSPoint pointer;
  if (![self readPointer:&pointer]) {
    return;
  }
  _readSoon = GWPointerIsNearBar(bar, pointer, _lastPointer, now - _lastRead, NearDistance);
  _lastPointer = pointer;
  _lastRead = now;
  BOOL over = NSPointInRect(pointer, bar);
  CGFloat target = over ? 1 : 0;
  CGFloat along = [self alongOfPoint:pointer];
  BOOL moved = over && fabs(along - _pointerAlong) >= 0.5;
  if (over) {
    _pointerAlong = along;
  }
  CGFloat step = elapsed / EaseTime;
  CGFloat progress =
      target > _progress ? MIN(target, _progress + step) : MAX(target, _progress - step);
  BOOL armed = over || progress > 0;
  if (progress == _progress && !moved && armed == _armed) {
    return;
  }
  _progress = progress;
  if (armed != _armed) {
    _armed = armed;
    [self updateInputShape];
  }
  [self computeFramesInto:_frames progress:_progress];
  [_view setNeedsDisplay:YES];
  [self touch];
}

#pragma mark - Drawing

- (void)drawTilesInView:(GWDockView *)view dirty:(NSRect)dirty
{
  [[NSColor clearColor] set];
  NSRectFill(dirty);
  NSRect bar = NSInsetRect([self unionOfFrames:_frames], -2, 0);
  NSInteger style = [self style];
  NSColor *fill = style == 1   ? [NSColor colorWithCalibratedWhite:0.95 alpha:0.75]
                  : style == 2 ? [NSColor colorWithCalibratedWhite:0.1 alpha:0.55]
                               : [NSColor colorWithCalibratedWhite:0.25 alpha:1.0];
  [fill set];
  [[NSBezierPath bezierPathWithRoundedRect:bar xRadius:4 yRadius:4] fill];
  NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
  NSColor *dot = style == 1 ? [NSColor colorWithCalibratedWhite:0.15 alpha:1]
                            : [NSColor colorWithCalibratedWhite:0.9 alpha:1];
  for (NSUInteger i = 0; i < [_tiles count] && i < [_frames count]; i++) {
    GWDockTile *tile = [_tiles objectAtIndex:i];
    NSRect cell = [[_frames objectAtIndex:i] rectValue];
    if (!NSIntersectsRect(cell, dirty)) {
      continue;
    }
    CGFloat length = _edge == GWScreenEdgeBottom ? NSWidth(cell) : NSHeight(cell);
    CGFloat size = length - 2 * Pad;
    NSRect icon;
    switch (_edge) {
      case GWScreenEdgeLeft:
        icon = NSMakeRect(NSMinX(cell) + DotSpace + Pad, NSMinY(cell) + Pad, size, size);
        break;
      case GWScreenEdgeRight:
        icon = NSMakeRect(NSMinX(cell) + Pad, NSMinY(cell) + Pad, size, size);
        break;
      default:
        icon = NSMakeRect(NSMinX(cell) + Pad, NSMinY(cell) + DotSpace + Pad, size, size);
        break;
    }
    if (tile.launchState == GWLaunchStateLaunching) {
      /* A hop, then a pause, until the state changes (S-DOCK-022). */
      NSTimeInterval phase =
          fmod(now - [tile.launchStarted timeIntervalSinceReferenceDate], BouncePeriod);
      CGFloat hop = phase < 0.4 ? sin(M_PI * phase / 0.4) * BounceHeight : 0;
      icon = _edge == GWScreenEdgeBottom
                 ? NSOffsetRect(icon, 0, hop)
                 : NSOffsetRect(icon, _edge == GWScreenEdgeLeft ? hop : -hop, 0);
    }
    if (tile == _pressed && _dragging) {
      [tile.image drawInRect:icon fromRect:NSZeroRect operation:NSCompositeSourceOver fraction:0.5];
    }
    else {
      [tile.image drawInRect:icon fromRect:NSZeroRect operation:NSCompositeSourceOver fraction:1.0];
    }
    if (tile.kind == GWDockTileApplication && tile.running) {
      /* Centred under the whole tile (S-DOCK-059). */
      NSRect mark;
      switch (_edge) {
        case GWScreenEdgeLeft:
          mark = NSMakeRect(NSMinX(cell) + 1, NSMidY(cell) - 2, 4, 4);
          break;
        case GWScreenEdgeRight:
          mark = NSMakeRect(NSMaxX(cell) - 5, NSMidY(cell) - 2, 4, 4);
          break;
        default:
          mark = NSMakeRect(NSMidX(cell) - 2, NSMinY(cell) + 1, 4, 4);
          break;
      }
      [dot set];
      [[NSBezierPath bezierPathWithOvalInRect:mark] fill];
    }
  }
  /* The divider, drawn when tiles lie on both sides (S-DOCK-010). */
  NSUInteger divider = [self applicationSectionEnd];
  if (divider > 0 && divider < [_frames count]) {
    NSRect before = [[_frames objectAtIndex:divider - 1] rectValue];
    NSRect after = [[_frames objectAtIndex:divider] rectValue];
    [[NSColor colorWithCalibratedWhite:0.6 alpha:0.8] set];
    if (_edge == GWScreenEdgeBottom) {
      CGFloat x = floor((NSMaxX(before) + NSMinX(after)) / 2) + 0.5;
      [NSBezierPath strokeLineFromPoint:NSMakePoint(x, NSMinY(bar) + 6)
                                toPoint:NSMakePoint(x, MIN(NSMaxY(before), NSMaxY(after)) - 6)];
    }
    else {
      CGFloat y = floor((NSMinY(before) + NSMaxY(after)) / 2) + 0.5;
      [NSBezierPath strokeLineFromPoint:NSMakePoint(NSMinX(bar) + 6, y)
                                toPoint:NSMakePoint(NSMaxX(bar) - 6, y)];
    }
  }
}

#pragma mark - Pointer gestures

- (NSUInteger)indexOfTileAt:(NSPoint)point
{
  for (NSUInteger i = 0; i < [_frames count]; i++) {
    if (NSPointInRect(point, [[_frames objectAtIndex:i] rectValue])) {
      return i;
    }
  }
  return NSNotFound;
}

- (void)pressAt:(NSPoint)point
{
  NSUInteger index = [self indexOfTileAt:point];
  _pressed = index != NSNotFound ? [_tiles objectAtIndex:index] : nil;
  _pressPoint = point;
  _dragging = NO;
}

- (void)dragTo:(NSPoint)point
{
  if (_pressed == nil || _dragging) {
    return;
  }
  /* A press that moves is a drag, never a click (S-DOCK-031); the
   * Workspace and Trash tiles stay where they are (S-DOCK-036). */
  if (hypot(point.x - _pressPoint.x, point.y - _pressPoint.y) > DragThreshold) {
    _dragging = YES;
    if (_pressed.kind == GWDockTileWorkspace || _pressed.kind == GWDockTileTrash) {
      _pressed = nil;
    }
    [_view setNeedsDisplay:YES];
  }
}

- (void)releaseAt:(NSPoint)point clicks:(NSInteger)clicks
{
  GWDockTile *tile = _pressed;
  BOOL dragged = _dragging;
  _pressed = nil;
  _dragging = NO;
  if (tile == nil) {
    return;
  }
  if (dragged) {
    [self moveTile:tile toAlong:[self alongOfPoint:point]];
    return;
  }
  if ([self indexOfTileAt:point] == [_tiles indexOfObjectIdenticalTo:tile] &&
      clicks == ([self singleClickLaunches] ? 1 : 2)) {
    [self activateTile:tile];
  }
}

/* A drag stays in its section; the place is decided by the rest layout,
 * which does not move under the pointer, and the order is saved at once
 * (S-DOCK-036).  An item never leaves the Dock this way (S-DOCK-037). */
- (void)moveTile:(GWDockTile *)tile toAlong:(CGFloat)along
{
  NSUInteger first = 1;
  NSUInteger end = [self applicationSectionEnd];
  if (tile.kind == GWDockTileFolder) {
    first = end;
    end = [self folderSectionEnd];
  }
  NSUInteger place = first;
  for (NSUInteger i = first; i < end; i++) {
    GWDockTile *other = [_tiles objectAtIndex:i];
    if (other == tile) {
      continue;
    }
    NSRect rest = [[_restFrames objectAtIndex:i] rectValue];
    CGFloat centre =
        _edge == GWScreenEdgeBottom ? NSMidX(rest) : NSHeight([self windowFrame]) - NSMidY(rest);
    if (centre < along) {
      place++;
    }
  }
  [_tiles removeObjectIdenticalTo:tile];
  [_tiles insertObject:tile atIndex:MIN(place, [_tiles count] - 1)];
  [self saveConfiguration];
  [self tilesChanged];
}

#pragma mark - Menus

- (NSMenuItem *)addItem:(NSString *)title
                 action:(SEL)action
                   tile:(GWDockTile *)tile
                     to:(NSMenu *)menu
{
  NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:action keyEquivalent:@""];
  [item setTarget:self];
  [item setRepresentedObject:tile];
  [menu addItem:item];
  return item;
}

- (NSMenu *)menuAt:(NSPoint)point
{
  NSUInteger index = [self indexOfTileAt:point];
  NSMenu *menu = [[NSMenu alloc] initWithTitle:@""];
  [menu setAutoenablesItems:NO];
  if (index == NSNotFound) {
    if (fabs([self alongOfPoint:point] - _dividerAlong - DividerLength / 2) <= DividerLength) {
      return [self dividerMenu];
    }
    return nil;
  }
  GWDockTile *tile = [_tiles objectAtIndex:index];
  switch (tile.kind) {
    case GWDockTileWorkspace:
      [self addItem:@"Open" action:@selector(openTile:) tile:tile to:menu];
      break;
    case GWDockTileTrash:
      [[self addItem:@"Empty Trash" action:@selector(emptyTrashFromTile:) tile:tile
                  to:menu] setEnabled:![[GWTrash defaultTrash] isEmpty]];
      break;
    case GWDockTileFolder:
      [self addItem:@"Open" action:@selector(openTile:) tile:tile to:menu];
      [self addItem:@"Show In File Viewer" action:@selector(revealTile:) tile:tile to:menu];
      [menu addItem:(NSMenuItem *)[NSMenuItem separatorItem]];
      [self addItem:@"Remove from Dock" action:@selector(removeTile:) tile:tile to:menu];
      break;
    case GWDockTileApplication: {
      [self addItem:@"Show In File Viewer" action:@selector(revealTile:) tile:tile to:menu];
      if (tile.running) {
        NSRunningApplication *app =
            [NSRunningApplication runningApplicationWithProcessIdentifier:tile.pid];
        [menu addItem:(NSMenuItem *)[NSMenuItem separatorItem]];
        [self addItem:[app isHidden] ? @"Unhide" : @"Hide"
               action:@selector(hideTile:)
                 tile:tile
                   to:menu];
        [self addItem:@"Bring to Front" action:@selector(bringTileToFront:) tile:tile to:menu];
        [self addItem:@"Quit" action:@selector(quitTile:) tile:tile to:menu];
      }
      [menu addItem:(NSMenuItem *)[NSMenuItem separatorItem]];
      if (tile.pinned) {
        [self addItem:@"Remove from Dock" action:@selector(removeTile:) tile:tile to:menu];
      }
      else {
        [self addItem:@"Keep in Dock" action:@selector(keepTile:) tile:tile to:menu];
      }
      break;
    }
  }
  return menu;
}

/* The Dock settings, applied through the defaults like the preferences
 * do, with the check marks read from them (S-DOCK-034). */
- (NSMenu *)dividerMenu
{
  NSMenu *menu = [[NSMenu alloc] initWithTitle:@""];
  [menu setAutoenablesItems:NO];
  NSMenu *positions = [[NSMenu alloc] initWithTitle:@"Position on Screen"];
  [positions setAutoenablesItems:NO];
  NSArray *titles = @[ @"Left", @"Bottom", @"Right" ];
  NSArray *codes = @[ @0, @2, @1 ];
  GWScreenEdge edges[] = { GWScreenEdgeLeft, GWScreenEdgeBottom, GWScreenEdgeRight };
  for (NSUInteger i = 0; i < 3; i++) {
    NSMenuItem *item = [self addItem:[titles objectAtIndex:i]
                              action:@selector(choosePosition:)
                                tile:nil
                                  to:positions];
    [item setTag:[[codes objectAtIndex:i] integerValue]];
    [item setState:_edge == edges[i] ? NSOnState : NSOffState];
  }
  NSMenuItem *position = [[NSMenuItem alloc] initWithTitle:@"Position on Screen"
                                                    action:NULL
                                             keyEquivalent:@""];
  [menu addItem:position];
  [menu setSubmenu:positions forItem:position];
  [self addItem:_magnify ? @"Turn Magnification Off" : @"Turn Magnification On"
         action:@selector(toggleMagnification:)
           tile:nil
             to:menu];
  return menu;
}

- (void)openTile:(NSMenuItem *)sender
{
  [self activateTile:[sender representedObject]];
}

- (void)revealTile:(NSMenuItem *)sender
{
  GWDockTile *tile = [sender representedObject];
  [_dockOwner dockRevealPath:tile.path];
}

- (NSRunningApplication *)runningApplicationOf:(GWDockTile *)tile
{
  /* An application that ended while the menu was open is left alone
   * (S-DOCK-032). */
  if (!tile.running || tile.pid <= 0 || [_tiles indexOfObjectIdenticalTo:tile] == NSNotFound) {
    return nil;
  }
  return [NSRunningApplication runningApplicationWithProcessIdentifier:tile.pid];
}

- (void)hideTile:(NSMenuItem *)sender
{
  NSRunningApplication *app = [self runningApplicationOf:[sender representedObject]];
  if ([app isHidden]) {
    [app unhide];
  }
  else {
    [app hide];
  }
}

- (void)bringTileToFront:(NSMenuItem *)sender
{
  GWDockTile *tile = [sender representedObject];
  if ([self runningApplicationOf:tile] != nil) {
    [self bringToFront:tile];
  }
}

- (void)quitTile:(NSMenuItem *)sender
{
  GWDockTile *tile = [sender representedObject];
  NSRunningApplication *app = [self runningApplicationOf:tile];
  if (app != nil && ![app terminate]) {
    kill(tile.pid, SIGTERM);
  }
}

- (void)keepTile:(NSMenuItem *)sender
{
  GWDockTile *tile = [sender representedObject];
  tile.pinned = YES;
  [self saveConfiguration];
}

/* A running application keeps its tile, unpinned, until it quits
 * (S-DOCK-016). */
- (void)removeTile:(NSMenuItem *)sender
{
  GWDockTile *tile = [sender representedObject];
  tile.pinned = NO;
  if (tile.kind == GWDockTileFolder || !tile.running) {
    [_tiles removeObjectIdenticalTo:tile];
  }
  [self saveConfiguration];
  [self tilesChanged];
}

- (void)emptyTrashFromTile:(NSMenuItem *)sender
{
  /* The engine asks before anything is removed. */
  [[GWOperations sharedOperations] emptyTrash];
}

- (void)choosePosition:(NSMenuItem *)sender
{
  [[NSUserDefaults standardUserDefaults] setInteger:[sender tag] forKey:PositionKey];
  [[NSUserDefaults standardUserDefaults] synchronize];
  [self defaultsChanged:nil];
}

- (void)toggleMagnification:(NSMenuItem *)sender
{
  [[NSUserDefaults standardUserDefaults] setBool:!_magnify forKey:MagnifyKey];
  [[NSUserDefaults standardUserDefaults] synchronize];
  [self defaultsChanged:nil];
}

#pragma mark - Drops

- (NSArray *)draggedPaths:(id<NSDraggingInfo>)info
{
  id paths = [[info draggingPasteboard] propertyListForType:NSFilenamesPboardType];
  return [paths isKindOfClass:[NSArray class]] ? paths : @[];
}

- (GWDockTile *)tileForDrop:(id<NSDraggingInfo>)info
{
  NSPoint point = [_view convertPoint:[info draggingLocation] fromView:nil];
  NSUInteger index = [self indexOfTileAt:point];
  return index != NSNotFound ? [_tiles objectAtIndex:index] : nil;
}

- (BOOL)allPaths:(NSArray *)paths pass:(BOOL (*)(NSString *))test
{
  for (NSString *path in paths) {
    if (!test(path)) {
      return NO;
    }
  }
  return [paths count] > 0;
}

static BOOL IsOpenableFile(NSString *path)
{
  return !IsPlainFolder(path) && !IsApplicationPath(path);
}

static BOOL IsKeepable(NSString *path)
{
  return IsApplicationPath(path) || IsPlainFolder(path);
}

/* What a drop at the tile under the pointer would do (S-DOCK-038 to
 * S-DOCK-042). */
- (NSDragOperation)dropOperation:(id<NSDraggingInfo>)info
{
  NSArray *paths = [self draggedPaths:info];
  GWDockTile *tile = [self tileForDrop:info];
  if ([paths count] == 0 || (tile != nil && tile.kind == GWDockTileWorkspace)) {
    return NSDragOperationNone;
  }
  if (tile == nil) {
    return [self allPaths:paths pass:IsKeepable] ? NSDragOperationCopy : NSDragOperationNone;
  }
  switch (tile.kind) {
    case GWDockTileTrash: {
      for (NSString *path in paths) {
        if ([[GWTrash defaultTrash] containsPath:path]) {
          return NSDragOperationNone;
        }
      }
      return NSDragOperationDelete;
    }
    case GWDockTileFolder:
      return NSDragOperationMove;
    case GWDockTileApplication:
      return [self allPaths:paths pass:IsOpenableFile] ? NSDragOperationCopy : NSDragOperationNone;
    default:
      return NSDragOperationNone;
  }
}

- (BOOL)performDrop:(id<NSDraggingInfo>)info
{
  NSArray *paths = [self draggedPaths:info];
  GWDockTile *tile = [self tileForDrop:info];
  if ([self dropOperation:info] == NSDragOperationNone) {
    return NO;
  }
  if (tile == nil) {
    NSPoint point = [_view convertPoint:[info draggingLocation] fromView:nil];
    [self keepPaths:paths atAlong:[self alongOfPoint:point]];
    return YES;
  }
  switch (tile.kind) {
    case GWDockTileTrash:
      return [self trashPaths:paths];
    case GWDockTileFolder: {
      NSUInteger modifiers = [[NSApp currentEvent] modifierFlags];
      NSDragOperation operation = (modifiers & NSAlternateKeyMask) ? NSDragOperationCopy
                                  : (modifiers & NSCommandKeyMask) ? NSDragOperationLink
                                                                   : NSDragOperationMove;
      return [[GWOperations sharedOperations] transferPaths:paths
                                                   toFolder:tile.path
                                                  operation:operation
                                                      error:NULL];
    }
    case GWDockTileApplication:
      for (NSString *path in paths) {
        [[NSWorkspace sharedWorkspace] openFile:path withApplication:tile.path ?: tile.name];
      }
      return YES;
    default:
      return NO;
  }
}

/* Recycled by the same operation as Move to Trash (S-DOCK-040). */
- (BOOL)trashPaths:(NSArray *)paths
{
  [[GWOperations sharedOperations] trashPaths:paths];
  return YES;
}

/* Applications and folders dropped between tiles are kept there; one
 * already in the Dock moves instead of being added twice (S-DOCK-038,
 * S-DOCK-039). */
- (void)keepPaths:(NSArray *)paths atAlong:(CGFloat)along
{
  for (NSString *path in paths) {
    BOOL application = IsApplicationPath(path);
    NSString *name = [[path lastPathComponent] stringByDeletingPathExtension];
    GWDockTile *tile = nil;
    if (application) {
      tile = [self applicationTileFor:name path:path];
    }
    else {
      for (GWDockTile *each in _tiles) {
        if (each.kind == GWDockTileFolder && [each.path isEqualToString:path]) {
          tile = each;
        }
      }
    }
    if (tile == nil) {
      tile = [[GWDockTile alloc] initWithKind:application ? GWDockTileApplication : GWDockTileFolder
                                         name:application ? name : [path lastPathComponent]
                                         path:path];
      tile.image = [self imageForTile:tile];
      NSUInteger index = application ? [self applicationSectionEnd] : [self folderSectionEnd];
      [_tiles insertObject:tile atIndex:index];
      [self layOut];
    }
    tile.pinned = YES;
    [self moveTile:tile toAlong:along];
  }
  [self saveConfiguration];
}

#pragma mark - Test protocol

- (NSArray *)protocolTiles
{
  NSMutableArray *result = [NSMutableArray array];
  NSRect window = [[self window] frame];
  for (NSUInteger i = 0; i < [_tiles count] && i < [_frames count]; i++) {
    GWDockTile *tile = [_tiles objectAtIndex:i];
    NSRect frame =
        NSOffsetRect([[_frames objectAtIndex:i] rectValue], NSMinX(window), NSMinY(window));
    [result addObject:@{
      @"name" : tile.name ?: @"",
      @"path" : tile.path ?: @"",
      @"running" : @(tile.running),
      @"frame" : NSStringFromRect(frame)
    }];
  }
  return result;
}

@end
