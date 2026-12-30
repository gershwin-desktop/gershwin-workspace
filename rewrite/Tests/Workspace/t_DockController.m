/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The Dock's own rules, on the application's window controller with a
 * private X server and defaults that live in memory (S-DOCK-001 to
 * S-DOCK-063).  The Trash tile reads the real Trash folder and nothing
 * else outside the temporary folder is touched. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWDesktopWindowController.h"
#import "GWDockBounce.h"
#import "GWDockHiddenWindows.h"
#import "GWDockStack.h"
#import "GWDockTile.h"
#import "GWDockWindowController.h"
#import "GWLauncher.h"
#import "Testing.h"
#import <GNUstepGUI/GSTheme.h>
#import <GWCore/GWCore.h>
#import <GWPlatform/GWPlatform.h>
#import <objc/runtime.h>
#include <sys/stat.h>
#include <unistd.h>
#include <X11/Xlib.h>
#include <X11/extensions/shape.h>

extern BOOL ShimIsApplicationPath(NSString *path);
extern BOOL ShimIsPlainFolder(NSString *path);
extern NSString *ShimDockServiceName(void);
extern void ShimIsolateFromSession(void);
extern NSMutableArray *GWStubTrashed(void);
extern NSMutableArray *GWStubNotedApplications(void);

/* Defaults that live in memory only, so a test never touches the user's.
 * What the test has not set is read from the global domain, as it would
 * be: the menu font comes from there. */
@interface MemoryDefaults : NSUserDefaults {
  NSMutableDictionary *_store;
}
@property (nonatomic, readonly) NSMutableDictionary *store;
@property (nonatomic, retain) NSDictionary *global;
@property (nonatomic) NSUInteger syncs;
@end

@implementation MemoryDefaults
- (NSMutableDictionary *)store
{
  if (_store == nil) {
    _store = [[NSMutableDictionary alloc] init];
  }
  return _store;
}
- (id)objectForKey:(NSString *)key
{
  id value = [self.store objectForKey:key];
  return value != nil ? value : [self.global objectForKey:key];
}
- (void)setObject:(id)value forKey:(NSString *)key
{
  [self.store setObject:value forKey:key];
}
- (void)removeObjectForKey:(NSString *)key
{
  [self.store removeObjectForKey:key];
}
- (BOOL)boolForKey:(NSString *)key
{
  return [[self.store objectForKey:key] boolValue];
}
- (NSInteger)integerForKey:(NSString *)key
{
  return [[self.store objectForKey:key] integerValue];
}
- (NSArray *)arrayForKey:(NSString *)key
{
  id value = [self.store objectForKey:key];
  return [value isKindOfClass:[NSArray class]] ? value : nil;
}
- (NSDictionary *)dictionaryForKey:(NSString *)key
{
  id value = [self.store objectForKey:key];
  return [value isKindOfClass:[NSDictionary class]] ? value : nil;
}
- (void)setBool:(BOOL)value forKey:(NSString *)key
{
  [self.store setObject:@(value) forKey:key];
}
- (void)setInteger:(NSInteger)value forKey:(NSString *)key
{
  [self.store setObject:@(value) forKey:key];
}
- (NSDictionary *)persistentDomainForName:(NSString *)name
{
  return nil;
}
- (BOOL)synchronize
{
  self.syncs++;
  return YES;
}
@end

/* A change source that remembers what is watched and lets a test deliver
 * a change by hand (S-DOCK-067). */
@interface RecordingSource : NSObject <GWChangeSource>
@property (nonatomic, retain) NSMutableArray *paths;
@property (nonatomic, retain) NSMutableArray *handlers;
@end
@implementation RecordingSource
@synthesize paths, handlers;
- (id)watchPath:(NSString *)path handler:(GWChangeHandler)handler
{
  if (paths == nil) {
    self.paths = [NSMutableArray array];
    self.handlers = [NSMutableArray array];
  }
  [paths addObject:path];
  [handlers addObject:[[handler copy] autorelease]];
  return path;
}
- (void)unwatch:(id)token
{
  NSUInteger i = [paths indexOfObject:token];
  if (i != NSNotFound) {
    [paths removeObjectAtIndex:i];
    [handlers removeObjectAtIndex:i];
  }
}
@end

static MemoryDefaults *Memory;

static id MemoryStandardDefaults(id self, SEL _cmd)
{
  return Memory;
}

/* The Dock reads and writes the shared defaults: they are replaced for
 * the whole process before anything else uses them. */
static void UseMemoryDefaults(void)
{
  Memory = [[MemoryDefaults alloc] init];
  Memory.global = [[NSUserDefaults standardUserDefaults] persistentDomainForName:NSGlobalDomain];
  Method method = class_getClassMethod([NSUserDefaults class], @selector(standardUserDefaults));
  method_setImplementation(method, (IMP)MemoryStandardDefaults);
}

/* The Dock's private calls that the tests make. */
@interface GWDockWindowController (TestAccess)
- (void)buildTiles;
- (void)readSettings;
- (NSInteger)style;
- (void)removeTileFromList:(GWDockTile *)tile;
- (void)layOut;
- (void)computeFramesInto:(NSMutableArray *)frames progress:(CGFloat)progress;
- (GWDockTile *)applicationTileFor:(NSString *)name path:(NSString *)path;
- (void)noteLaunchOf:(NSString *)name path:(NSString *)path pid:(int)pid;
- (void)applicationEnded:(GWDockTile *)tile;
- (void)applicationDidLaunch:(NSNotification *)note;
- (void)adoptLaunchedApplications:(id)list;
- (NSUInteger)applicationSectionEnd;
- (NSUInteger)folderSectionEnd;
- (NSMenu *)menuAt:(NSPoint)point;
- (BOOL)performDrop:(id<NSDraggingInfo>)info;
- (NSMenu *)dividerMenu;
- (NSPoint)menuLocationFor:(NSMenu *)menu at:(NSPoint)point;
- (void)pressAt:(NSPoint)point;
- (void)dragTo:(NSPoint)point;
- (void)releaseAt:(NSPoint)point clicks:(NSInteger)clicks;
- (void)keepPaths:(NSArray *)paths atAlong:(CGFloat)along;
- (NSDragOperation)dropOperation:(id<NSDraggingInfo>)info;
- (void)dragEnded;
- (void)growIn:(GWDockTile *)tile;
- (CGFloat)growthOf:(GWDockTile *)tile;
- (NSRect)windowFrame;
- (NSArray *)miniaturesWithoutHidden:(NSArray *)show listed:(NSArray *)listed;
- (NSArray *)windowsToBringBackAmong:(NSArray *)clients stacking:(NSArray *)stacking;
- (int)processOfWindow:(NSNumber *)window;
- (void)adoptMinimizedWindows:(NSDictionary *)minimized;
- (void)restoreWindowOfMiniature:(GWDockTile *)tile;
- (CGFloat)windowStart;
- (CGFloat)alongOfPoint:(NSPoint)point;
- (NSRect)restBar;
- (NSRect)currentBar;
- (CGFloat)restThickness;
- (void)updateInputShape;
- (CGFloat)room;
- (CGFloat)liftOfTile:(GWDockTile *)tile at:(NSTimeInterval)now;
- (void)hideTile:(NSMenuItem *)sender;
- (void)quitTile:(NSMenuItem *)sender;
- (void)bringTileToFront:(NSMenuItem *)sender;
- (void)removeTile:(NSMenuItem *)sender;
- (void)keepTile:(NSMenuItem *)sender;
- (void)defaultsChanged:(NSNotification *)note;
- (void)checkLiveness:(NSTimeInterval)now;
- (void)applyAdoptions:(NSArray *)result;
- (void)updateProgramTiles:(NSArray *)programs;
- (BOOL)rediscoverProcessOfTile:(GWDockTile *)tile;
- (void)openTile:(NSMenuItem *)sender;
- (void)chooseStackSetting:(NSMenuItem *)sender;
- (void)processEnded:(int)pid;
- (void)tick:(NSTimer *)timer;
- (void)pointerDidShow;
- (void)stopTimerAtRest:(NSTimeInterval)now;
- (void)beginBounceOfTile:(GWDockTile *)tile;
- (void)tilesChanged;
@end

/* A drag of file names that rests at a point of the Dock's view. */
@interface FakePasteboard : NSObject
@property (nonatomic, copy) NSArray *paths;
@end
@implementation FakePasteboard
@synthesize paths;
- (id)propertyListForType:(NSString *)type
{
  return paths;
}
@end

extern NSString *const GWOperationsActivityNotification;

@interface FakeDrag : NSObject
@property (nonatomic, retain) FakePasteboard *board;
@property (nonatomic) NSPoint location;
@end
@implementation FakeDrag
@synthesize board, location;
- (NSPasteboard *)draggingPasteboard
{
  return (NSPasteboard *)board;
}
- (NSPoint)draggingLocation
{
  return location;
}
/* A drag from another program: its keys are those of the current event. */
- (id)draggingSource
{
  return nil;
}
/* What a drag from the desktop or a window offers. */
- (NSDragOperation)draggingSourceOperationMask
{
  return NSDragOperationCopy | NSDragOperationMove | NSDragOperationLink;
}
- (NSInteger)draggingSequenceNumber
{
  static NSInteger next = 1000;
  return next++;
}
@end

static NSString *P(NSString *folder, NSString *name)
{
  return [folder stringByAppendingPathComponent:name];
}

static void MakeFolder(NSString *path)
{
  [[NSFileManager defaultManager] createDirectoryAtPath:path
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
}

static Display *Compositor;

/* Owns the selection a compositing manager owns, on a connection of its own. */
static void StartCompositor(void)
{
  Compositor = XOpenDisplay(NULL);
  Window owner =
      XCreateSimpleWindow(Compositor, DefaultRootWindow(Compositor), 0, 0, 1, 1, 0, 0, 0);
  XSetSelectionOwner(Compositor, XInternAtom(Compositor, "_NET_WM_CM_S0", False), owner,
                     CurrentTime);
  XSync(Compositor, False);
}

static void StopCompositor(void)
{
  XCloseDisplay(Compositor);
  Compositor = NULL;
}

/* The visible region of the Dock's window as the server has it. */
static BOOL VisibleRect(GWDockWindowController *dock, NSRect *rect)
{
  Display *display = XOpenDisplay(NULL);
  Window window = (Window)[[GWWindowServer sharedServer] windowIDForWindow:[dock window]];
  Bool bounding, clip;
  int x, y, cx, cy;
  unsigned width, height, cw, ch;
  XShapeQueryExtents(display, window, &bounding, &x, &y, &width, &height, &clip, &cx, &cy, &cw,
                     &ch);
  XCloseDisplay(display);
  *rect = NSMakeRect(x, y, width, height);
  return bounding;
}

/* A Dock built from the given defaults, with its own layout. */
static GWDockWindowController *MakeDock(NSDictionary *settings)
{
  [Memory.store removeAllObjects];
  [Memory.store addEntriesFromDictionary:settings];
  GWDockWindowController *dock =
      [[GWDockWindowController alloc] initWithIconServiceName:ShimDockServiceName()];
  /* Most tests are not about the start-up wait (S-DOCK-062). */
  [dock setValue:@YES forKey:@"_startupScanned"];
  [dock layOut];
  return [dock autorelease];
}

static NSMutableArray *Tiles(GWDockWindowController *dock)
{
  return [dock valueForKey:@"_tiles"];
}

static NSArray *Names(GWDockWindowController *dock, GWDockTileKind kind)
{
  NSMutableArray *names = [NSMutableArray array];
  for (GWDockTile *tile in Tiles(dock)) {
    if (tile.kind == kind) {
      [names addObject:tile.name];
    }
  }
  return names;
}

static GWDockTile *TileNamed(GWDockWindowController *dock, NSString *name)
{
  for (GWDockTile *tile in Tiles(dock)) {
    if ([tile.name isEqualToString:name]) {
      return tile;
    }
  }
  return nil;
}

static NSRect FrameOf(GWDockWindowController *dock, GWDockTile *tile)
{
  NSUInteger index = [Tiles(dock) indexOfObjectIdenticalTo:tile];
  return [[[dock valueForKey:@"_frames"] objectAtIndex:index] rectValue];
}

static NSPoint CentreOf(GWDockWindowController *dock, GWDockTile *tile)
{
  NSRect frame = FrameOf(dock, tile);
  return NSMakePoint(NSMidX(frame), NSMidY(frame));
}

/* The place along the bar that a point of the view has. */
static CGFloat AlongOf(GWDockWindowController *dock, NSPoint point)
{
  return [dock alongOfPoint:point];
}

/* The first and last place along the bar that the frames take. */
static void AlongExtent(GWDockWindowController *dock, NSArray *frames, CGFloat *low, CGFloat *high)
{
  *low = 1e9;
  *high = -1e9;
  for (NSValue *value in frames) {
    NSRect r = [value rectValue];
    CGFloat a = AlongOf(dock, NSMakePoint(NSMidX(r), NSMinY(r)));
    CGFloat b = AlongOf(dock, NSMakePoint(NSMidX(r), NSMaxY(r)));
    *low = MIN(*low, MIN(a, b));
    *high = MAX(*high, MAX(a, b));
  }
}

static NSArray *Titles(NSMenu *menu)
{
  NSMutableArray *titles = [NSMutableArray array];
  for (NSMenuItem *item in [menu itemArray]) {
    if (![item isSeparatorItem]) {
      [titles addObject:[item title]];
    }
  }
  return titles;
}

static NSMenuItem *ItemTitled(NSMenu *menu, NSString *title)
{
  for (NSMenuItem *item in [menu itemArray]) {
    if ([[item title] isEqualToString:title]) {
      return item;
    }
  }
  return nil;
}

static NSDragOperation OperationFor(GWDockWindowController *dock, NSArray *paths, NSPoint point)
{
  FakeDrag *drag = [[[FakeDrag alloc] init] autorelease];
  drag.board = [[[FakePasteboard alloc] init] autorelease];
  drag.board.paths = paths;
  /* The point is in the view; the drag knows it in the window. */
  drag.location = [[dock valueForKey:@"_view"] convertPoint:point toView:nil];
  NSDragOperation operation = [dock dropOperation:(id<NSDraggingInfo>)drag];
  [dock dragEnded];
  return operation;
}

static BOOL DropOn(GWDockWindowController *dock, NSArray *paths, NSPoint point)
{
  FakeDrag *drag = [[[FakeDrag alloc] init] autorelease];
  drag.board = [[[FakePasteboard alloc] init] autorelease];
  drag.board.paths = paths;
  drag.location = [[dock valueForKey:@"_view"] convertPoint:point toView:nil];
  BOOL done = [dock performDrop:(id<NSDraggingInfo>)drag];
  [dock dragEnded];
  return done;
}

/* A place on the bar that no tile covers. */
static NSPoint EmptyPlace(GWDockWindowController *dock)
{
  GWScreenEdge edge = (GWScreenEdge)[[dock valueForKey:@"_edge"] integerValue];
  NSRect window = [dock windowFrame];
  return edge == GWScreenEdgeBottom ? NSMakePoint(2, 8) : NSMakePoint(8, NSHeight(window) - 2);
}

static NSDictionary *Entry(NSString *name, NSString *path)
{
  return @{ @"name" : name, @"path" : path };
}

@interface Observer : NSObject
@property (nonatomic, retain) NSMutableArray *thicknesses; /* the notices' user info */
@end
@implementation Observer
@synthesize thicknesses;
- (void)note:(NSNotification *)note
{
  [thicknesses addObject:note.userInfo];
}
@end

/* Stands in for the application's delegate and its desktop: records the
 * presses that put a stack away, as the desktop hears of them. */
@interface PressRecorder : NSObject
@property (nonatomic) NSUInteger presses;
@property (nonatomic) NSPoint point;
@property (nonatomic, assign) NSWindow *window;
@property (nonatomic) NSRect area;
@end
@implementation PressRecorder
@synthesize presses, point, window, area;
- (id)desktop
{
  return self;
}
- (void)stackPutAwayByPressAt:(NSPoint)at window:(NSWindow *)dockWindow takesPointerIn:(NSRect)taken
{
  presses++;
  point = at;
  window = dockWindow;
  area = taken;
}
@end

/* Stands in for the desktop's view that takes drops: records what it is
 * asked and where the drag is in its window. */
@interface DropRecorder : NSView
@property (nonatomic) NSUInteger entered;
@property (nonatomic) NSUInteger updated;
@property (nonatomic) NSUInteger exited;
@property (nonatomic) NSUInteger performed;
@property (nonatomic) NSPoint location;
@end
@implementation DropRecorder
@synthesize entered, updated, exited, performed, location;
- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)info
{
  entered++;
  location = [info draggingLocation];
  return NSDragOperationCopy;
}
- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)info
{
  updated++;
  location = [info draggingLocation];
  return NSDragOperationCopy;
}
- (void)draggingExited:(id<NSDraggingInfo>)info
{
  exited++;
}
- (BOOL)performDragOperation:(id<NSDraggingInfo>)info
{
  performed++;
  location = [info draggingLocation];
  return YES;
}
@end

/* Stands in for the application's delegate and its desktop. */
@interface DesktopStandIn : NSObject
@property (nonatomic, assign) NSView *dropView;
@end
@implementation DesktopStandIn
@synthesize dropView;
- (id)desktop
{
  return self;
}
@end

/* Stands in for a GNUstep application the Dock asks on the name it
 * serves: records the requests. */
@interface RequestRecorder : NSObject
@property (nonatomic, retain) NSMutableArray *requests;
@end
@implementation RequestRecorder
@synthesize requests;
- (void)note:(NSString *)request
{
  if (requests == nil) {
    self.requests = [NSMutableArray array];
  }
  [requests addObject:request];
}
- (void)hide:(id)sender
{
  [self note:@"hide"];
}
- (void)unhide:(id)sender
{
  [self note:@"unhide"];
}
- (void)terminate:(id)sender
{
  [self note:@"terminate"];
}
@end

/* The application the Dock finds serving a tile's name, nil for none. */
static RequestRecorder *ServingApplication;

static id ServingApplicationOf(id self, SEL _cmd, GWDockTile *tile)
{
  return ServingApplication;
}

/* Windows below 9 belong to the process 77777, the others to none. */
static int ProcessOfWindow(id self, SEL _cmd, NSNumber *window)
{
  return [window intValue] < 9 ? 77777 : 0;
}

static GWClientWindow *ClientWindow(unsigned long number, int pid, BOOL mapped, BOOL minimized)
{
  return [[[GWClientWindow alloc] initWithID:number
                                       title:@"w"
                                       class:@"Alpha"
                                    instance:@"alpha"
                                         pid:pid
                                      hidden:minimized
                                skipsTaskbar:NO
                                      mapped:mapped] autorelease];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString
                                         stringWithFormat:@"t_DockController-%d", (int)getpid()]];
  NSFileManager *manager = [NSFileManager defaultManager];
  [manager removeItemAtPath:root error:NULL];
  UseMemoryDefaults();
  ShimIsolateFromSession();

  NSString *alpha = P(root, @"apps/Alpha.app");
  NSString *beta = P(root, @"apps/Beta.app");
  NSString *gamma = P(root, @"apps/Gamma.app");
  NSString *copyOfAlpha = P(root, @"other/Alpha.app");
  NSString *docs = P(root, @"docs/Docs");
  NSString *more = P(root, @"docs/My.Folder");
  NSString *gone = P(root, @"docs/Gone");
  NSString *delta = P(root, @"apps/Delta.app");
  NSString *link = P(root, @"links/Alpha.app");
  NSString *note = P(root, @"files/note.txt");
  NSString *bundle = P(root, @"files/Thing.bundle");
  NSString *fake = P(root, @"files/Fake.app");
  for (NSString *folder in @[ alpha, beta, gamma, delta, copyOfAlpha, docs, more, gone, bundle ]) {
    MakeFolder(folder);
  }
  MakeFolder(P(root, @"files"));
  MakeFolder(P(root, @"links"));
  [manager createSymbolicLinkAtPath:link withDestinationPath:alpha error:NULL];
  [@"x" writeToFile:note atomically:YES encoding:NSUTF8StringEncoding error:NULL];
  [@"x" writeToFile:fake atomically:YES encoding:NSUTF8StringEncoding error:NULL];

  GWDockWindowController *dock = nil;
  Observer *observer = nil;
  NSMenu *menu = nil;
  NSWindow *window = nil;
  GWDockTile *alphaTile = nil;
  NSRect frame, bar;

  START_SET("S-DOCK-015 Q-B-0149 folder tiles are for directories only")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  StartCompositor();
  PASS(ShimIsPlainFolder(docs) && !ShimIsPlainFolder(bundle) && !ShimIsPlainFolder(note) &&
           !ShimIsPlainFolder(P(root, @"missing")),
       "only a directory that is not a package is a plain folder");
  PASS(!ShimIsPlainFolder(alpha), "an application is a package, not a folder to keep");
  PASS(ShimIsApplicationPath(alpha) && !ShimIsApplicationPath(fake) && !ShimIsApplicationPath(docs),
       "an application is a directory with the application extension");
  dock = MakeDock(@{@"folders" : @[ docs, bundle, note, P(root, @"missing"), more, alpha, gone ]});
  PASS_EQUAL(Names(dock, GWDockTileFolder), (@[ @"Docs", @"My.Folder", @"Gone" ]),
             "a package, a file, an invalid path and an application are never kept as folders");
  PASS_EQUAL([Memory.store objectForKey:@"folders"], (@[ docs, more, gone ]),
             "the stored list is rewritten without them");
  PASS(TileNamed(dock, @"My.Folder") != nil,
       "a folder tile shows the folder's name, extension and all");
  GWDockTile *folderTile = TileNamed(dock, @"Docs");
  PASS(![folderTile matchesApplicationName:@"Docs" path:docs] &&
           [dock applicationTileFor:@"Docs" path:docs] == nil,
       "a kept folder is never treated as an application, whatever its name is");
  /* Deleted: it leaves the Dock like an application that is gone. */
  [manager removeItemAtPath:gone error:NULL];
  [dock checkLiveness:[NSDate timeIntervalSinceReferenceDate] + 100];
  PASS(TileNamed(dock, @"Gone") == nil && TileNamed(dock, @"Docs") != nil,
       "a kept folder that is deleted leaves the Dock like an application that is gone");
  END_SET("S-DOCK-015 Q-B-0149 folder tiles are for directories only")

  START_SET("S-DOCK-019 Q-B-0149 restoring the kept applications")
  /* A name is looked up in the system's list of applications, which knows
   * an application only once the services list has been rebuilt after it
   * was installed: ask the list, not the disk. */
  BOOL haveTextEdit =
      ShimIsApplicationPath([[NSWorkspace sharedWorkspace] fullPathForApplication:@"TextEdit"]);
  NSMutableDictionary *stored = [NSMutableDictionary dictionary];
  [stored setObject:Entry(@"Beta", beta) forKey:@"10"];
  [stored setObject:Entry(@"Alpha", alpha) forKey:@"2"];
  [stored setObject:Entry(@"Gone", @"/nowhere/Gone.app") forKey:@"3"];
  [stored setObject:Entry(@"Fake", fake) forKey:@"4"];
  [stored setObject:@"NoSuchApplication" forKey:@"5"];
  if (haveTextEdit) {
    [stored setObject:Entry(@"TextEdit", @"/nowhere/TextEdit.app") forKey:@"1"];
  }
  dock = MakeDock(@{ @"applications" : stored });
  NSArray *expected = haveTextEdit ? @[ @"TextEdit", @"Alpha", @"Beta" ] : @[ @"Alpha", @"Beta" ];
  PASS_EQUAL(
      Names(dock, GWDockTileApplication), expected,
      "entries are read in position order, numerically; a missing path is looked up by name; "
      "what finds no application is dropped");
  PASS(!ShimIsApplicationPath(fake) && TileNamed(dock, @"Fake") == nil,
       "a tile is made only for something that really is an application");
  NSDictionary *rewritten = [Memory.store objectForKey:@"applications"];
  PASS([rewritten count] == [expected count],
       "the stored list is rewritten without the dropped entries");
  BOOL stray = NO;
  for (NSDictionary *entry in [rewritten allValues]) {
    NSString *path = [entry objectForKey:@"path"];
    stray = stray || ![path hasSuffix:@".app"] ||
            [path isEqualToString:[[NSBundle mainBundle] bundlePath]];
  }
  PASS(!stray && ((GWDockTile *)[Tiles(dock) firstObject]).kind == GWDockTileWorkspace &&
           ((GWDockTile *)[Tiles(dock) lastObject]).kind == GWDockTileTrash,
       "the Workspace tile and the Trash tile are first and last, and not stored");
  dock = MakeDock(@{@"applications" : @{ @"0" : Entry(@"Gone", @"/nowhere/Gone.app") }});
  PASS([Memory.store objectForKey:@"applications"] == nil,
       "the key is removed when nothing is left");
  END_SET("S-DOCK-019 Q-B-0149 restoring the kept applications")

  START_SET("S-DOCK-003 Q-B-0199 the edge of the Dock")
  PASS_EQUAL([[MakeDock(
                 @{@"dockposition" : @0}) valueForKey:@"_edge"] description],
             [@(GWScreenEdgeLeft) description], "0 is the left edge");
  PASS_EQUAL([[MakeDock(
                 @{@"dockposition" : @1}) valueForKey:@"_edge"] description],
             [@(GWScreenEdgeRight) description], "1 is the right edge");
  PASS_EQUAL([[MakeDock(
                 @{@"dockposition" : @2}) valueForKey:@"_edge"] description],
             [@(GWScreenEdgeBottom) description], "2 is the bottom edge");
  PASS_EQUAL([[MakeDock(@{}) valueForKey:@"_edge"] description], [@(GWScreenEdgeRight) description],
             "the default is the right edge");
  dock = MakeDock(@{@"dockposition" : @0});
  [Memory.store setObject:@7 forKey:@"dockposition"];
  [dock readSettings];
  PASS_EQUAL([[dock valueForKey:@"_edge"] description], [@(GWScreenEdgeLeft) description],
             "an unknown value is ignored and leaves the edge as it is");
  observer = [[[Observer alloc] init] autorelease];
  observer.thicknesses = [NSMutableArray array];
  [[NSNotificationCenter defaultCenter] addObserver:observer
                                           selector:@selector(note:)
                                               name:GWDockReservationDidChangeNotification
                                             object:dock];
  menu = [dock dividerMenu];
  NSMenuItem *bottom = ItemTitled([ItemTitled(menu, @"Position on Screen") submenu], @"Bottom");
  [(id)[bottom target] performSelector:[bottom action] withObject:bottom];
  PASS([[Memory.store objectForKey:@"dockposition"] integerValue] == 2,
       "choosing an edge is stored at once, with the stored value of the edge");
  PASS_EQUAL([[dock valueForKey:@"_edge"] description], [@(GWScreenEdgeBottom) description],
             "and the Dock takes the edge");
  PASS(NSWidth([dock windowFrame]) > NSHeight([dock windowFrame]),
       "and is laid out along the bottom");
  NSDictionary *last = [observer.thicknesses lastObject];
  PASS(last != nil && [[last objectForKey:GWDockEdgeKey] integerValue] == GWScreenEdgeBottom,
       "and the desktop and the strut are told (S-DESK-011)");
  [[NSNotificationCenter defaultCenter] removeObserver:observer];
  END_SET("S-DOCK-003 Q-B-0199 the edge of the Dock")

  START_SET("S-DOCK-053 Q-B-0130 the style of the Dock")
  PASS([MakeDock(@{}) style] == 0, "the default is Classic");
  PASS([MakeDock(@{@"dockstyle" : @0}) style] == 0, "0 is Classic");
  PASS([MakeDock(@{@"dockstyle" : @1}) style] == 1, "1 is Modern");
  PASS([MakeDock(@{@"dockstyle" : @2}) style] == 2, "2 is 3D");
  PASS([MakeDock(
           @{@"dockstyle" : @3}) style] == 0 &&
           [MakeDock(
               @{@"dockstyle" : @99}) style] == 0 &&
           [MakeDock(
               @{@"dockstyle" : @-1}) style] == 0,
       "a value from a later version is Classic, never an unstyled Dock");
  dock = MakeDock(@{@"dockstyle" : @1});
  [Memory.store setObject:@2 forKey:@"dockstyle"];
  PASS([dock style] == 2, "a style written by hand is followed while running");
  END_SET("S-DOCK-053 Q-B-0130 the style of the Dock")

  START_SET("S-DOCK-047 Q-B-0186 a press elsewhere is learned from the window's events")
  dock = MakeDock(@{@"dockposition" : @1, @"folders" : @[ docs ]});
  GWDockTile *openTile = TileNamed(dock, @"Docs");
  NSPoint openAt = CentreOf(dock, openTile);
  [dock pressAt:openAt];
  [dock releaseAt:openAt clicks:1];
  NSPanel *openPanel = [[dock valueForKey:@"_stack"] valueForKey:@"_panel"];
  NSPoint inside = NSMakePoint(NSWidth([openPanel frame]) / 2, NSHeight([openPanel frame]) / 2);
  /* A left press inside would land on the footer button of an empty folder
   * and wait for its release, so the press inside is a right one. */
  NSEvent * (^pressAt)(NSPoint, NSEventType) = ^NSEvent *(NSPoint where, NSEventType type) {
    return [NSEvent mouseEventWithType:type
                              location:where
                         modifierFlags:0
                             timestamp:0
                          windowNumber:[openPanel windowNumber]
                               context:nil
                           eventNumber:0
                            clickCount:1
                              pressure:1];
  };
  [openPanel sendEvent:pressAt(inside, NSRightMouseDown)];
  PASS([dock valueForKey:@"_stack"] != nil, "a press in the stack leaves it open");
  PressRecorder *recorder = [[PressRecorder new] autorelease];
  [NSApp setDelegate:(id)recorder];
  NSPoint panelOrigin = [openPanel frame].origin;
  [openPanel sendEvent:pressAt(NSMakePoint(-40, -40), NSLeftMouseDown)];
  PASS([dock valueForKey:@"_stack"] == nil && ![openPanel isVisible],
       "a press outside it, passed on by its window, puts it away");
  PASS(recorder.presses == 1 &&
           NSEqualPoints(recorder.point, NSMakePoint(panelOrigin.x - 40, panelOrigin.y - 40)) &&
           recorder.window == [dock window],
       "S-DESK-005 the desktop hears of the press at its point on the screen");
  NSRect dockFrame = [[dock window] frame];
  /* The Dock is at the right edge here, so the bar is the window's right
   * part. */
  PASS(NSContainsRect(dockFrame, recorder.area) && NSMaxX(recorder.area) == NSMaxX(dockFrame) &&
           NSWidth(recorder.area) > 0 && NSWidth(recorder.area) < NSWidth(dockFrame),
       "S-DESK-005 with the bar at rest as the part of the Dock that takes the pointer");
  [openPanel sendEvent:pressAt(NSMakePoint(-40, -40), NSLeftMouseDown)];
  PASS([dock valueForKey:@"_stack"] == nil, "a second press is harmless");
  PASS(recorder.presses == 1, "and is not told again");
  [NSApp setDelegate:nil];
  END_SET("S-DOCK-047 Q-B-0186 a press elsewhere is learned from the window's events")

  START_SET("S-DOCK-047 Q-B-0186 a stack is put away")
  dock = MakeDock(@{@"dockposition" : @1, @"folders" : @[ docs ]});
  GWDockTile *stackTile = TileNamed(dock, @"Docs");
  NSPoint stackAt = CentreOf(dock, stackTile);
  [dock pressAt:stackAt];
  [dock releaseAt:stackAt clicks:1];
  PASS([dock valueForKey:@"_stack"] != nil, "a click on a folder tile opens its stack");
  [dock pressAt:stackAt];
  [dock releaseAt:stackAt clicks:1];
  PASS([dock valueForKey:@"_stack"] == nil, "a click on the tile of the open stack puts it away");
  [dock pressAt:stackAt];
  [dock releaseAt:stackAt clicks:1];
  id stack = [dock valueForKey:@"_stack"];
  NSPanel *stackPanel = [stack valueForKey:@"_panel"];
  PASS(stackPanel != nil && [stackPanel isVisible], "the open stack has a window on the screen");
  NSEvent *escape = [NSEvent keyEventWithType:NSKeyDown
                                     location:NSZeroPoint
                                modifierFlags:0
                                    timestamp:0
                                 windowNumber:[stackPanel windowNumber]
                                      context:nil
                                   characters:@"\e"
                  charactersIgnoringModifiers:@"\e"
                                    isARepeat:NO
                                      keyCode:53];
  [stackPanel keyDown:escape];
  PASS([dock valueForKey:@"_stack"] == nil && ![stackPanel isVisible],
       "the Escape key puts it away");
  [dock pressAt:stackAt];
  [dock releaseAt:stackAt clicks:1];
  stack = [dock valueForKey:@"_stack"];
  stackPanel = [stack valueForKey:@"_panel"];
  [dock removeTileFromList:stackTile];
  PASS([dock valueForKey:@"_stack"] == nil && ![stackPanel isVisible],
       "its tile going away puts it away");
  END_SET("S-DOCK-047 Q-B-0186 a stack is put away")

  START_SET("Q-A-0285 the Dock takes a new theme's pictures")
  dock = MakeDock(@{@"dockposition" : @1, @"folders" : @[ docs ]});
  NSImage *stale = [[[NSImage alloc] initWithSize:NSMakeSize(4, 4)] autorelease];
  GWDockTile *folderTile = TileNamed(dock, @"Docs");
  GWDockTile *trashTile = [Tiles(dock) lastObject];
  folderTile.image = stale;
  trashTile.image = stale;
  [[NSNotificationCenter defaultCenter] postNotificationName:GSThemeDidActivateNotification
                                                      object:nil];
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
  PASS(folderTile.image != nil && folderTile.image != stale,
       "a folder tile fetches its picture again");
  PASS(trashTile.kind == GWDockTileTrash && trashTile.image != nil && trashTile.image != stale,
       "the Trash fetches its picture again");
  END_SET("Q-A-0285 the Dock takes a new theme's pictures")

  START_SET("S-DOCK-001 S-DOCK-006 the Dock window and Show Dock")
  dock = MakeDock(@{@"dockposition" : @1});
  window = [dock window];
  PASS([window isKindOfClass:[NSPanel class]] && [(NSPanel *)window isFloatingPanel],
       "the Dock is its own floating panel");
  PASS(![window canBecomeKeyWindow] && ![window canBecomeMainWindow], "never key or main");
  observer = [[[Observer alloc] init] autorelease];
  observer.thicknesses = [NSMutableArray array];
  [[NSNotificationCenter defaultCenter] addObserver:observer
                                           selector:@selector(note:)
                                               name:GWDockReservationDidChangeNotification
                                             object:dock];
  [dock showDock];
  PASS([window isVisible], "showing the Dock puts the window on the screen");
  PASS([window level] == NSDockWindowLevel, "its level is the Dock's, above windows");
  [window setLevel:NSNormalWindowLevel];
  [dock applicationDidActivate];
  PASS([window level] == NSDockWindowLevel, "the level is set again after every order-front");
  PASS([[[observer.thicknesses lastObject] objectForKey:GWDockThicknessKey] doubleValue] > 0,
       "the Dock reserves the room of its bar");
  [Memory.store setObject:@YES forKey:@"hidedock"];
  [dock defaultsChanged:nil];
  PASS(![window isVisible], "hidedock hides the window at once");
  PASS([[[observer.thicknesses lastObject] objectForKey:GWDockThicknessKey] doubleValue] == 0,
       "and the desktop's usable area takes no space for it");
  [Memory.store setObject:@NO forKey:@"hidedock"];
  [dock defaultsChanged:nil];
  PASS([window isVisible] &&
           [[[observer.thicknesses lastObject] objectForKey:GWDockThicknessKey] doubleValue] > 0,
       "switching it back brings the window and its strut back");
  [[NSNotificationCenter defaultCenter] removeObserver:observer];
  END_SET("S-DOCK-001 S-DOCK-006 the Dock window and Show Dock")

  START_SET("S-DOCK-072 a Dock at rest wakes nothing")
  NSString *kept = P(root, @"KeptAtRest");
  MakeFolder(kept);
  dock = MakeDock(@{@"folders" : @[ kept ]});
  PASS([dock valueForKey:@"_timer"] == nil, "a Dock not yet shown has no timer");
  [dock showDock];
  PASS([dock valueForKey:@"_timer"] != nil, "showing it reads the pointer once");
  [dock tick:nil];
  PASS([dock valueForKey:@"_timer"] == nil, "at rest the timer is gone");
  GWDockTile *restTile = TileNamed(dock, @"KeptAtRest");
  [dock beginBounceOfTile:restTile];
  [dock tick:nil];
  PASS([dock valueForKey:@"_timer"] != nil, "a bouncing tile gets its frames");
  restTile.bounce = nil;
  [dock tick:nil];
  PASS([dock valueForKey:@"_timer"] == nil, "and none once the bounce is over");
  [dock pointerDidShow];
  [dock tick:nil];
  PASS([dock valueForKey:@"_timer"] != nil, "a pointer event on the Dock starts the frames");
  [dock stopTimerAtRest:[NSDate timeIntervalSinceReferenceDate] + 1];
  PASS([dock valueForKey:@"_timer"] == nil, "which end when the pointer has left");
  /* With no timer and nobody asking: the folder's own event tells. */
  [manager removeItemAtPath:kept error:NULL];
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:5];
  while (TileNamed(dock, @"KeptAtRest") != nil && [limit timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  }
  PASS(TileNamed(dock, @"KeptAtRest") == nil && [dock valueForKey:@"_timer"] == nil,
       "a kept folder that is deleted leaves the Dock with no timer running");
  /* One kept while the Dock runs is watched from then on, like one it
   * started with. */
  NSString *later =
      [[kept stringByDeletingLastPathComponent] stringByAppendingPathComponent:@"later/KeptLater"];
  [manager createDirectoryAtPath:later withIntermediateDirectories:YES attributes:nil error:NULL];
  [[dock window] orderOut:nil];
  dock = MakeDock(@{});
  [dock showDock];
  [dock keepPaths:@[ later ] atAlong:5000];
  PASS(TileNamed(dock, @"KeptLater") != nil, "a folder is kept while the Dock runs");
  [(NSMapTable *)[dock valueForKey:@"_growing"] removeAllObjects];
  [dock stopTimerAtRest:[NSDate timeIntervalSinceReferenceDate] + 1];
  PASS([dock valueForKey:@"_timer"] == nil, "the Dock is at rest again");
  /* No frame that happens to run looks for it: only the event can tell. */
  [dock setValue:@([NSDate timeIntervalSinceReferenceDate] + 1000) forKey:@"_lastLiveness"];
  [manager removeItemAtPath:later error:NULL];
  limit = [NSDate dateWithTimeIntervalSinceNow:5];
  while (TileNamed(dock, @"KeptLater") != nil && [limit timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runMode:NSDefaultRunLoopMode
                             beforeDate:[NSDate dateWithTimeIntervalSinceNow:0.05]];
  }
  PASS(TileNamed(dock, @"KeptLater") == nil && [dock valueForKey:@"_timer"] == nil,
       "and leaves by the event of its own folder when it is deleted");
  [[dock window] orderOut:nil];
  END_SET("S-DOCK-072 a Dock at rest wakes nothing")

  START_SET("S-DOCK-005 Q-B-0140 the input shape of the Dock")
  dock = MakeDock(@{@"dockposition" : @2});
  [dock showDock];
  frame = [dock windowFrame];
  bar = [dock restBar];
  NSRect atRest =
      NSMakeRect(NSMinX(bar), NSHeight(frame) - NSMaxY(bar), NSWidth(bar), NSHeight(bar));
  NSRect shape = [[dock valueForKey:@"_inputRect"] rectValue];
  PASS(NSEqualRects(shape, atRest) && NSHeight(shape) < NSHeight(frame),
       "at rest only the bar takes pointer input");
  [dock setValue:@YES forKey:@"_armed"];
  [dock updateInputShape];
  shape = [[dock valueForKey:@"_inputRect"] rectValue];
  PASS(NSEqualRects(shape, NSMakeRect(0, 0, NSWidth(frame), NSHeight(frame))),
       "once magnification is armed the whole room does");
  [dock updateInputShape];
  PASS(NSEqualRects([[dock valueForKey:@"_inputRect"] rectValue], shape),
       "asking again leaves the shape as it is");
  [dock setValue:@NO forKey:@"_armed"];
  [dock updateInputShape];
  PASS(NSEqualRects([[dock valueForKey:@"_inputRect"] rectValue], atRest),
       "and it goes back to the bar when the pointer is gone");
  END_SET("S-DOCK-005 Q-B-0140 the input shape of the Dock")

  START_SET("S-DOCK-085 a Dock without a compositing manager")
  StopCompositor();
  dock = MakeDock(@{@"dockposition" : @2});
  [dock showDock];
  frame = [dock windowFrame];
  /* The pointer's region at rest is the bar, in the window's pixels. */
  NSRect barInWindow = [[dock valueForKey:@"_inputRect"] rectValue];
  NSRect visible = NSZeroRect;
  PASS([dock room] == 0 && NSHeight(frame) == NSHeight(barInWindow),
       "the window has no room for magnification");
  PASS(VisibleRect(dock, &visible) && NSEqualRects(visible, barInWindow),
       "and shows nothing but its bar");
  GWDockTile *hopping = TileNamed(dock, @"Trash");
  hopping.bounce = [[[GWDockBounce alloc] initWithStart:0] autorelease];
  PASS([dock liftOfTile:hopping at:0.2] == 0, "no icon hops out of the bar");
  StartCompositor();
  dock = MakeDock(@{@"dockposition" : @2});
  [dock showDock];
  PASS([dock room] > 0 && !VisibleRect(dock, &visible), "with one it magnifies, unshaped");
  hopping = TileNamed(dock, @"Trash");
  hopping.bounce = [[[GWDockBounce alloc] initWithStart:0] autorelease];
  PASS([dock liftOfTile:hopping at:0.2] > 0, "and icons hop");
  END_SET("S-DOCK-085 a Dock without a compositing manager")

  START_SET("S-DOCK-005 a drag beside the bar is the desktop's")
  dock = MakeDock(@{@"dockposition" : @2});
  [dock showDock];
  NSView *dockView = [dock valueForKey:@"_view"];
  bar = [dock restBar];
  NSRect room = [dockView bounds];
  NSPoint beside = NSMakePoint(NSMinX(room) + 2, NSMaxY(room) - 2);
  if (NSPointInRect(beside, bar)) {
    beside = NSMakePoint(NSMaxX(room) - 2, NSMinY(room) + 2);
  }
  NSWindow *deskWindow = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 800, 600)
                                                     styleMask:NSBorderlessWindowMask
                                                       backing:NSBackingStoreBuffered
                                                         defer:YES];
  DropRecorder *recorderView =
      [[[DropRecorder alloc] initWithFrame:NSMakeRect(0, 0, 800, 600)] autorelease];
  [deskWindow setContentView:recorderView];
  DesktopStandIn *standIn = [[DesktopStandIn new] autorelease];
  standIn.dropView = recorderView;
  [NSApp setDelegate:(id)standIn];
  FakeDrag *beside1 = [[[FakeDrag alloc] init] autorelease];
  beside1.board = [[[FakePasteboard alloc] init] autorelease];
  beside1.board.paths = @[ docs ];
  beside1.location = [dockView convertPoint:beside toView:nil];
  NSPoint wanted =
      [deskWindow convertScreenToBase:[[dock window] convertBaseToScreen:beside1.location]];
  PASS(!NSPointInRect(beside, bar), "the window reaches beside the bar");
  PASS([(id)dockView draggingEntered:(id<NSDraggingInfo>)beside1] == NSDragOperationCopy &&
           recorderView.entered == 1 && NSEqualPoints(recorderView.location, wanted),
       "a drag entering beside the bar enters the desktop, at its point there");
  [(id)dockView draggingUpdated:(id<NSDraggingInfo>)beside1];
  PASS(recorderView.updated == 1 && recorderView.entered == 1, "and moves over it there");
  FakeDrag *onBar = [[[FakeDrag alloc] init] autorelease];
  onBar.board = beside1.board;
  onBar.location = [dockView convertPoint:CentreOf(dock, TileNamed(dock, @"Trash")) toView:nil];
  PASS([(id)dockView draggingUpdated:(id<NSDraggingInfo>)onBar] == NSDragOperationMove &&
           recorderView.exited == 1,
       "onto the bar it leaves the desktop and the Dock answers");
  [(id)dockView draggingUpdated:(id<NSDraggingInfo>)beside1];
  PASS(recorderView.entered == 2 && [[dock valueForKey:@"_trashShowsEject"] boolValue] == NO,
       "back beside the bar it enters the desktop again");
  PASS([(id)dockView performDragOperation:(id<NSDraggingInfo>)beside1] &&
           recorderView.performed == 1,
       "a drop beside the bar is the desktop's");
  [NSApp setDelegate:nil];
  [deskWindow release];
  END_SET("S-DOCK-005 a drag beside the bar is the desktop's")

  START_SET("S-DOCK-022 Q-B-0166 the launch process is recorded only when none is known")
  NSTask *first = [NSTask launchedTaskWithLaunchPath:@"/bin/sleep" arguments:@[ @"30" ]];
  dock = MakeDock(@{});
  [dock noteLaunchOf:@"Gamma" path:gamma pid:[first processIdentifier]];
  GWDockTile *launched = TileNamed(dock, @"Gamma");
  PASS(launched != nil && launched.pid == [first processIdentifier] && launched.running,
       "a launch notice makes a tile with the process it names");
  [dock noteLaunchOf:@"Gamma" path:gamma pid:(int)getppid()];
  PASS(launched.pid == [first processIdentifier] && [Names(dock, GWDockTileApplication) count] == 1,
       "a later notice naming another process does not replace it, nor make a second tile");
  [first terminate];
  [first waitUntilExit];
  END_SET("S-DOCK-022 Q-B-0166 the launch process is recorded only when none is known")

  START_SET("S-DOCK-022 a launch bounces from the request on, whoever asked")
  NSTask *started = [NSTask launchedTaskWithLaunchPath:@"/bin/sleep" arguments:@[ @"30" ]];
  dock = MakeDock(@{});
  NSDictionary *launch =
      [@{ @"NSApplicationName" : @"Gamma", @"NSApplicationPath" : gamma } retain];
  [[NSNotificationCenter defaultCenter]
      postNotificationName:GWLauncherWillStartApplicationNotification
                    object:nil
                  userInfo:launch];
  GWDockTile *gammaTile = [[TileNamed(dock, @"Gamma") retain] autorelease];
  NSTimeInterval now = [NSDate timeIntervalSinceReferenceDate];
  PASS(gammaTile != nil && gammaTile.launchState == GWLaunchStateLaunching,
       "the launcher's request puts a tile for an application not in the Dock there at once");
  PASS(gammaTile.bounce != nil && [gammaTile.bounce isBouncingAt:now],
       "and it bounces before the process is started, in the same turn of the run loop");
  NSDictionary *done = [[NSDictionary alloc]
      initWithObjectsAndKeys:@"Gamma", @"NSApplicationName", gamma, @"NSApplicationPath",
                             @([started processIdentifier]), @"NSApplicationProcessIdentifier",
                             nil];
  [[NSNotificationCenter defaultCenter]
      postNotificationName:GWLauncherDidStartApplicationNotification
                    object:nil
                  userInfo:done];
  PASS(gammaTile.pid == [started processIdentifier], "the started process is the launch's");
  [dock applicationDidLaunch:[NSNotification notificationWithName:@"launched"
                                                           object:nil
                                                         userInfo:done]];
  now = [NSDate timeIntervalSinceReferenceDate];
  PASS(gammaTile.running && [gammaTile.bounce isBouncingAt:now] &&
           [Names(dock, GWDockTileApplication) count] == 1,
       "its own notice shows the running dot and the bounce waits for the window, one tile");
  [dock applicationEnded:gammaTile];
  PASS(TileNamed(dock, @"Gamma") == nil &&
           ![gammaTile.bounce isBouncingAt:[NSDate timeIntervalSinceReferenceDate]],
       "the end of the process stops the bounce and takes the tile away");
  [started terminate];
  [started waitUntilExit];
  [done release];

  dock = MakeDock(@{});
  [[NSNotificationCenter defaultCenter]
      postNotificationName:GWLauncherWillStartApplicationNotification
                    object:nil
                  userInfo:launch];
  gammaTile = [[TileNamed(dock, @"Gamma") retain] autorelease];
  NSDictionary *failed = [NSDictionary
      dictionaryWithObjectsAndKeys:@"Gamma", @"NSApplicationName", gamma, @"NSApplicationPath", @0,
                                   @"NSApplicationProcessIdentifier", nil];
  [[NSNotificationCenter defaultCenter]
      postNotificationName:GWLauncherDidStartApplicationNotification
                    object:nil
                  userInfo:failed];
  PASS(TileNamed(dock, @"Gamma") == nil &&
           ![gammaTile.bounce isBouncingAt:[NSDate timeIntervalSinceReferenceDate]],
       "a start that failed stops the bounce");
  [launch release];
  END_SET("S-DOCK-022 a launch bounces from the request on, whoever asked")

  START_SET("S-DOCK-022 the running applications are adopted from whatever list arrives")
  /* Another process holding the workspace name answered with a list of
   * numbers; the Dock was built from it and the start-up ended there. */
  NSTask *running = [NSTask launchedTaskWithLaunchPath:@"/bin/sleep" arguments:@[ @"30" ]];
  dock = MakeDock(@{});
  BOOL threw = NO;
  @try {
    [dock adoptLaunchedApplications:@[
      @1, @"Gamma",
      @{@"NSApplicationName" : @2,
        @"NSApplicationPath" : @[]},
      @{
        @"NSApplicationName" : @"Gamma",
        @"NSApplicationPath" : gamma,
        @"NSApplicationProcessIdentifier" : @([running processIdentifier])
      }
    ]];
    [dock adoptLaunchedApplications:@{ @"NSApplicationName" : @"Gamma" }];
    [dock adoptLaunchedApplications:@"Gamma"];
  }
  @catch (NSException *exception) {
    threw = YES;
  }
  PASS(!threw, "entries that are no application descriptions are passed over");
  PASS(TileNamed(dock, @"Gamma").pid == [running processIdentifier],
       "the description among them is adopted");
  [running terminate];
  [running waitUntilExit];
  END_SET("S-DOCK-022 the running applications are adopted from whatever list arrives")

  START_SET("S-PREF-401 an application launched from the Dock is made known to the list")
  dock = MakeDock(@{});
  NSString *unseen = @"/nonexistent-dock-test/Unseen.app";
  GWDockTile *unseenTile = [[GWDockTile alloc] initWithKind:GWDockTileApplication
                                                       name:@"Unseen"
                                                       path:unseen];
  [GWStubNotedApplications() removeAllObjects];
  [(id)dock performSelector:@selector(launch:) withObject:unseenTile];
  PASS([GWStubNotedApplications() isEqual:@[ unseen ]],
       "a launch from a tile tells the application list of its bundle");
  [GWStubNotedApplications() removeAllObjects];
  [(id)dock performSelector:@selector(bringToFront:) withObject:unseenTile];
  PASS([GWStubNotedApplications() isEqual:@[ unseen ]],
       "so does the launch that follows a running application found gone");
  END_SET("S-PREF-401 an application launched from the Dock is made known to the list")

  START_SET("S-DOCK-031 one click opens a tile whatever the stored settings say")
  /* A value left by an older version must not make the Dock wait for a
   * second click: the Dock has no such setting. */
  dock = MakeDock(@{
    @"applications" : @{ @"0" : Entry(@"Alpha", alpha), @"1" : Entry(@"Beta", beta) },
    @"singleclicklaunch" : @NO
  });
  GWDockTile *clicked = TileNamed(dock, @"Alpha");
  NSPoint clickAt = CentreOf(dock, clicked);
  [dock pressAt:clickAt];
  [dock releaseAt:clickAt clicks:1];
  PASS(clicked.launchState == GWLaunchStateLaunching,
       "one click launches a stopped application although singleclicklaunch is stored off");
  /* The tile under a still pointer moves while the Dock grows; a release a
   * few points from the press is the same click. */
  clicked = TileNamed(dock, @"Beta");
  NSRect clickedFrame = FrameOf(dock, clicked);
  clickAt = NSMakePoint(NSMaxX(clickedFrame) - 1, NSMidY(clickedFrame));
  [dock pressAt:clickAt];
  [dock releaseAt:NSMakePoint(clickAt.x + 3, clickAt.y) clicks:1];
  PASS(clicked.launchState == GWLaunchStateLaunching,
       "a release a few points off the pressed tile still opens it");
  [NSObject cancelPreviousPerformRequestsWithTarget:dock];
  END_SET("S-DOCK-031 one click opens a tile whatever the stored settings say")

  START_SET("S-DOCK-031 S-DOCK-049 a press right after a jump hits the tile drawn there")
  /* The pointer jumps along the magnified bar and presses before the next
   * frame reads it: the press is laid out for its own point, so it lands on
   * the tile drawn under it, not on one of the layout left behind. */
  dock = MakeDock(@{
    @"applications" : @{ @"0" : Entry(@"Alpha", alpha), @"1" : Entry(@"Beta", beta) },
    @"folders" : @[ docs ]
  });
  NSMutableArray *staleFrames = [dock valueForKey:@"_frames"];
  NSArray *restFrames = [dock valueForKey:@"_restFrames"];
  NSRect lastRest = [[restFrames lastObject] rectValue];
  NSPoint jumpAt = NSMakePoint(NSMidX(lastRest) - NSWidth(lastRest) / 3, NSMinY(lastRest) + 2);
  [dock setValue:@1 forKey:@"_progress"];
  [dock setValue:@(AlongOf(dock, jumpAt)) forKey:@"_pointerAlong"];
  NSMutableArray *drawnThere = [NSMutableArray array];
  [dock computeFramesInto:drawnThere progress:1];
  NSUInteger drawnIndex = NSNotFound;
  for (NSUInteger i = 0; i < [drawnThere count]; i++) {
    if (NSPointInRect(jumpAt, [[drawnThere objectAtIndex:i] rectValue])) {
      drawnIndex = i;
    }
  }
  NSRect firstRest = [[restFrames objectAtIndex:0] rectValue];
  [dock setValue:@(AlongOf(dock, NSMakePoint(NSMidX(firstRest), NSMidY(firstRest))))
          forKey:@"_pointerAlong"];
  [dock computeFramesInto:staleFrames progress:1];
  NSUInteger staleIndex = NSNotFound;
  for (NSUInteger i = 0; i < [staleFrames count]; i++) {
    if (NSPointInRect(jumpAt, [[staleFrames objectAtIndex:i] rectValue])) {
      staleIndex = i;
    }
  }
  PASS(drawnIndex != NSNotFound && drawnIndex != staleIndex,
       "the layout for the old pointer has another tile, or none, at the new point");
  [dock pressAt:jumpAt];
  PASS([dock valueForKey:@"_pressed"] == [Tiles(dock) objectAtIndex:drawnIndex],
       "the press takes the tile the magnified Dock draws under the new point");
  [dock releaseAt:jumpAt clicks:1];
  [NSObject cancelPreviousPerformRequestsWithTarget:dock];
  END_SET("S-DOCK-031 S-DOCK-049 a press right after a jump hits the tile drawn there")

  START_SET("S-DOCK-031 S-DOCK-045 a click counts once, whatever count it arrives with")
  /* The first press of a pair went elsewhere (another window, the window
   * manager): the second arrives counted as a double click and is the only
   * click the Dock sees. */
  dock = MakeDock(@{@"applications" : @{ @"0" : Entry(@"Alpha", alpha) }});
  GWDockTile *lone = TileNamed(dock, @"Alpha");
  NSPoint loneAt = CentreOf(dock, lone);
  [dock pressAt:loneAt];
  [dock releaseAt:loneAt clicks:2];
  PASS(lone.launchState == GWLaunchStateLaunching,
       "a click counted as the second of a pair launches when no first one opened the tile");
  [NSObject cancelPreviousPerformRequestsWithTarget:dock];
  /* The second click of a real double click is still ignored. */
  dock = MakeDock(@{@"dockposition" : @1, @"folders" : @[ docs ]});
  GWDockTile *pairTile = TileNamed(dock, @"Docs");
  NSPoint pairAt = CentreOf(dock, pairTile);
  [dock pressAt:pairAt];
  [dock releaseAt:pairAt clicks:1];
  [dock pressAt:pairAt];
  [dock releaseAt:pairAt clicks:2];
  PASS([dock valueForKey:@"_stack"] != nil,
       "the second click of a double click does not put away the stack the first opened");
  [(GWDockStack *)[dock valueForKey:@"_stack"] close];
  END_SET("S-DOCK-031 S-DOCK-045 a click counts once, whatever count it arrives with")

  START_SET("S-DOCK-032 Q-B-0160 the menu of an application tile")
  dock = MakeDock(
      @{@"applications" : @{ @"0" : Entry(@"Alpha", alpha), @"1" : Entry(@"Beta", beta) }});
  alphaTile = TileNamed(dock, @"Alpha");
  GWDockTile *betaTile = TileNamed(dock, @"Beta");
  NSArray *idle = @[ @"Show In File Viewer", @"Open", @"Remove from Dock" ];
  PASS_EQUAL(Titles([dock menuAt:CentreOf(dock, betaTile)]), idle,
             "a pinned application that is not running: show, open and remove");
  [dock openTile:ItemTitled([dock menuAt:CentreOf(dock, betaTile)], @"Open")];
  PASS(betaTile.launchState == GWLaunchStateLaunching, "Open launches it");
  [NSObject cancelPreviousPerformRequestsWithTarget:dock];
  [betaTile handleLaunchEvent:GWLaunchEventEnded];
  [alphaTile handleLaunchEvent:GWLaunchEventDidLaunch];
  alphaTile.pid = 77777;
  NSArray *running =
      @[ @"Show In File Viewer", @"Hide", @"Bring to Front", @"Quit", @"Remove from Dock" ];
  PASS_EQUAL(Titles([dock menuAt:CentreOf(dock, alphaTile)]), running,
             "a running pinned application: hide, bring to front, quit and remove");
  alphaTile.pinned = NO;
  NSArray *unpinned =
      @[ @"Show In File Viewer", @"Hide", @"Bring to Front", @"Quit", @"Keep in Dock" ];
  PASS_EQUAL(Titles([dock menuAt:CentreOf(dock, alphaTile)]), unpinned,
             "a running application that is not kept offers Keep in Dock");
  [dock setValue:[NSMutableSet setWithObject:@77777] forKey:@"_hiddenPids"];
  menu = [dock menuAt:CentreOf(dock, alphaTile)];
  PASS(ItemTitled(menu, @"Show") != nil && ItemTitled(menu, @"Hide") == nil,
       "a hidden application offers Show");
  NSMenuItem *hide = ItemTitled(menu, @"Show");
  NSMenuItem *quit = ItemTitled(menu, @"Quit");
  NSMenuItem *front = ItemTitled(menu, @"Bring to Front");
  [alphaTile handleLaunchEvent:GWLaunchEventEnded];
  [dock hideTile:hide];
  [dock quitTile:quit];
  [dock bringTileToFront:front];
  PASS([[dock valueForKey:@"_hiddenPids"] containsObject:@77777] && !alphaTile.running &&
           alphaTile.pid == 0,
       "a choice for an application that ended while the menu was open does nothing");
  END_SET("S-DOCK-032 Q-B-0160 the menu of an application tile")

  START_SET("S-DOCK-032 hide, unhide and quit go to the application")
  /* The name an application serves is where the Dock reaches it. */
  class_replaceMethod([GWDockWindowController class], @selector(applicationProxyOf:),
                      (IMP)ServingApplicationOf, "@@:@");
  ServingApplication = [[RequestRecorder alloc] init];
  dock = MakeDock(@{@"applications" : @{ @"0" : Entry(@"Alpha", alpha) }});
  alphaTile = TileNamed(dock, @"Alpha");
  [alphaTile handleLaunchEvent:GWLaunchEventDidLaunch];
  alphaTile.pid = 77777;
  [dock hideTile:ItemTitled([dock menuAt:CentreOf(dock, alphaTile)], @"Hide")];
  PASS([ServingApplication.requests isEqual:@[ @"hide" ]],
       "Hide asks a GNUstep application to hide itself");
  menu = [dock menuAt:CentreOf(dock, alphaTile)];
  PASS(ItemTitled(menu, @"Show") != nil && ItemTitled(menu, @"Hide") == nil,
       "the menu then offers Show");
  [dock hideTile:ItemTitled(menu, @"Show")];
  PASS([ServingApplication.requests isEqual:(@[ @"hide", @"unhide" ])],
       "Show asks it to unhide itself");
  PASS(ItemTitled([dock menuAt:CentreOf(dock, alphaTile)], @"Hide") != nil,
       "and the menu offers Hide again");
  [dock quitTile:ItemTitled([dock menuAt:CentreOf(dock, alphaTile)], @"Quit")];
  PASS([[ServingApplication.requests lastObject] isEqual:@"terminate"],
       "Quit asks it to terminate itself");
  [NSObject cancelPreviousPerformRequestsWithTarget:dock];
  [ServingApplication release];
  ServingApplication = nil;
  [alphaTile handleLaunchEvent:GWLaunchEventEnded];
  END_SET("S-DOCK-032 hide, unhide and quit go to the application")

  START_SET("S-DOCK-068 a plain X11 program's tile")
  dock = MakeDock(@{@"applications" : @{ @"0" : Entry(@"Alpha", alpha) }});
  NSDictionary *program = @{
    @"key" : @"xclock",
    @"name" : @"XClock",
    @"windows" : @[ @1, @2 ],
    @"main" : @YES,
    @"pids" : [NSSet setWithObject:@77777]
  };
  [dock updateProgramTiles:@[ program ]];
  GWDockTile *clock = TileNamed(dock, @"XClock");
  PASS(clock != nil && clock.kind == GWDockTileProgram && clock.running && clock.image != nil,
       "a running tile with a picture");
  PASS([Tiles(dock) indexOfObjectIdenticalTo:clock] ==
           [Tiles(dock) indexOfObjectIdenticalTo:TileNamed(dock, @"Alpha")] + 1,
       "after the last application");
  menu = [dock menuAt:CentreOf(dock, clock)];
  PASS_EQUAL(Titles(menu),
             (@[ @"Show In File Viewer", @"Hide", @"Bring to Front", @"Quit", @"Keep in Dock" ]),
             "no windows to list, then the menu of a running application");
  PASS(![ItemTitled(menu, @"Keep in Dock") isEnabled] &&
           ![ItemTitled(menu, @"Show In File Viewer") isEnabled],
       "with no desktop entry or program file known it can be neither kept nor shown");
  [dock updateProgramTiles:@[ program ]];
  PASS(TileNamed(dock, @"XClock") == clock, "the same program keeps its tile");
  NSMutableDictionary *dialog = [[program mutableCopy] autorelease];
  [dialog setObject:@NO forKey:@"main"];
  [dock updateProgramTiles:@[ dialog ]];
  PASS(TileNamed(dock, @"XClock") == clock, "and keeps it while only a dialog is left");
  [dock updateProgramTiles:@[]];
  PASS(TileNamed(dock, @"XClock") == nil, "it goes with the last window");
  [dock updateProgramTiles:@[ dialog ]];
  PASS(TileNamed(dock, @"XClock") == nil, "a dialog alone makes none");
  END_SET("S-DOCK-068 a plain X11 program's tile")

  START_SET("S-DOCK-016 S-DOCK-068 a plain X11 program is kept in the Dock")
  NSDictionary *clockProgram = @{
    @"key" : @"xclock",
    @"name" : @"XClock",
    @"windows" : @[ @1, @2 ],
    @"main" : @YES,
    @"pids" : [NSSet setWithObject:@77777]
  };
  NSString *entry = P(root, @"files/xclock.desktop");
  [@"[Desktop Entry]\nType=Application\nName=XClock\nExec=sh\n" writeToFile:entry
                                                                 atomically:YES
                                                                   encoding:NSUTF8StringEncoding
                                                                      error:NULL];
  /* A desktop entry is a program file only with its executable bit. */
  chmod([entry fileSystemRepresentation], 0755);
  dock = MakeDock(@{@"applications" : @{ @"0" : Entry(@"Alpha", alpha) }});
  NSMutableDictionary *kept = [[clockProgram mutableCopy] autorelease];
  [kept setObject:entry forKey:@"keeppath"];
  [dock updateProgramTiles:@[ kept ]];
  GWDockTile *clockTile = TileNamed(dock, @"XClock");
  NSUInteger clockPlace = [Tiles(dock) indexOfObjectIdenticalTo:clockTile];
  menu = [dock menuAt:CentreOf(dock, clockTile)];
  PASS([ItemTitled(menu, @"Keep in Dock") isEnabled] &&
           [ItemTitled(menu, @"Show In File Viewer") isEnabled],
       "a program with a desktop entry can be kept and shown");
  [dock keepTile:ItemTitled(menu, @"Keep in Dock")];
  GWDockTile *keptClock = TileNamed(dock, @"XClock");
  PASS(keptClock != nil && keptClock.kind == GWDockTileApplication && keptClock.pinned &&
           keptClock.running && keptClock.pid == 77777 &&
           [Tiles(dock) indexOfObjectIdenticalTo:keptClock] == clockPlace,
       "Keep in Dock makes it a kept, running application tile in the same place");
  NSDictionary *stored = [Memory.store objectForKey:@"applications"];
  PASS_EQUAL([stored objectForKey:@"1"], (@{ @"name" : @"XClock", @"path" : entry }),
             "it is saved by name and desktop entry with the kept applications");
  menu = [dock menuAt:CentreOf(dock, keptClock)];
  PASS(ItemTitled(menu, @"Remove from Dock") != nil && ItemTitled(menu, @"Keep in Dock") == nil,
       "its menu then offers Remove from Dock");
  [dock updateProgramTiles:@[ clockProgram ]];
  PASS([Names(dock, GWDockTileProgram) count] == 0 && TileNamed(dock, @"XClock") == keptClock,
       "its windows make no program tile beside it");
  /* S-DOCK-070: the launch was a wrapper script that has ended, and a
   * window ended the launch before the program's windows were read. */
  NSMutableDictionary *forked = [[clockProgram mutableCopy] autorelease];
  [forked setObject:[NSSet setWithObject:@(getppid())] forKey:@"pids"];
  keptClock.pid = 66666;
  [dock updateProgramTiles:@[ forked ]];
  PASS(keptClock.running && keptClock.pid == (int)getppid(),
       "a running tile whose recorded process has ended follows the program's process");
  keptClock.pid = (int)getpid();
  [dock updateProgramTiles:@[ forked ]];
  PASS(keptClock.pid == (int)getpid(), "a recorded process that lives is kept");
  keptClock.pid = 66666;
  PASS([dock rediscoverProcessOfTile:keptClock] && keptClock.pid == (int)getppid(),
       "and when it ends later, the program's process takes its place");
  keptClock.pid = 77777;
  keptClock.pids = [clockProgram objectForKey:@"pids"];
  [dock processEnded:77777];
  PASS(TileNamed(dock, @"XClock") == keptClock && !keptClock.running,
       "the tile stays, not running, when the program ends");
  PASS_EQUAL(Titles([dock menuAt:CentreOf(dock, keptClock)]),
             (@[ @"Show In File Viewer", @"Open", @"Remove from Dock" ]),
             "and offers to open it again");
  /* Started again from the stored defaults, as after a restart. */
  NSDictionary *saved = [[Memory.store copy] autorelease];
  dock = MakeDock(saved);
  keptClock = TileNamed(dock, @"XClock");
  PASS(keptClock != nil && keptClock.pinned && !keptClock.running &&
           [keptClock.path isEqualToString:entry],
       "a new Dock restores the kept program");
  NSMutableDictionary *found = [[clockProgram mutableCopy] autorelease];
  [found setObject:entry forKey:@"keptfile"];
  [dock updateProgramTiles:@[ found ]];
  PASS(keptClock.running && [keptClock.programKey isEqualToString:@"xclock"] &&
           [Names(dock, GWDockTileProgram) count] == 0,
       "and the program's windows, found to be started by its entry, run that tile");
  [dock updateProgramTiles:@[ clockProgram ]];
  PASS([Names(dock, GWDockTileProgram) count] == 0, "the window class stays with the tile");
  [dock removeTile:ItemTitled([dock menuAt:CentreOf(dock, keptClock)], @"Remove from Dock")];
  PASS([[Memory.store objectForKey:@"applications"] count] == 1 &&
           TileNamed(dock, @"XClock") == keptClock && !keptClock.pinned,
       "Remove from Dock forgets it and the running program keeps its tile until it ends");
  [dock processEnded:77777];
  PASS(TileNamed(dock, @"XClock") == nil, "which then goes");
  END_SET("S-DOCK-016 S-DOCK-068 a plain X11 program is kept in the Dock")

  START_SET("S-DOCK-033 the menu of a folder tile")
  dock = MakeDock(@{@"folders" : @[ docs ]});
  menu = [dock menuAt:CentreOf(dock, TileNamed(dock, @"Docs"))];
  PASS_EQUAL(Titles(menu), (@[
               @"View Content as", @"Sort Content by", @"Display as", @"Open",
               @"Show In File Viewer", @"Remove from Dock"
             ]),
             "the three stack choices, then open, show and remove, in this order");
  PASS([[[ItemTitled(menu, @"View Content as") submenu] itemArray] count] == 4 &&
           [[[ItemTitled(menu, @"Sort Content by") submenu] itemArray] count] == 4,
       "each stack choice offers its four ways");
  NSMenu *display = [ItemTitled(menu, @"Display as") submenu];
  PASS_EQUAL(Titles(display), (@[ @"Folder", @"Stack" ]), "a folder tile shows as folder or stack");
  PASS([ItemTitled(display, @"Folder") state] == NSOnState, "as a folder at first");
  [dock chooseStackSetting:ItemTitled(display, @"Stack")];
  PASS_EQUAL(
      [[[Memory.store objectForKey:@"folderstacks"] objectForKey:docs] objectForKey:@"display"], @1,
      "the choice is stored with the folder's stack settings");
  PASS([[dock valueForKey:@"_pileModels"] objectForKey:docs] != nil,
       "a folder shown as a stack follows its folder");
  display =
      [ItemTitled([dock menuAt:CentreOf(dock, TileNamed(dock, @"Docs"))], @"Display as") submenu];
  PASS([ItemTitled(display, @"Stack") state] == NSOnState, "and the menu marks it");
  [dock chooseStackSetting:ItemTitled(display, @"Folder")];
  PASS([[dock valueForKey:@"_pileModels"] objectForKey:docs] == nil,
       "shown as a folder again it no longer does");
  NSImage *one = [[[NSImage alloc] initWithSize:NSMakeSize(32, 32)] autorelease];
  PASS(GWDockStackPicture(@[]) == nil && GWDockStackPicture(@[ one, one, one, one ]) != nil,
       "a pile is drawn of the first icons, none without any");
  END_SET("S-DOCK-033 the menu of a folder tile")

  START_SET("S-DOCK-034 the menu of the divider")
  dock = MakeDock(@{@"dockposition" : @1, @"applications" : @{ @"0" : Entry(@"Alpha", alpha) }});
  menu = [dock dividerMenu];
  PASS_EQUAL(
      Titles(menu),
      (@[ @"Position on Screen", @"Style", @"Turn Magnification Off", @"Dock Preferences..." ]),
      "position, style, magnification and preferences");
  NSMenu *styles = [ItemTitled(menu, @"Style") submenu];
  PASS_EQUAL(Titles(styles), (@[ @"Classic", @"Modern", @"3D" ]), "classic, modern and 3D");
  PASS([ItemTitled(styles, @"Classic") state] == NSOnState &&
           [ItemTitled(styles, @"Modern") state] == NSOffState &&
           [ItemTitled(styles, @"3D") state] == NSOffState,
       "the current style is checked, read from the settings");
  NSMenuItem *threeD = ItemTitled(styles, @"3D");
  [(id)[threeD target] performSelector:[threeD action] withObject:threeD];
  PASS([[Memory.store objectForKey:@"dockstyle"] integerValue] == 2 && [dock style] == 2 &&
           [ItemTitled([ItemTitled([dock dividerMenu], @"Style") submenu], @"3D") state] ==
               NSOnState,
       "a choice is stored as the style code, applies, and the check mark moves");
  NSMenuItem *modern = ItemTitled([ItemTitled([dock dividerMenu], @"Style") submenu], @"Modern");
  [(id)[modern target] performSelector:[modern action] withObject:modern];
  PASS([[Memory.store objectForKey:@"dockstyle"] integerValue] == 1, "Modern is stored as 1");
  [Memory.store removeObjectForKey:@"dockstyle"];
  NSMenu *positions = [ItemTitled(menu, @"Position on Screen") submenu];
  PASS_EQUAL(Titles(positions), (@[ @"Left", @"Bottom", @"Right" ]), "left, bottom and right");
  PASS([ItemTitled(positions, @"Right") state] == NSOnState &&
           [ItemTitled(positions, @"Left") state] == NSOffState &&
           [ItemTitled(positions, @"Bottom") state] == NSOffState,
       "the current edge is checked, read from the settings");
  NSMenuItem *left = ItemTitled(positions, @"Left");
  [(id)[left target] performSelector:[left action] withObject:left];
  PASS([[Memory.store objectForKey:@"dockposition"] integerValue] == 0 &&
           [[[dock valueForKey:@"_edge"] description] isEqual:[@(GWScreenEdgeLeft) description]],
       "a choice goes through the settings, and the Dock follows");
  menu = [dock dividerMenu];
  PASS([ItemTitled([ItemTitled(menu, @"Position on Screen") submenu], @"Left") state] == NSOnState,
       "and the check mark moves");
  NSMenuItem *magnify = ItemTitled(menu, @"Turn Magnification Off");
  [(id)[magnify target] performSelector:[magnify action] withObject:magnify];
  PASS(![[Memory.store objectForKey:@"dockmagnification"] boolValue] &&
           ItemTitled([dock dividerMenu], @"Turn Magnification On") != nil,
       "magnification is switched through the settings and the menu says so");
  NSRect rest = [[[dock valueForKey:@"_restFrames"] objectAtIndex:1] rectValue];
  CGFloat alongDivider = [[dock valueForKey:@"_dividerAlong"] doubleValue] + 6;
  NSPoint onDivider =
      NSMakePoint(NSMidX(rest), [dock windowStart] + NSHeight([dock windowFrame]) - alongDivider);
  PASS_EQUAL(Titles([dock menuAt:onDivider]), Titles([dock dividerMenu]),
             "a click on the divider offers it");
  END_SET("S-DOCK-034 the menu of the divider")

  START_SET("S-DOCK-030 a launched program's window is looked for soon, then less often")
  GWDockTile *launching = [[GWDockTile alloc] initWithKind:GWDockTileApplication
                                                      name:@"Alpha"
                                                      path:alpha];
  PASS(![launching windowLookIsDueAt:[NSDate timeIntervalSinceReferenceDate] + 100],
       "a tile that is not launching is not looked for");
  [launching handleLaunchEvent:GWLaunchEventRequest];
  NSTimeInterval start = [launching.launchStarted timeIntervalSinceReferenceDate];
  PASS(![launching windowLookIsDueAt:start + 0.4], "not before half a second");
  PASS([launching windowLookIsDueAt:start + 0.5], "the first look is half a second in");
  PASS(![launching windowLookIsDueAt:start + 1.4] && [launching windowLookIsDueAt:start + 1.5],
       "the next one a second later");
  PASS(![launching windowLookIsDueAt:start + 3.4] && [launching windowLookIsDueAt:start + 3.5],
       "then two seconds: the looks back off");
  [launching handleLaunchEvent:GWLaunchEventDidLaunch];
  PASS(![launching windowLookIsDueAt:start + 100], "a launch that is over is not looked for");
  [launching release];
  END_SET("S-DOCK-030 a launched program's window is looked for soon, then less often")

  START_SET("S-DOCK-035 Q-B-0142 the context menu sits beside the bar")
  GWScreenEdge edges[3] = { GWScreenEdgeLeft, GWScreenEdgeRight, GWScreenEdgeBottom };
  for (int i = 0; i < 3; i++) {
    dock = MakeDock(@{
      @"dockposition" : @[ @0, @1, @2 ][i],
      @"applications" : @{ @"0" : Entry(@"Alpha", alpha) }
    });
    menu = [dock dividerMenu];
    NSSize size = GWDockMenuSize(menu);
    NSRect barRect = NSZeroRect;
    for (NSValue *value in [dock valueForKey:@"_frames"]) {
      barRect =
          NSIsEmptyRect(barRect) ? [value rectValue] : NSUnionRect(barRect, [value rectValue]);
    }
    NSPoint pointer = CentreOf(dock, TileNamed(dock, @"Alpha"));
    NSPoint place = [dock menuLocationFor:menu at:pointer];
    BOOL beside = NO;
    switch (edges[i]) {
      case GWScreenEdgeLeft:
        beside = place.x >= NSMaxX(barRect) && place.x > pointer.x;
        break;
      case GWScreenEdgeRight:
        beside = place.x + size.width <= NSMinX(barRect) && place.x + size.width < pointer.x;
        break;
      default:
        beside = place.y - size.height >= NSMaxY(barRect) && place.y - size.height > pointer.y;
        break;
    }
    PASS(beside, "the menu opens beside the bar towards the middle, clear of the pointer (edge %d)",
         (int)edges[i]);
  }
  END_SET("S-DOCK-035 Q-B-0142 the context menu sits beside the bar")

  START_SET("S-DOCK-037 Q-B-0143 Q-B-0197 an item never leaves the Dock by being dragged")
  dock = MakeDock(@{
    @"applications" : @{ @"0" : Entry(@"Alpha", alpha), @"1" : Entry(@"Beta", beta) },
    @"folders" : @[ docs ]
  });
  NSUInteger count = [Tiles(dock) count];
  for (NSString *name in @[ @"Alpha", @"Docs", @"Workspace", @"Trash" ]) {
    GWDockTile *tile = TileNamed(dock, name);
    NSPoint from = CentreOf(dock, tile);
    [dock pressAt:from];
    [dock dragTo:NSMakePoint(from.x - 40, from.y - 40)];
    [dock dragTo:NSMakePoint(-3000, -3000)];
    [dock releaseAt:NSMakePoint(-3000, -3000) clicks:1];
    PASS([Tiles(dock) count] == count && [Tiles(dock) indexOfObjectIdenticalTo:tile] != NSNotFound,
         "a tile dragged far out of the Dock stays: %s", [name UTF8String]);
  }
  PASS(TileNamed(dock, @"Alpha").pinned && TileNamed(dock, @"Docs").pinned &&
           [[Memory.store objectForKey:@"applications"] count] == 2 &&
           [[Memory.store objectForKey:@"folders"] count] == 1,
       "and it is still kept in the stored configuration");
  GWDockTile *betaDragged = TileNamed(dock, @"Beta");
  NSPoint betaFrom = CentreOf(dock, betaDragged);
  [dock pressAt:betaFrom];
  [dock dragTo:NSMakePoint(betaFrom.x - 40, betaFrom.y - 40)];
  [dock releaseAt:CentreOf(dock, TileNamed(dock, @"Alpha")) clicks:1];
  PASS_EQUAL(Names(dock, GWDockTileApplication), (@[ @"Beta", @"Alpha" ]),
             "a drag along the Dock reorders it, and the order is saved at once (Q-B-0143)");
  END_SET("S-DOCK-037 Q-B-0143 Q-B-0197 an item never leaves the Dock by being dragged")

  START_SET("S-DOCK-038 applications dropped on the Dock")
  dock = MakeDock(
      @{@"applications" : @{ @"0" : Entry(@"Alpha", alpha), @"1" : Entry(@"Beta", beta) }});
  alphaTile = TileNamed(dock, @"Alpha");
  [dock keepPaths:@[ gamma ] atAlong:AlongOf(dock, CentreOf(dock, alphaTile)) + 5];
  PASS_EQUAL(Names(dock, GWDockTileApplication), (@[ @"Alpha", @"Gamma", @"Beta" ]),
             "an application is kept after the application tile under the pointer");
  PASS(TileNamed(dock, @"Gamma").pinned, "and is pinned");
  [dock keepPaths:@[ delta ] atAlong:5000];
  PASS_EQUAL(Names(dock, GWDockTileApplication), (@[ @"Alpha", @"Gamma", @"Beta", @"Delta" ]),
             "past the applications it is kept last");
  NSUInteger before = [Tiles(dock) count];
  [dock keepPaths:@[ copyOfAlpha, link ] atAlong:5000];
  PASS([Tiles(dock) count] == before,
       "a copy by another path or a symlink is matched by name: no duplicate");
  PASS([[Memory.store objectForKey:@"applications"] count] == 4,
       "the configuration is saved at once");
  dock = MakeDock(@{});
  [dock keepPaths:@[ alpha, beta ] atAlong:5000];
  PASS_EQUAL(Names(dock, GWDockTileApplication), (@[ @"Alpha", @"Beta" ]),
             "several dropped applications are all kept");
  END_SET("S-DOCK-038 applications dropped on the Dock")

  START_SET("S-DOCK-039 folders dropped on the Dock")
  dock = MakeDock(@{
    @"applications" : @{ @"0" : Entry(@"Alpha", alpha), @"1" : Entry(@"Beta", beta) },
    @"folders" : @[ docs ]
  });
  NSPoint gap = EmptyPlace(dock);
  PASS([dock valueForKey:@"_view"] != nil && [dock valueForKey:@"_frames"] != nil, "a view");
  PASS(OperationFor(dock, @[ more ], gap) == NSDragOperationCopy,
       "a folder between icons would be kept");
  PASS(OperationFor(dock, @[ note ], gap) == NSDragOperationNone,
       "a file between icons is never kept");
  {
    NSUInteger last = [Tiles(dock) count] - 1;
    NSRect (^frameAt)(NSUInteger) = ^NSRect(NSUInteger index) {
      return [[[dock valueForKey:@"_frames"] objectAtIndex:index] rectValue];
    };
    NSRect rest = frameAt(last);
    /* Along the bar, whichever edge it is on. */
    CGFloat apart =
        fabs(NSMinX(rest) - NSMinX(frameAt(0))) + fabs(NSMinY(rest) - NSMinY(frameAt(0)));
    FakeDrag *drag = [[[FakeDrag alloc] init] autorelease];
    drag.board = [[[FakePasteboard alloc] init] autorelease];
    drag.board.paths = @[ more ];
    drag.location = [[dock valueForKey:@"_view"] convertPoint:gap toView:nil];
    [dock dropOperation:(id<NSDraggingInfo>)drag];
    NSRect open = frameAt(last);
    CGFloat opened =
        fabs(NSMinX(open) - NSMinX(frameAt(0))) + fabs(NSMinY(open) - NSMinY(frameAt(0)));
    PASS(opened == apart + NSWidth(rest) && NSWidth(open) == NSWidth(rest),
         "while a folder is held between icons a tile's room opens for it (%g, %g)", apart, opened);
    [dock dragEnded];
    PASS(NSEqualRects(frameAt(last), rest), "and closes when the drag is gone");
  }
  PASS(OperationFor(dock, @[ more, note ], gap) == NSDragOperationNone, "nor folders with a file");
  PASS(OperationFor(dock, @[ more ], CentreOf(dock, TileNamed(dock, @"Docs"))) ==
           NSDragOperationMove,
       "the middle of a folder tile takes the items into that folder");
  PASS(OperationFor(dock, @[ note ], CentreOf(dock, TileNamed(dock, @"Trash"))) ==
           NSDragOperationMove,
       "the middle of the Trash discards them, answering with an operation the drag offers");
  [dock keepPaths:@[ more ] atAlong:AlongOf(dock, CentreOf(dock, TileNamed(dock, @"Alpha")))];
  NSUInteger firstFolder = [Tiles(dock) indexOfObjectIdenticalTo:TileNamed(dock, @"Docs")];
  PASS([Tiles(dock) indexOfObjectIdenticalTo:TileNamed(dock, @"My.Folder")] == firstFolder - 1,
       "among the applications a folder is kept only at the start of the folder section");
  PASS([Tiles(dock) indexOfObjectIdenticalTo:TileNamed(dock, @"My.Folder")] >=
           [dock applicationSectionEnd],
       "a folder never lands among the applications");
  NSUInteger tileCount = [Tiles(dock) count];
  [dock keepPaths:@[ docs ] atAlong:5000];
  NSArray *folders = Names(dock, GWDockTileFolder);
  PASS([Tiles(dock) count] == tileCount && [[folders lastObject] isEqual:@"Docs"],
       "a folder already in the Dock moves to the place it is dropped");
  END_SET("S-DOCK-039 folders dropped on the Dock")

  START_SET("S-DOCK-041 Q-A-0146 items dropped on a folder tile")
  NSString *inDocs = P(docs, @"inside.txt");
  NSString *subDocs = P(docs, @"Sub");
  MakeFolder(subDocs);
  [@"x" writeToFile:inDocs atomically:YES encoding:NSUTF8StringEncoding error:NULL];
  dock = MakeDock(@{@"folders" : @[ docs, more, subDocs ]});
  NSPoint onDocs = CentreOf(dock, TileNamed(dock, @"Docs"));
  PASS(OperationFor(dock, @[ note ], onDocs) == NSDragOperationMove,
       "items from a writable folder are moved into the folder");
  PASS(OperationFor(dock, @[ inDocs ], onDocs) == NSDragOperationNone,
       "items already in the folder are refused");
  PASS(OperationFor(dock, @[ docs ], onDocs) == NSDragOperationNone,
       "the folder itself is refused");
  PASS(OperationFor(dock, @[ docs, note ], CentreOf(dock, TileNamed(dock, @"Sub"))) ==
           NSDragOperationNone,
       "a folder inside one of the items is refused");
  NSString *other =
      [@"/dev/shm" stringByAppendingPathComponent:[NSString stringWithFormat:@"t_DockController-%d",
                                                                             (int)getpid()]];
  MakeFolder(other);
  [@"x" writeToFile:P(other, @"far.txt") atomically:YES encoding:NSUTF8StringEncoding error:NULL];
  struct stat nearInfo, farInfo;
  if (stat([docs fileSystemRepresentation], &nearInfo) == 0 &&
      stat([other fileSystemRepresentation], &farInfo) == 0 && nearInfo.st_dev != farInfo.st_dev) {
    PASS(OperationFor(dock, @[ P(other, @"far.txt") ], onDocs) == NSDragOperationCopy,
         "items that cannot leave their folder are copied");
  }
  [manager removeItemAtPath:other error:NULL];
  END_SET("S-DOCK-041 Q-A-0146 items dropped on a folder tile")

  START_SET("S-DOCK-042 Q-A-0279 files dropped on an application tile")
  MakeFolder(P(alpha, @"Resources"));
  [@{
    @"NSTypes" : @[
      @{@"NSUnixExtensions" : @[ @"txt", @"bundle" ]}
    ]
  } writeToFile:P(alpha, @"Resources/Info-gnustep.plist")
      atomically:YES];
  dock = MakeDock(@{@"applications" : @{ @"0" : Entry(@"Alpha", alpha) }});
  NSPoint onAlpha = CentreOf(dock, TileNamed(dock, @"Alpha"));
  PASS(OperationFor(dock, @[ note ], onAlpha) == NSDragOperationCopy,
       "a plain file is opened with the application");
  PASS(OperationFor(dock, @[ bundle ], onAlpha) == NSDragOperationCopy,
       "so is a package that is not an application");
  PASS(OperationFor(dock, @[ docs ], onAlpha) == NSDragOperationNone, "a folder is refused");
  PASS(OperationFor(dock, @[ P(root, @"files/picture.png") ], onAlpha) == NSDragOperationNone,
       "a kind the application does not declare is refused");
  PASS(OperationFor(dock, @[ P(root, @"files/README") ], onAlpha) == NSDragOperationCopy,
       "a file without an extension is taken as plain text");
  dock = MakeDock(@{@"applications" : @{ @"0" : Entry(@"Beta", beta) }});
  PASS(OperationFor(dock, @[ note ], CentreOf(dock, TileNamed(dock, @"Beta"))) ==
           NSDragOperationNone,
       "an application that declares no kinds takes no files");
  END_SET("S-DOCK-042 Q-A-0279 files dropped on an application tile")

  START_SET("S-DOCK-070 program files dropped on the Dock")
  NSString *launcher = P(root, @"files/tool.desktop");
  [@"[Desktop Entry]\nType=Application\nName=Tool\nExec=/bin/sh\n" writeToFile:launcher
                                                                    atomically:NO
                                                                      encoding:NSUTF8StringEncoding
                                                                         error:NULL];
  dock = MakeDock(@{@"applications" : @{ @"0" : Entry(@"Alpha", alpha) }});
  NSPoint overWorkspace = CentreOf(dock, TileNamed(dock, @"Workspace"));
  PASS(OperationFor(dock, @[ launcher ], overWorkspace) == NSDragOperationNone,
       "a desktop file without the executable bit is not kept");
  chmod([launcher fileSystemRepresentation], 0755);
  dock = MakeDock(@{@"applications" : @{ @"0" : Entry(@"Alpha", alpha) }});
  overWorkspace = CentreOf(dock, TileNamed(dock, @"Workspace"));
  PASS(OperationFor(dock, @[ launcher ], overWorkspace) == NSDragOperationCopy,
       "a launcher is kept by a drop on the Workspace tile");
  PASS(OperationFor(dock, @[ launcher ], CentreOf(dock, TileNamed(dock, @"Alpha"))) ==
           NSDragOperationNone,
       "on an application tile it is a file, refused unless the application takes it");
  [dock keepPaths:@[ launcher ] atAlong:5000];
  PASS(TileNamed(dock, @"Tool").kind == GWDockTileApplication, "kept under its name");
  END_SET("S-DOCK-070 program files dropped on the Dock")

  START_SET("S-DOCK-038 an application dropped on a tile is kept after it")
  dock = MakeDock(
      @{@"applications" : @{ @"0" : Entry(@"Alpha", alpha), @"1" : Entry(@"Beta", beta) }});
  alphaTile = TileNamed(dock, @"Alpha");
  NSPoint overAlpha = CentreOf(dock, alphaTile);
  PASS(OperationFor(dock, @[ gamma ], overAlpha) == NSDragOperationCopy,
       "an application is taken by an application tile, to be kept");
  {
    NSUInteger next = [Tiles(dock) indexOfObjectIdenticalTo:TileNamed(dock, @"Alpha")] + 1;
    NSRect (^frameAt)(NSUInteger) = ^NSRect(NSUInteger index) {
      return [[[dock valueForKey:@"_frames"] objectAtIndex:index] rectValue];
    };
    CGFloat apart = fabs(NSMinX(frameAt(next)) - NSMinX(frameAt(next - 1))) +
                    fabs(NSMinY(frameAt(next)) - NSMinY(frameAt(next - 1)));
    FakeDrag *drag = [[[FakeDrag alloc] init] autorelease];
    drag.board = [[[FakePasteboard alloc] init] autorelease];
    drag.board.paths = @[ gamma ];
    drag.location = [[dock valueForKey:@"_view"] convertPoint:overAlpha toView:nil];
    [dock dropOperation:(id<NSDraggingInfo>)drag];
    CGFloat opened = fabs(NSMinX(frameAt(next)) - NSMinX(frameAt(next - 1))) +
                     fabs(NSMinY(frameAt(next)) - NSMinY(frameAt(next - 1)));
    PASS(opened > apart, "a tile's room opens after it while the application is held (%g, %g)",
         apart, opened);
    [dock dragEnded];
  }
  PASS(OperationFor(dock, @[ gamma, note ], overAlpha) == NSDragOperationNone,
       "an application with a file is not");
  PASS(OperationFor(dock, @[ docs ], overAlpha) == NSDragOperationNone, "a folder is refused");
  /* The old Dock keeps it after the tile whichever half the pointer is on. */
  PASS(DropOn(dock, @[ gamma ], NSMakePoint(overAlpha.x - 8, overAlpha.y)),
       "a drop on the left half of the tile is taken");
  PASS_EQUAL(Names(dock, GWDockTileApplication), (@[ @"Alpha", @"Gamma", @"Beta" ]),
             "the application is kept after the tile under the pointer");
  PASS(DropOn(dock, @[ delta ], CentreOf(dock, TileNamed(dock, @"Beta"))),
       "and one dropped on the last tile");
  PASS_EQUAL(Names(dock, GWDockTileApplication), (@[ @"Alpha", @"Gamma", @"Beta", @"Delta" ]),
             "is kept last");
  PASS(DropOn(dock, @[ copyOfAlpha ], CentreOf(dock, TileNamed(dock, @"Beta"))) &&
           [Names(dock, GWDockTileApplication) count] == 4,
       "a copy of one already kept makes no second tile");
  END_SET("S-DOCK-038 an application dropped on a tile is kept after it")

  START_SET("S-DOCK-011 S-DOCK-032 the menu of the Workspace tile and of the Trash")
  dock = MakeDock(@{});
  menu = [dock menuAt:CentreOf(dock, [Tiles(dock) firstObject])];
  PASS(menu != nil && ItemTitled(menu, @"New Workspace Window") != nil,
       "the Workspace tile offers a new window");
  PASS(ItemTitled(menu, @"Quit") == nil && ItemTitled(menu, @"Force Quit") == nil &&
           ItemTitled(menu, @"Remove from Dock") == nil,
       "but Workspace is neither quit nor taken out of the Dock");
  menu = [dock menuAt:CentreOf(dock, [Tiles(dock) lastObject])];
  PASS_EQUAL(Titles(menu), (@[ @"Open", @"Empty Trash" ]), "the Trash opens and empties");
  END_SET("S-DOCK-011 S-DOCK-032 the menu of the Workspace tile and of the Trash")

  START_SET("S-DOCK-044 Q-B-0170 a new tile grows in")
  dock = MakeDock(@{@"applications" : @{ @"0" : Entry(@"Alpha", alpha) }});
  [dock showDock];
  [dock keepPaths:@[ gamma ] atAlong:5000];
  NSRect windowBefore = [dock windowFrame];
  GWDockTile *grower = TileNamed(dock, @"Gamma");
  NSMapTable *growing = [dock valueForKey:@"_growing"];
  PASS([growing objectForKey:grower] != nil, "a tile added to a shown Dock grows in");
  NSTimeInterval started = [NSDate timeIntervalSinceReferenceDate];
  CGFloat samples[7];
  for (int i = 0; i < 7; i++) {
    [growing setObject:@(started - 0.05 * i) forKey:grower];
    samples[i] = [dock growthOf:grower];
  }
  PASS(samples[0] < 0.05 && samples[6] == 1,
       "it grows from nothing to its full place over 0.3 seconds");
  BOOL rising = YES;
  for (int i = 1; i < 7; i++) {
    rising = rising && samples[i] >= samples[i - 1];
  }
  PASS(rising && samples[2] > 0.5 && (samples[1] - samples[0]) > (samples[6] - samples[5]),
       "with a fast start and a gentle end");
  CGFloat sides[2];
  for (int i = 0; i < 2; i++) {
    [growing setObject:@(started - (i == 0 ? 0 : 0.15)) forKey:grower];
    [dock computeFramesInto:[dock valueForKey:@"_frames"] progress:0];
    sides[i] = NSMinY([[[dock valueForKey:@"_frames"] objectAtIndex:0] rectValue]);
  }
  [growing removeAllObjects];
  [dock computeFramesInto:[dock valueForKey:@"_frames"] progress:0];
  CGFloat settled = NSMinY([[[dock valueForKey:@"_frames"] objectAtIndex:0] rectValue]);
  PASS(fabs(sides[0] - settled) > fabs(sides[1] - settled) && sides[0] != settled,
       "the items beside it slide apart instead of jumping");
  PASS(NSEqualRects([dock windowFrame], windowBefore),
       "the Dock window keeps its whole size while the bar inside grows");
  END_SET("S-DOCK-044 Q-B-0170 a new tile grows in")

  START_SET("S-DOCK-049 how far the effect reaches")
  dock = MakeDock(
      @{@"applications" : @{ @"0" : Entry(@"Alpha", alpha), @"1" : Entry(@"Beta", beta) }});
  CGFloat restWide = NSWidth([[[dock valueForKey:@"_restFrames"] objectAtIndex:0] rectValue]) +
                     NSHeight([[[dock valueForKey:@"_restFrames"] objectAtIndex:0] rectValue]);
  [dock setValue:@(AlongOf(dock, CentreOf(dock, [Tiles(dock) objectAtIndex:2])))
          forKey:@"_pointerAlong"];
  [dock computeFramesInto:[dock valueForKey:@"_frames"] progress:1];
  NSRect farTile = [[[dock valueForKey:@"_frames"] objectAtIndex:0] rectValue];
  NSRect underPointer = [[[dock valueForKey:@"_frames"] objectAtIndex:2] rectValue];
  CGFloat rest = restWide / 2;
  CGFloat growth = NSWidth(underPointer) - rest;
  PASS(fabs((NSWidth(farTile) - rest) - growth / 2) <= 1,
       "a tile two places from the pointer grows by half as much as the one under it (%g of %g)",
       NSWidth(farTile) - rest, growth);
  END_SET("S-DOCK-049 how far the effect reaches")

  START_SET("S-DOCK-061 a hidden application has no miniature")
  /* Windows 7 and 8 are of the application Alpha, which hides by
   * minimizing both; window 20 of a process with no tile. */
  class_replaceMethod([GWDockWindowController class], @selector(processOfWindow:),
                      (IMP)ProcessOfWindow, "i@:@");
  dock = MakeDock(@{@"applications" : @{ @"0" : Entry(@"Alpha", alpha) }});
  alphaTile = TileNamed(dock, @"Alpha");
  [alphaTile handleLaunchEvent:GWLaunchEventDidLaunch];
  alphaTile.pid = 77777;
  PASS_EQUAL(([dock miniaturesWithoutHidden:@[ @7, @8, @20 ] listed:@[ @7, @8, @20 ]]), (@[]),
             "windows just listed wait for the rest of a Hide");
  [NSThread sleepForTimeInterval:GWDockHideSettleInterval + 0.05];
  PASS_EQUAL(([dock miniaturesWithoutHidden:@[ @7, @8, @20 ] listed:@[ @7, @8, @20 ]]), (@[ @20 ]),
             "the windows an application's Hide minimized get no miniature");
  PASS(ItemTitled([dock menuAt:CentreOf(dock, alphaTile)], @"Show") != nil,
       "the application that hid itself offers Show");
  GWClientWindow *seven = ClientWindow(7, 77777, NO, NO);
  GWClientWindow *nine = ClientWindow(9, 77777, NO, NO);
  GWClientWindow *ten = ClientWindow(10, 77777, YES, NO);
  PASS_EQUAL(([dock windowsToBringBackAmong:@[ ten, seven, nine ] stacking:@[ @9, @7, @10 ]]),
             (@[ @10, @7 ]),
             "showing it brings back what Hide put away, not a window minimized before");
  PASS_EQUAL(([dock windowsToBringBackAmong:@[ seven, nine ] stacking:@[ @7, @9 ]]), (@[ @9 ]),
             "with nothing on the screen and nothing put away the top minimized window comes back");
  [alphaTile handleLaunchEvent:GWLaunchEventEnded];
  END_SET("S-DOCK-061 a hidden application has no miniature")

  START_SET("S-DOCK-071 windows minimized before the start")
  dock = MakeDock(@{@"applications" : @{ @"0" : Entry(@"Alpha", alpha) }});
  alphaTile = TileNamed(dock, @"Alpha");
  [alphaTile handleLaunchEvent:GWLaunchEventDidLaunch];
  alphaTile.pid = 77777;
  [dock adoptMinimizedWindows:@{@"adopt" : @[ @20, @21 ], @"putAway" : @[ @7, @8 ]}];
  NSMutableArray *miniatures = [NSMutableArray array];
  for (GWDockTile *tile in Tiles(dock)) {
    if (tile.kind == GWDockTileMiniature) {
      [miniatures addObject:@(tile.windowID)];
    }
  }
  PASS_EQUAL(miniatures, (@[ @20, @21 ]), "they get miniature tiles in their order");
  PASS([Tiles(dock) indexOfObjectIdenticalTo:[Tiles(dock) lastObject]] == [Tiles(dock) count] - 1 &&
           [(GWDockTile *)[Tiles(dock) objectAtIndex:[Tiles(dock) count] - 2] windowID] == 21,
       "right before the Trash");
  PASS(ItemTitled([dock menuAt:CentreOf(dock, alphaTile)], @"Show") != nil,
       "the application whose windows a Hide put away offers Show");
  PASS_EQUAL(([dock windowsToBringBackAmong:@[
               ClientWindow(7, 77777, NO, NO), ClientWindow(8, 77777, NO, NO),
               ClientWindow(9, 77777, NO, NO)
             ]
                                   stacking:@[ @9, @7, @8 ]]),
             (@[ @7, @8 ]), "and showing it brings back those windows only");
  GWDockTile *first = nil;
  for (GWDockTile *tile in Tiles(dock)) {
    if (tile.kind == GWDockTileMiniature && tile.windowID == 20) {
      first = tile;
    }
  }
  [dock restoreWindowOfMiniature:first];
  PASS([Tiles(dock) indexOfObjectIdenticalTo:first] == NSNotFound,
       "a restored window's tile goes at once");
  [alphaTile handleLaunchEvent:GWLaunchEventEnded];
  END_SET("S-DOCK-071 windows minimized before the start")

  START_SET("S-DOCK-011 a long operation shows on the Workspace tile")
  dock = MakeDock(@{});
  GWDockTile *own = [Tiles(dock) firstObject];
  [[NSNotificationCenter defaultCenter] postNotificationName:GWOperationsActivityNotification
                                                      object:nil
                                                    userInfo:@{
                                                      @"progress" : @0.25
                                                    }];
  PASS(own.indicators.progressVisible && own.indicators.progress == 0.25,
       "the bar shows how far it has come");
  [[NSNotificationCenter defaultCenter] postNotificationName:GWOperationsActivityNotification
                                                      object:nil
                                                    userInfo:@{}];
  PASS(!own.indicators.progressVisible, "and goes when nothing runs");
  END_SET("S-DOCK-011 a long operation shows on the Workspace tile")

  START_SET("S-DOCK-050 Q-B-0148 the effect fits the room beside the bar")
  /* On the right edge the bar runs along the screen's height, 768 points: 11
   * tiles take 716 at rest and about 860 with the effect on the middle. */
  dock = MakeDock(@{@"dockposition" : @1});
  for (int i = 0; i < 9; i++) {
    GWDockTile *extra = [[[GWDockTile alloc] initWithKind:GWDockTileApplication
                                                     name:[NSString stringWithFormat:@"Extra%d", i]
                                                     path:nil] autorelease];
    [Tiles(dock) insertObject:extra atIndex:1];
  }
  [dock layOut];
  CGFloat length = NSHeight([dock windowFrame]);
  CGFloat low, high, restLow, restHigh;
  GWDockTile *pointed = [Tiles(dock) objectAtIndex:5];
  [dock setValue:@1 forKey:@"_progress"];
  [dock setValue:@(AlongOf(dock, CentreOf(dock, pointed))) forKey:@"_pointerAlong"];
  [dock computeFramesInto:[dock valueForKey:@"_frames"] progress:1];
  AlongExtent(dock, [dock valueForKey:@"_frames"], &low, &high);
  PASS(low >= 0 && high <= length, "a crowded bar with the effect never passes the screen edge: "
                                   "the region narrows or the icons shrink");
  PASS(NSWidth(FrameOf(dock, pointed)) >
           NSWidth([[[dock valueForKey:@"_restFrames"] objectAtIndex:5] rectValue]),
       "the tile under the pointer is the largest");
  /* A bar with room to spare: an end the pointer is coming for stays put. */
  dock = MakeDock(@{
    @"dockposition" : @1,
    @"applications" : @{ @"0" : Entry(@"Alpha", alpha), @"1" : Entry(@"Beta", beta) }
  });
  [dock setValue:@1 forKey:@"_progress"];
  [dock setValue:@(NSHeight([dock windowFrame]) * 4) forKey:@"_pointerAlong"];
  [dock computeFramesInto:[dock valueForKey:@"_frames"] progress:1];
  AlongExtent(dock, [dock valueForKey:@"_frames"], &low, &high);
  AlongExtent(dock, [dock valueForKey:@"_restFrames"], &restLow, &restHigh);
  PASS(fabs(high - restHigh) < 1 && low < restLow,
       "a pointer past the end of the bar is taken as at that end, which stays put while the Dock "
       "spreads the other way");
  END_SET("S-DOCK-050 Q-B-0148 the effect fits the room beside the bar")

  START_SET("S-DOCK-055 Q-B-0155 a tile's icon is a fresh image of the size it is drawn at")
  PASS(GWDockIconPixels(48, 1) == 48 && GWDockIconPixels(49, 1) == 64 &&
           GWDockIconPixels(48, 2) == 96 && GWDockIconPixels(50, 1.5) == 80,
       "the size in device pixels is rounded up to a step");
  NSString *folderLink = P(root, @"links/DocsLink");
  [manager createSymbolicLinkAtPath:folderLink withDestinationPath:docs error:NULL];
  dock = MakeDock(@{@"folders" : @[ docs, folderLink ]});
  GWDockTile *docsTile = TileNamed(dock, @"Docs");
  NSImage *sized = [docsTile imageForPixels:64];
  PASS(sized != nil && sized != docsTile.image && fabs([sized size].width - 64) < 1 &&
           fabs([sized size].height - 64) < 1,
       "the image is a fresh one whose longer side is that many pixels");
  PASS([docsTile imageForPixels:64] == sized, "made once for a size");
  PASS([docsTile imageForPixels:80] != sized, "and made again for another");
  PASS(TileNamed(dock, @"DocsLink").isLink && !docsTile.isLink,
       "a link's tile is marked, so the Dock draws the arrow over its target's icon");
  END_SET("S-DOCK-055 Q-B-0155 a tile's icon is a fresh image of the size it is drawn at")

  START_SET("S-DOCK-062 Q-B-0192 the Dock appears once, when its sources are in")
  dock = MakeDock(@{@"applications" : @{ @"0" : Entry(@"Alpha", alpha) }});
  [dock setValue:@NO forKey:@"_startupScanned"];
  [dock showDock];
  PASS(![[dock valueForKey:@"_shown"] boolValue], "it is not shown before the window scan is in");
  NSUInteger scan = [[dock valueForKey:@"_adoptionScan"] unsignedIntegerValue];
  [dock applyAdoptions:@[ @(scan + 1), @[] ]];
  PASS(![[dock valueForKey:@"_shown"] boolValue],
       "a result of a scan that was replaced does not show it");
  [dock applyAdoptions:@[ @(scan), @[] ]];
  PASS([[dock valueForKey:@"_shown"] boolValue], "the result of the current scan shows it");
  dock = MakeDock(@{});
  [dock setValue:@NO forKey:@"_startupScanned"];
  [dock showDock];
  [Memory.store setObject:@YES forKey:@"hidedock"];
  [dock defaultsChanged:nil];
  PASS([[dock valueForKey:@"_shown"] boolValue], "a switch of Show Dock ends the wait");
  dock = MakeDock(@{});
  [dock setValue:@NO forKey:@"_startupScanned"];
  [dock showDock];
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:4];
  while (![[dock valueForKey:@"_shown"] boolValue] && [limit timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
  }
  PASS([[dock valueForKey:@"_shown"] boolValue], "and it is shown within a bounded time");
  END_SET("S-DOCK-062 Q-B-0192 the Dock appears once, when its sources are in")

  START_SET("S-DOCK-066 the bar keeps its thickness while the Dock animates")
  for (NSNumber *code in @[ @0, @1, @2 ]) {
    dock = MakeDock(
        @{@"dockposition" : code,
          @"applications" : @{ @"0" : Entry(@"Alpha", alpha) }});
    [dock showDock];
    CGFloat thickness = [dock restThickness];
    NSRect rest = [dock currentBar];
    BOOL flat =
        [[[dock valueForKey:@"_edge"] description] isEqual:[@(GWScreenEdgeBottom) description]];
    CGFloat across = flat ? NSHeight(rest) : NSWidth(rest);
    PASS(fabs(across - thickness) < 0.01, "at rest the bar is one tile thick (edge %d)",
         [code intValue]);
    [dock setValue:@(NSWidth([dock windowFrame]) / 3) forKey:@"_pointerAlong"];
    [dock computeFramesInto:[dock valueForKey:@"_frames"] progress:1];
    NSRect magnified = [dock currentBar];
    across = flat ? NSHeight(magnified) : NSWidth(magnified);
    PASS(fabs(across - thickness) < 0.01,
         "magnified, only its length changes, not its thickness (edge %d)", [code intValue]);
    PASS((flat ? NSWidth(magnified) : NSHeight(magnified)) >
             (flat ? NSWidth(rest) : NSHeight(rest)),
         "and the length grows (edge %d)", [code intValue]);
    [dock keepPaths:@[ gamma ] atAlong:5000];
    NSMapTable *entering = [dock valueForKey:@"_growing"];
    [entering setObject:@([NSDate timeIntervalSinceReferenceDate])
                 forKey:TileNamed(dock, @"Gamma")];
    [dock computeFramesInto:[dock valueForKey:@"_frames"] progress:0];
    NSRect during = [dock currentBar];
    across = flat ? NSHeight(during) : NSWidth(during);
    PASS(fabs(across - thickness) < 0.01, "while a tile grows in (edge %d)", [code intValue]);
    [entering removeAllObjects];
  }
  END_SET("S-DOCK-066 the bar keeps its thickness while the Dock animates")

  START_SET("S-DOCK-067 the Dock follows the defaults while running")
  dock = MakeDock(@{@"dockposition" : @2, @"dockstyle" : @0});
  NSView *dockView = [dock valueForKey:@"_view"];
  [dockView setNeedsDisplay:NO];
  [Memory.store setObject:@2 forKey:@"dockstyle"];
  [dock defaultsChanged:nil];
  PASS([dockView needsDisplay], "a changed style redraws the Dock at once");
  RecordingSource *source = [[[RecordingSource alloc] init] autorelease];
  [GWFolderModel setChangeSource:source];
  dock = MakeDock(@{});
  PASS([source.paths count] == 1 && [[source.paths lastObject] hasSuffix:@"Library/Preferences"],
       "the folder of the preferences is watched, with no timer");
  NSUInteger before = Memory.syncs;
  GWChangeHandler handler = [source.handlers lastObject];
  handler(nil);
  PASS(Memory.syncs == before + 1, "a change there makes the defaults read the file again");
  dock = nil;
  [GWFolderModel setChangeSource:nil];
  END_SET("S-DOCK-067 the Dock follows the defaults while running")

  START_SET("S-DOCK-063 the tiles' images are ready when the Dock is first shown")
  dock = MakeDock(@{@"applications" : @{ @"0" : Entry(@"Alpha", alpha) }, @"folders" : @[ docs ]});
  BOOL ready = YES;
  for (GWDockTile *tile in Tiles(dock)) {
    ready = ready && tile.image != nil;
  }
  PASS(ready && ![[dock valueForKey:@"_shown"] boolValue],
       "every tile has its image before the Dock is shown");
  END_SET("S-DOCK-063 the tiles' images are ready when the Dock is first shown")

  START_SET("S-PLAT-206 Q-B-0199 the Dock at a scale of 1.5")
  /* Window frames are device pixels and the view is points: the window
   * must sit at the screen's own edge and hold the bar the view lays out,
   * on every edge (the bar was cut off at the right and the bottom). */
  NSSize rootSize = [[GWWindowServer sharedServer] rootSize];
  NSRect whole = NSMakeRect(0, 0, rootSize.width, rootSize.height);
  NSString *names[] = { @"left", @"right", @"bottom" };
  for (int position = 0; position < 3; position++) {
    dock = MakeDock(@{
      @"dockposition" : @(position),
      @"GSScaleFactor" : @"1.5",
      @"applications" : @{ @"0" : Entry(@"Alpha", alpha), @"1" : Entry(@"Beta", beta) }
    });
    [dock showDock];
    frame = [[dock window] frame];
    NSRect bounds = [[dock valueForKey:@"_view"] bounds];
    bar = [dock restBar];
    BOOL atEdge = position == 0   ? NSMinX(frame) == 0
                  : position == 1 ? NSMaxX(frame) == rootSize.width
                                  : NSMinY(frame) == 0;
    PASS(atEdge && NSContainsRect(whole, frame),
         "%s: the window is on the screen at its edge (%s on %s)", [names[position] UTF8String],
         [NSStringFromRect(frame) UTF8String], [NSStringFromRect(whole) UTF8String]);
    /* Beside the menu bar (22 points) the bar does not go. */
    CGFloat middle = position == 2 ? NSMidX(frame) - rootSize.width / 2
                                   : NSMidY(frame) - (rootSize.height - 22 * 1.5) / 2;
    PASS(fabs(middle) <= 1 && NSMaxY(frame) <= rootSize.height - (position == 2 ? 0 : 22 * 1.5),
         "%s: and in the middle of it, below the menu bar", [names[position] UTF8String]);
    PASS(fabs(NSWidth(bounds) * 1.5 - NSWidth(frame)) < 0.01 &&
             fabs(NSHeight(bounds) * 1.5 - NSHeight(frame)) < 0.01,
         "%s: the view is the window in points (%s in %s)", [names[position] UTF8String],
         [NSStringFromRect(bounds) UTF8String], [NSStringFromRect(frame) UTF8String]);
    BOOL edgeOfView = position == 0   ? NSMinX(bar) == 0
                      : position == 1 ? fabs(NSMaxX(bar) - NSWidth(bounds)) < 0.01
                                      : NSMinY(bar) == 0;
    PASS(NSContainsRect(bounds, bar) && edgeOfView,
         "%s: the bar lies whole in the view, at its screen edge (%s in %s)",
         [names[position] UTF8String], [NSStringFromRect(bar) UTF8String],
         [NSStringFromRect(bounds) UTF8String]);
    NSArray *tiles = [dock protocolTiles];
    BOOL onScreen = [tiles count] > 0;
    for (NSDictionary *tile in tiles) {
      onScreen = onScreen && NSContainsRect(frame, NSRectFromString([tile objectForKey:@"frame"]));
    }
    PASS(onScreen, "%s: every tile is on the screen inside the window (%s)",
         [names[position] UTF8String], [[[tiles lastObject] objectForKey:@"frame"] UTF8String]);
  }
  END_SET("S-PLAT-206 Q-B-0199 the Dock at a scale of 1.5")

  [manager removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
