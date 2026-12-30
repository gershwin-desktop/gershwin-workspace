/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWOpenWith.h"
#import "GWAlert.h"
#import "GWClassicOpen.h"
#import "GWInteractionRules.h"
#import "GWItemCollectionController.h"
#import "GWLauncher.h"
#import "GWLocalization.h"
#import "GWOperations.h"
#import <GWCore/GWCore.h>

NSString *const GWAppForExtensionDidChangeNotification = @"GWAppForExtensionDidChangeNotification";

static NSString *const OtherTitle = GWLocalizedNoop(@"Other...", @"Open With menu item");

static NSWorkspace *Workspace(void)
{
  return [NSWorkspace sharedWorkspace];
}

/* An application the registry names but that was deleted since is left out
 * of a menu about to open. */
static BOOL ApplicationExists(NSString *name)
{
  NSString *path = [Workspace() fullPathForApplication:name];
  return path != nil && [[NSFileManager defaultManager] fileExistsAtPath:path];
}

/* Folders and applications open in their own way; only documents have an
 * application of their own. */
static BOOL IsDocument(NSString *path)
{
  BOOL folder = NO;
  if (![[NSFileManager defaultManager] fileExistsAtPath:path isDirectory:&folder]) {
    return NO;
  }
  return !folder ||
         ([GWOperations isPackage:path] && ![[path pathExtension] isEqualToString:@"app"]);
}

const NSTimeInterval GWSelectionRest = 0.1;

@implementation GWOpenWith {
  __weak NSMenu *_menu;
  /* The applications the menu bar's submenu names now. */
  NSArray *_menuNames;
  NSArray * (^_selection)(void);
  GWRebuildGate *_gate;
  NSDate *_lastRebuild;
  NSTask *_rebuildTask;
}

+ (GWOpenWith *)sharedOpenWith
{
  static GWOpenWith *shared;
  if (shared == nil) {
    shared = [[GWOpenWith alloc] init];
  }
  return shared;
}

#pragma mark - Applications

+ (NSArray *)applicationsForPath:(NSString *)path defaultName:(NSString **)def
{
  NSString *extension = [path pathExtension];
  NSString *best = nil;
  NSMutableArray *names = [NSMutableArray array];
  BOOL classic = GWOpensInClassicEnvironment(path);
  if (classic) {
    best = GWClassicApplication();
    [names addObject:best];
  }
  else if (IsDocument(path) && [extension length] > 0) {
    for (NSString *name in [[Workspace() infoForExtension:extension] allKeys]) {
      if (ApplicationExists(name)) {
        [names addObject:name];
      }
    }
    best = [Workspace() getBestAppInRole:nil forExtension:extension];
    if (best != nil && !ApplicationExists(best)) {
      best = nil;
    }
  }
  if (def != NULL) {
    *def = best;
  }
  return GWOpenWithOrder(names, best);
}

+ (NSString *)boundApplicationOfPath:(NSString *)path
{
  NSData *fork = [GWAlias resourceForkAtPath:path];
  NSString *application = GWApplicationInBindingResource([GWAlias resourceOfType:"usro"
                                                                      resourceID:0
                                                                  inResourceFork:fork]);
  return [[NSFileManager defaultManager] fileExistsAtPath:application] ? application : nil;
}

+ (BOOL)bindPath:(NSString *)path toApplication:(NSString *)application error:(NSString **)error
{
  NSData *resource = GWApplicationBindingResource(application);
  NSData *fork = [GWAlias resourceForkAtPath:path];
  NSString *reason = nil;
  if (resource == nil) {
    reason = GWLocalized(@"The application's path is too long.", @"Open With refusal");
  }
  else if (fork != nil && [GWAlias resourceOfType:"usro" resourceID:0 inResourceFork:fork] == nil) {
    /* The fork holds a custom icon or an alias record, which one binding
     * must not replace. */
    reason = GWLocalized(@"The file keeps other Finder data that a binding would replace.",
                         @"Open With refusal");
  }
  else if (![GWAlias storeFinderInfo:[GWAlias finderInfoAtPath:path]
                        resourceFork:[GWAlias resourceForkWithType:"usro"
                                                        resourceID:0
                                                              data:resource]
                              atPath:path
                          useSidecar:NO
                               error:NULL]) {
    reason = GWLocalized(@"The file's Finder data cannot be written.", @"Open With refusal");
  }
  if (reason != nil && error != NULL) {
    *error = reason;
  }
  return reason == nil;
}

+ (void)changeAllLike:(NSString *)path toApplication:(NSString *)application
{
  NSString *extension = [path pathExtension];
  if ([extension length] == 0 || [application length] == 0) {
    return;
  }
  [Workspace() setBestApp:application inRole:nil forExtension:extension];
  [[NSDistributedNotificationCenter defaultCenter]
      postNotificationName:GWAppForExtensionDidChangeNotification
                    object:nil
                  userInfo:GWAppForExtensionUserInfo(application, @[ extension ])];
}

- (void)startListening
{
  [[NSDistributedNotificationCenter defaultCenter]
      addObserver:self
         selector:@selector(applicationForExtensionChanged:)
             name:GWAppForExtensionDidChangeNotification
           object:nil];
}

/* The system workspace keeps a role per extension; a program that changed
 * one tells every other, which updates its own (S-PREF-401). */
- (void)applicationForExtensionChanged:(NSNotification *)note
{
  if ([[[note userInfo] objectForKey:GWSettingsSenderKey] intValue] == getpid()) {
    return;
  }
  NSString *application = [[note userInfo] objectForKey:@"app"];
  NSArray *extensions = [[note userInfo] objectForKey:@"exts"];
  if (![application isKindOfClass:[NSString class]] ||
      ![extensions isKindOfClass:[NSArray class]]) {
    return;
  }
  for (NSString *extension in extensions) {
    if ([extension isKindOfClass:[NSString class]] &&
        ![[Workspace() getBestAppInRole:nil forExtension:extension] isEqual:application]) {
      [Workspace() setBestApp:application inRole:nil forExtension:extension];
    }
  }
}

#pragma mark - Application list

/* An application the list does not know, or whose Info.plist is newer than
 * the last rebuild, is looked for once, so the menus and every running
 * program learn it (S-PREF-401). */
+ (void)noteApplication:(NSString *)path
{
  GWOpenWith *me = [self sharedOpenWith];
  NSString *name = [[path lastPathComponent] stringByDeletingPathExtension];
  NSString *plist = [path stringByAppendingPathComponent:@"Contents/Info.plist"];
  NSDate *changed = [[[NSFileManager defaultManager] attributesOfItemAtPath:plist error:NULL]
      fileModificationDate];
  if (GWApplicationListStale([Workspace() fullPathForApplication:name], path, changed,
                             me -> _lastRebuild)) {
    [me requestRebuild];
  }
}

/* The rebuild reads every installed bundle, so it runs as its own process,
 * one at a time; changes seen while it runs cause one more run. */
- (void)requestRebuild
{
  if (_gate == nil) {
    _gate = [[GWRebuildGate alloc] init];
  }
  if ([_gate requestRun]) {
    [self startRebuild];
  }
}

/* -findApplications runs the same tool but waits for it, and NSWorkspace's
 * tables may only be touched on the main thread: the tool runs on its own
 * and its end, seen on the run loop, has NSWorkspace read the tables again
 * through the notification it listens for. */
- (void)startRebuild
{
  _lastRebuild = [NSDate date];
  NSString *tool = [NSTask launchPathForTool:@"make_services"];
  if (tool != nil) {
    _rebuildTask = [[NSTask alloc] init];
    [_rebuildTask setLaunchPath:tool];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(rebuildFinished:)
                                                 name:NSTaskDidTerminateNotification
                                               object:_rebuildTask];
    @try {
      [_rebuildTask launch];
      return;
    }
    @catch (NSException *exception) {
      NSLog(@"The application list cannot be rebuilt: %@", [exception reason]);
    }
  }
  [self rebuildFinished:nil];
}

- (void)rebuildFinished:(NSNotification *)notification
{
  if (_rebuildTask != nil) {
    [[NSNotificationCenter defaultCenter] removeObserver:self
                                                    name:NSTaskDidTerminateNotification
                                                  object:_rebuildTask];
    _rebuildTask = nil;
  }
  [[NSNotificationCenter defaultCenter] postNotificationName:@"GSHousekeeping" object:nil];
  if ([_gate runFinished]) {
    [self startRebuild];
  }
}

#pragma mark - Opening

+ (BOOL)openPath:(NSString *)path
{
  /* Opening a FIFO would block, a device could misbehave (Q-A-0224). */
  if (!GWPathOpensContents(path)) {
    return NO;
  }
  NSString *bound = [self boundApplicationOfPath:path];
  if (bound != nil) {
    return [GWLauncher openFile:path withApplication:bound];
  }
  NSString *application = nil, *type = nil;
  [Workspace() getInfoForFile:path application:&application type:&type];
  /* An ELF file is the launcher's to explain, and a location file opens
   * its link, never a document to choose an application for (S-SHELL-117,
   * S-SHELL-118, S-SHELL-141). */
  BOOL runsOrReads = [GWLauncher isProgramFile:path] || [GWLauncher opensAsText:path] ||
                     GWExecutableRoleOfFile(path) != GWExecutableRoleNone ||
                     [GWLocationFile linkOfFileAtPath:path] != nil;
  if ([[path pathExtension] isEqualToString:@"app"]) {
    [self noteApplication:path];
  }
  if (application == nil && IsDocument(path) && !runsOrReads &&
      !GWOpensInClassicEnvironment(path)) {
    /* Nobody claims it: the user is asked, as with Other.... */
    [self chooseApplicationForPaths:@[ path ]];
    return NO;
  }
  return [GWLauncher openFile:path];
}

+ (BOOL)openPaths:(NSArray *)paths withApplication:(NSString *)application
{
  if ([application isAbsolutePath]) {
    [self noteApplication:application];
  }
  /* A stationery pad is opened as a copy by the launcher (S-VIEW-365). */
  BOOL opened = YES;
  for (NSString *path in paths) {
    opened = [GWLauncher openFile:path withApplication:application] && opened;
  }
  return opened;
}

+ (void)chooseApplicationForPaths:(NSArray *)paths
{
  if ([paths count] == 0) {
    return;
  }
  /* After the current event, so a menu command or a protocol request is
   * answered before the modal panel runs. */
  [[self sharedOpenWith] performSelector:@selector(runChooserForPaths:)
                              withObject:[paths copy]
                              afterDelay:0];
}

- (void)runChooserForPaths:(NSArray *)paths
{
  NSOpenPanel *panel = [NSOpenPanel openPanel];
  [panel setTitle:GWLocalized(@"Choose Application", @"window title")];
  [panel setPrompt:GWLocalized(@"Open", @"button")];
  [panel setCanChooseDirectories:NO];
  [panel setAllowsMultipleSelection:NO];
  NSButton *always = nil;
  if ([paths count] == 1) {
    always = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, 200, 22)];
    [always setButtonType:NSSwitchButton];
    [always setTitle:GWLocalized(@"Always Open With", @"checkbox")];
    [always sizeToFit];
    [panel setAccessoryView:always];
  }
  NSString *folder = @"/Applications";
  if (![[NSFileManager defaultManager] fileExistsAtPath:folder]) {
    folder = @"/System/Applications";
  }
  if ([panel runModalForDirectory:folder file:nil types:@[ @"app" ]] != NSOKButton) {
    return;
  }
  NSString *application = [panel filename];
  [GWOpenWith noteApplication:application];
  if ([always state] == NSOnState) {
    NSString *error = nil;
    if (![GWOpenWith bindPath:[paths firstObject] toApplication:application error:&error]) {
      GWShowAlert(GWLocalized(@"Open With", @"menu item and alert title"), error);
    }
  }
  [GWOpenWith openPaths:paths withApplication:application];
}

#pragma mark - Menus

/* The applications every path can open with, the first path's default
 * first. */
+ (NSArray *)applicationsForPaths:(NSArray *)paths defaultName:(NSString **)def
{
  NSArray *common = nil;
  NSString *best = nil;
  /* What a document opens with depends on its extension alone, so the
   * registry is asked once per extension, not once per path: this runs on
   * every selection change, with ten thousand paths for Select All. */
  NSMutableDictionary *byExtension = [NSMutableDictionary dictionary];
  NSMutableSet *applied = [NSMutableSet set];
  for (NSString *path in paths) {
    if (common != nil && [common count] == 0) {
      /* Nothing is common any more and nothing can add to it. */
      break;
    }
    NSString *extension = [path pathExtension];
    /* Only names that say little are worth reading for. */
    BOOL classic = [extension length] == 0 && GWOpensInClassicEnvironment(path);
    BOOL document = classic || (IsDocument(path) && [extension length] > 0);
    NSString *key = classic ? @"/classic" : document ? extension : @"";
    NSArray *entry = [byExtension objectForKey:key];
    if (entry == nil) {
      NSString *mine = nil;
      NSArray *names = document ? [self applicationsForPath:path defaultName:&mine] : @[];
      entry = @[ names, mine ?: [NSNull null] ];
      [byExtension setObject:entry forKey:key];
    }
    NSArray *names = [entry objectAtIndex:0];
    if (common == nil) {
      common = names;
      id first = [entry objectAtIndex:1];
      best = first == [NSNull null] ? nil : first;
      [applied addObject:key];
      continue;
    }
    /* Narrowing by the same list twice changes nothing. */
    if (![applied containsObject:key]) {
      common = GWOpenWithCommonNames(common, names);
      [applied addObject:key];
    }
  }
  if (![common containsObject:best]) {
    best = nil;
  }
  if (def != NULL) {
    *def = best;
  }
  return common ?: @[];
}

/* main is YES for the menu bar's submenu, whose commands go to the
 * responder chain and act on the selection of the moment. */
- (void)fillMenu:(NSMenu *)menu forPaths:(NSArray *)paths main:(BOOL)main
{
  /* The default leads the list but is not marked, as in the old
   * application. */
  [self fillMenu:menu
       withNames:[GWOpenWith applicationsForPaths:paths defaultName:NULL]
        forPaths:paths
            main:main];
}

- (void)fillMenu:(NSMenu *)menu withNames:(NSArray *)names forPaths:(NSArray *)paths main:(BOOL)main
{
  while ([menu numberOfItems] > 0) {
    [menu removeItemAtIndex:0];
  }
  for (NSString *name in names) {
    NSMenuItem *item = [[NSMenuItem alloc]
        initWithTitle:GWOpenWithMenuTitle(name)
               action:main ? @selector(openWithApplication:) : @selector(openWithChosen:)
        keyEquivalent:@""];
    [item setRepresentedObject:main ? name : @{ @"app" : name, @"paths" : paths }];
    if (!main) {
      [item setTarget:self];
    }
    [menu addItem:item];
  }
  if ([names count] > 0) {
    [menu addItem:(NSMenuItem *)[NSMenuItem separatorItem]];
  }
  NSMenuItem *other = [[NSMenuItem alloc]
      initWithTitle:GWLocalizedKey(OtherTitle)
             action:main ? @selector(openWithOther:) : @selector(openWithChosen:)
      keyEquivalent:@""];
  if (!main) {
    [other setTarget:self];
    [other setRepresentedObject:@{ @"paths" : paths }];
  }
  [menu addItem:other];
}

- (void)attachToMenu:(NSMenu *)menu selection:(NSArray * (^)(void))selection
{
  _menu = menu;
  _menuNames = nil;
  _selection = [selection copy];
  /* Filled when the selection or the key window changes, not as a menu
   * delegate: GNUstep updates a delegate's menu in the middle of a key
   * equivalent search that counted its items before, so a menu that
   * shrinks there raises. */
  NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
  [center addObserver:self
             selector:@selector(selectionChanged:)
                 name:GWItemCollectionSelectionDidChangeNotification
               object:nil];
  [center addObserver:self
             selector:@selector(refreshMenu:)
                 name:NSWindowDidBecomeKeyNotification
               object:nil];
  [self refreshMenu:nil];
}

- (void)selectionChanged:(NSNotification *)note
{
  [NSObject cancelPreviousPerformRequestsWithTarget:self
                                           selector:@selector(refreshMenu:)
                                             object:nil];
  _refreshPending = YES;
  [self performSelector:@selector(refreshMenu:)
             withObject:nil
             afterDelay:GWSelectionRest
                inModes:@[
                  NSDefaultRunLoopMode, NSEventTrackingRunLoopMode, NSModalPanelRunLoopMode
                ]];
}

/* The menu bar's submenu names applications alone, so the same names are
 * the same menu: a selection that moves among files of one type builds
 * nothing (S-VIEW-436). */
- (void)refreshMenu:(NSNotification *)note
{
  [NSObject cancelPreviousPerformRequestsWithTarget:self
                                           selector:@selector(refreshMenu:)
                                             object:nil];
  _refreshPending = NO;
  if (_menu == nil) {
    return;
  }
  NSArray *paths = _selection != nil ? _selection() : @[];
  NSArray *names = [GWOpenWith applicationsForPaths:paths defaultName:NULL];
  if (_menuNames != nil && [names isEqualToArray:_menuNames] && [_menu numberOfItems] > 0) {
    return;
  }
  _menuNames = [names copy];
  [self fillMenu:_menu withNames:names forPaths:paths main:YES];
}

+ (NSMenuItem *)menuItemForPaths:(NSArray *)paths
{
  /* Folders and applications have no application to choose. */
  NSUInteger documents = 0;
  for (NSString *path in paths) {
    documents += IsDocument(path) ? 1 : 0;
  }
  if (documents == 0) {
    return nil;
  }
  NSMenu *submenu =
      [[NSMenu alloc] initWithTitle:GWLocalized(@"Open With", @"menu item and alert title")];
  [[self sharedOpenWith] fillMenu:submenu forPaths:paths main:NO];
  NSMenuItem *item =
      [[NSMenuItem alloc] initWithTitle:GWLocalized(@"Open With", @"menu item and alert title")
                                 action:NULL
                          keyEquivalent:@""];
  [item setSubmenu:submenu];
  return item;
}

- (void)openWithChosen:(id)sender
{
  NSDictionary *choice = [sender representedObject];
  NSString *application = [choice objectForKey:@"app"];
  if (application != nil) {
    [GWOpenWith openPaths:[choice objectForKey:@"paths"] withApplication:application];
  }
  else {
    [GWOpenWith chooseApplicationForPaths:[choice objectForKey:@"paths"]];
  }
}

@end

#pragma mark - Info window section

@implementation GWOpenWithSection {
  NSString *_path;
  NSPopUpButton *_popUp;
  NSButton *_changeAll;
  NSTextField *_note;
}

- (instancetype)initWithPath:(NSString *)path
{
  self = [super init];
  if (self != nil) {
    _path = [path copy];
  }
  return self;
}

static NSTextField *NoteLabel(NSString *text, NSRect frame)
{
  NSTextField *label = [[NSTextField alloc] initWithFrame:frame];
  [label setStringValue:text];
  [label setEditable:NO];
  [label setSelectable:NO];
  [label setBordered:NO];
  [label setDrawsBackground:NO];
  [label setFont:[NSFont systemFontOfSize:11]];
  return label;
}

- (CGFloat)fillBody:(NSView *)body width:(CGFloat)width margin:(CGFloat)margin
{
  CGFloat inner = width - 2 * margin;
  if (!IsDocument(_path) || [[_path pathExtension] length] == 0) {
    _note =
        NoteLabel(IsDocument(_path)
                      ? GWLocalized(@"Files without an extension open as the system decides.",
                                    @"Open With note in the Info window")
                      : GWLocalized(@"Opens in Workspace.", @"Open With note in the Info window"),
                  NSMakeRect(margin, 2, inner, 17));
    [body setSubviews:@[ _note ]];
    return 23;
  }
  NSString *best = nil;
  NSArray *names = [GWOpenWith applicationsForPath:_path defaultName:&best];
  NSString *bound = [GWOpenWith boundApplicationOfPath:_path];
  NSString *chosen =
      bound != nil ? [[bound lastPathComponent] stringByDeletingPathExtension] : best;
  if (_popUp == nil) {
    _popUp = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(margin, 2, inner, 22) pullsDown:NO];
    [_popUp setTarget:self];
    [_popUp setAction:@selector(choose:)];
    _changeAll = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, 100, 22)];
    [_changeAll setTitle:GWLocalized(@"Change All...", @"button")];
    [_changeAll setBezelStyle:NSRoundedBezelStyle];
    [_changeAll setTarget:self];
    [_changeAll setAction:@selector(changeAll:)];
    [_changeAll sizeToFit];
  }
  [_popUp removeAllItems];
  NSMutableArray *titles = [NSMutableArray arrayWithArray:names];
  if (chosen != nil && ![titles containsObject:chosen]) {
    [titles insertObject:chosen atIndex:0];
  }
  for (NSString *name in titles) {
    [_popUp addItemWithTitle:[name isEqualToString:best]
                                 ? [NSString
                                       stringWithFormat:GWLocalized(
                                                            @"%@ (default)",
                                                            @"Open With: the default application"),
                                                        name]
                                 : name];
    [[_popUp lastItem] setRepresentedObject:name];
  }
  [_popUp addItemWithTitle:GWLocalizedKey(OtherTitle)];
  if (chosen != nil) {
    [_popUp selectItemAtIndex:(NSInteger)[titles indexOfObject:chosen]];
  }
  _note = NoteLabel(GWLocalized(@"Use this application to open all documents like this one.",
                                @"Open With note in the Info window"),
                    NSMakeRect(margin, 28, inner, 17));
  [_changeAll setFrameOrigin:NSMakePoint(width - margin - NSWidth([_changeAll frame]), 48)];
  [_changeAll setEnabled:chosen != nil];
  [body setSubviews:@[ _popUp, _note, _changeAll ]];
  return NSMaxY([_changeAll frame]) + 4;
}

- (NSString *)chosenApplication
{
  return [[_popUp selectedItem] representedObject];
}

- (void)choose:(id)sender
{
  NSString *name = [self chosenApplication];
  if (name == nil) {
    /* Other... chooses, binds and opens through the panel. */
    [GWOpenWith chooseApplicationForPaths:@[ _path ]];
    return;
  }
  NSString *application = [Workspace() fullPathForApplication:name];
  NSString *error = nil;
  if (application == nil || ![GWOpenWith bindPath:_path toApplication:application error:&error]) {
    GWShowAlert(GWLocalized(@"Open With", @"menu item and alert title"),
                error ?: GWLocalized(@"The application cannot be found.", @"Open With refusal"));
  }
  [_changeAll setEnabled:YES];
}

- (void)changeAll:(id)sender
{
  NSString *name = [self chosenApplication];
  if (name == nil) {
    return;
  }
  NSString *question = [NSString
      stringWithFormat:GWLocalized(@"Open all documents with the extension %C.%@%C with %@?",
                                   @"question: extension, application"),
                       (unichar)0x201C, [_path pathExtension], (unichar)0x201D, name];
  if (GWRunAlert(GWLocalized(@"Change All", @"alert title"), question,
                 @[ GWLocalized(@"Continue", @"button"), GWLocalized(@"Cancel", @"button") ],
                 1) == 0) {
    [GWOpenWith changeAllLike:_path toApplication:name];
  }
}

@end
