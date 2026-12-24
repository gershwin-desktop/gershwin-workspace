/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWSpringLoader.h"
#import "GWDragEscape.h"
#import "GWInteractionRules.h"
#import "GWItemCollectionController.h"
#import "GWOperations.h"
#import <GWCore/GWCore.h>
#import <GWPlatform/GWWindowServer.h>

#include <unistd.h>

/* How often the loader looks at the drag (the toolkit's own update
 * period), when a drag that sends nothing counts as over, and how long a
 * sprung window may miss the pointer (S-CORE-095, S-CORE-097). */
static const NSTimeInterval TickInterval = 0.03;
static const NSTimeInterval SilenceEndsDrag = 0.6;
static const NSTimeInterval LeaveCloses = 0.3;

/* The flash drawn over a folder about to spring open. */
@interface GWSpringFlashView : NSView
@end

@implementation GWSpringFlashView

- (BOOL)isOpaque
{
  return NO;
}

- (NSView *)hitTest:(NSPoint)point
{
  return nil;
}

- (void)drawRect:(NSRect)dirty
{
  [[[NSColor selectedControlColor] colorWithAlphaComponent:0.55] set];
  [[NSBezierPath bezierPathWithRoundedRect:NSInsetRect([self bounds], 1, 1) xRadius:4
                                   yRadius:4] fill];
}

@end

static BOOL Qualifies(NSString *path, NSArray *paths)
{
  NSString *target = [path stringByResolvingSymlinksInPath];
  BOOL folder = NO;
  if (![[NSFileManager defaultManager] fileExistsAtPath:target isDirectory:&folder] || !folder ||
      [GWOperations isPackage:target]) {
    return NO;
  }
  if (access([target fileSystemRepresentation], R_OK | X_OK) != 0) {
    return NO;
  }
  NSMutableArray *dragged = [NSMutableArray array];
  for (NSString *path in paths) {
    [dragged addObject:[path stringByResolvingSymlinksInPath]];
  }
  return !GWSpringPathIsDragged(target, dragged) && !GWSpringPathIsDragged(path, paths);
}

@implementation GWSpringLoader {
  NSTimer *_timer;
  /* A drag of our own items is under way: its end is told, not guessed. */
  BOOL _ownDrag;
  /* Space was down at the last look, so holding it springs once. */
  BOOL _spaceWasDown;
  NSTimeInterval _lastUpdate;
  NSPoint _lastPointer;
  NSWindow *_updateWindow;
  /* The folder rested on, decided once (S-CORE-094). */
  __weak GWItemCollectionController *_collection;
  GWItem *_candidate;
  BOOL _qualifies;
  NSTimeInterval _since;
  NSInteger _flashStep;
  NSTimeInterval _flashStart;
  GWSpringFlashView *_flash;
  /* Windows opened for this drag, in the order they opened, and when the
   * pointer was last over each; none for a window it has not reached yet. */
  NSMutableArray *_sprung;
  NSMapTable *_lastSeen;
  /* The folder each collection showed before this drag sprang it. */
  NSMapTable *_origins;
  /* Set for a sidebar place: where it flashes. */
  __weak NSView *_placeView;
  NSRect _placeRect;
}

+ (GWSpringLoader *)sharedLoader
{
  static GWSpringLoader *shared;
  if (shared == nil) {
    shared = [[GWSpringLoader alloc] init];
  }
  return shared;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _sprung = [NSMutableArray array];
    _lastSeen = [NSMapTable strongToStrongObjectsMapTable];
    _origins = [NSMapTable strongToStrongObjectsMapTable];
    _flashStep = -1;
  }
  return self;
}

static NSTimeInterval Now(void)
{
  return [NSDate timeIntervalSinceReferenceDate];
}

static NSUserDefaults *Defaults(void)
{
  return [NSUserDefaults standardUserDefaults];
}

- (NSWindow *)windowOf:(GWItemCollectionController *)collection
{
  return [[collection.layout documentView] window];
}

#pragma mark - Updates

/* A readable, searchable folder that is no package and not dragged; a
 * link opens what it leads to (S-CORE-094). */
- (BOOL)qualifies:(GWItem *)item paths:(NSArray *)paths
{
  if (item == nil) {
    return NO;
  }
  /* The file system is asked off the main thread: a drag over a hung
   * volume must still move. */
  NSString *path = item.path;
  NSString *key =
      [NSString stringWithFormat:@"spring:%@:%@", path, [paths componentsJoinedByString:@":"]];
  return [GWAskWithin(key, GWAskLimit, @NO, ^id {
    return @(Qualifies(path, paths));
  }) boolValue];
}

- (void)dragOverCollection:(GWItemCollectionController *)collection
                      item:(GWItem *)item
                     paths:(NSArray *)paths
{
  [self dragOverCollection:collection place:item paths:paths view:nil rect:NSZeroRect];
}

- (void)dragOverCollection:(GWItemCollectionController *)collection
                     place:(GWItem *)item
                     paths:(NSArray *)paths
                      view:(NSView *)view
                      rect:(NSRect)rect
{
  if (!GWSpringEnabledFromValue([Defaults() objectForKey:@"SpringLoadedFolders"])) {
    return;
  }
  NSTimeInterval now = Now();
  _lastUpdate = now;
  _lastPointer = [NSEvent mouseLocation];
  _updateWindow = view != nil ? [view window] : [self windowOf:collection];
  if (_updateWindow != nil) {
    [_lastSeen setObject:@(now) forKey:_updateWindow];
  }
  if (collection != _collection || ![item.identity isEqual:_candidate.identity]) {
    [self stopFlash];
    _collection = collection;
    _candidate = item;
    _since = now;
    _qualifies = [self qualifies:item paths:paths];
  }
  _placeView = view;
  _placeRect = rect;
  [self startTimer];
}

- (void)dropInCollection:(GWItemCollectionController *)collection
{
  [_origins removeObjectForKey:collection];
  [self endDragKeeping:[self windowOf:collection]];
  [self showOrigins];
}

- (void)dragBegan
{
  [_origins removeAllObjects];
  _ownDrag = YES;
}

- (void)dragEnded
{
  _ownDrag = NO;
  [self endDragKeeping:nil];
  [self showOrigins];
}

- (void)showOrigins
{
  for (GWItemCollectionController *collection in [[_origins keyEnumerator] allObjects]) {
    [collection.owner collectionShowFolder:[_origins objectForKey:collection]];
  }
  [_origins removeAllObjects];
}

- (void)startTimer
{
  if (_timer != nil) {
    return;
  }
  _timer = [NSTimer timerWithTimeInterval:TickInterval
                                   target:self
                                 selector:@selector(tick:)
                                 userInfo:nil
                                  repeats:YES];
  /* A drag runs its own event loop; the timer must fire in it too. */
  for (NSString *mode in
       @[ NSDefaultRunLoopMode, NSEventTrackingRunLoopMode, NSModalPanelRunLoopMode ]) {
    [[NSRunLoop currentRunLoop] addTimer:_timer forMode:mode];
  }
}

- (void)tick:(NSTimer *)timer
{
  NSTimeInterval now = Now();
  NSPoint pointer = [NSEvent mouseLocation];
  /* A drag from another program tells nothing when it ends: the toolkit
   * goes quiet while the pointer rests, so silence counts as the end only
   * once the pointer has moved on.  A drag of ours is told to have ended,
   * and the pointer crossing a title bar, the Dock or anything else that
   * takes no drop on the way down a chain of windows must not end it
   * (S-CORE-097). */
  if (!_ownDrag && now - _lastUpdate > SilenceEndsDrag && !NSEqualPoints(pointer, _lastPointer)) {
    [self endDragKeeping:nil];
    return;
  }
  [self closeLeftWindows:now];
  BOOL space = [self spacePressed];
  if (!_qualifies || _collection == nil) {
    return;
  }
  /* Space springs the folder rested on at once (S-CORE-093). */
  if (space) {
    [self springOpen];
    return;
  }
  NSTimeInterval delay =
      GWSpringDelayFromValue([Defaults() objectForKey:@"SpringLoadedFoldersDelay"]);
  if (_flashStep < 0) {
    if (now - _since >= delay) {
      _flashStep = 0;
      _flashStart = now;
      [self showFlash:NO];
    }
    return;
  }
  NSInteger step = (NSInteger)((now - _flashStart) / GWSpringFlashStep);
  if (step >= GWSpringFlashSteps) {
    [self springOpen];
    return;
  }
  if (step != _flashStep) {
    _flashStep = step;
    [self showFlash:GWSpringFlashHighlighted((NSUInteger)step)];
  }
}

/* Whether Space went down since the last look: typed to us during the
 * drag, or seen on the keyboard, which a drag session may not deliver. */
- (BOOL)spacePressed
{
  BOOL typed = GWDragTakeSpaceTap();
  BOOL down = [[GWWindowServer sharedServer] spaceKeyIsDown];
  BOOL pressed = typed || (down && !_spaceWasDown);
  _spaceWasDown = down;
  return pressed;
}

#pragma mark - Flash and opening

- (void)showFlash:(BOOL)highlighted
{
  if (!highlighted) {
    [_flash removeFromSuperview];
    return;
  }
  NSView *document = _placeView ?: [_collection.layout documentView];
  NSRect rect = _placeView != nil
                    ? _placeRect
                    : [_collection.layout rectOfPart:GWItemPartIcon forItem:_candidate];
  if (document == nil || NSIsEmptyRect(rect)) {
    return;
  }
  if (_flash == nil) {
    _flash = [[GWSpringFlashView alloc] initWithFrame:rect];
  }
  [_flash setFrame:NSInsetRect(rect, -2, -2)];
  [document addSubview:_flash];
  [_flash setNeedsDisplay:YES];
}

- (void)stopFlash
{
  _flashStep = -1;
  [_flash removeFromSuperview];
}

- (void)springOpen
{
  GWItemCollectionController *collection = _collection;
  GWItem *item = _candidate;
  [self stopFlash];
  /* Decided once: the same folder does not spring again (S-CORE-094). */
  _qualifies = NO;
  NSWindow *from = [self windowOf:collection];
  /* The drag has left whatever was sprung beyond this window (S-CORE-095). */
  NSUInteger index = [_sprung indexOfObject:from];
  [self closeSprungFrom:index == NSNotFound ? 0 : index + 1 keeping:nil];
  NSArray *before = [[NSApp windows] copy];
  NSString *shown = [collection.owner collectionFolderPath];
  [collection.owner collectionOpenItems:@[ item ]];
  if (![[collection.owner collectionFolderPath] isEqual:shown] &&
      [_origins objectForKey:collection] == nil &&
      [collection.owner respondsToSelector:@selector(collectionShowFolder:)]) {
    [_origins setObject:shown forKey:collection];
  }
  /* A new window opens where it was last, often away from the pointer:
   * it counts as left only once the pointer has been over it, however long
   * the way there takes (S-CORE-095). */
  NSTimeInterval now = Now();
  for (NSWindow *window in [NSApp windows]) {
    if (![before containsObject:window] && [window isVisible] &&
        [[window windowController] respondsToSelector:@selector(selectedPaths)]) {
      [_sprung addObject:window];
    }
  }
  /* A slow open must not look like a drag that ended (S-CORE-097). */
  _lastUpdate = now;
  _lastPointer = [NSEvent mouseLocation];
}

#pragma mark - Closing

/* Last opened first, a window the pointer left LeaveCloses ago; one it
 * has not reached yet stays, and so does every window it sprang from. */
- (void)closeLeftWindows:(NSTimeInterval)now
{
  while ([_sprung count] > 0) {
    NSWindow *window = [_sprung lastObject];
    NSNumber *seen = [_lastSeen objectForKey:window];
    if (window == _updateWindow || seen == nil || now - [seen doubleValue] < LeaveCloses) {
      return;
    }
    [self closeSprungFrom:[_sprung count] - 1 keeping:nil];
  }
}

- (void)closeSprungFrom:(NSUInteger)index keeping:(NSWindow *)kept
{
  while ([_sprung count] > index) {
    NSWindow *window = [_sprung lastObject];
    [_sprung removeLastObject];
    [_lastSeen removeObjectForKey:window];
    if (window != kept && [window isVisible]) {
      [window performClose:nil];
    }
  }
}

- (void)endDragKeeping:(NSWindow *)kept
{
  [_timer invalidate];
  _timer = nil;
  [self stopFlash];
  _collection = nil;
  _candidate = nil;
  _qualifies = NO;
  _updateWindow = nil;
  [self closeSprungFrom:0 keeping:kept];
  [_lastSeen removeAllObjects];
}

@end
