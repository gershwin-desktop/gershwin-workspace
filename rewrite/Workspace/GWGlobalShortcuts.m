/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWGlobalShortcuts.h"
#import "GWLauncher.h"
#import <GWPlatform/GWWindowServer.h>

NSString *const GWGlobalShortcutsDomain = @"GlobalShortcuts";
NSString *const GWGlobalShortcutsNoticeObject = @"GlobalShortcuts";
NSString *const GWGlobalShortcutsChangedNotice = @"GSGlobalShortcutsConfigurationChanged";
NSString *const GWGlobalShortcutsDisableNotice = @"GSGlobalShortcutsTemporaryDisable";
NSString *const GWGlobalShortcutsEnableNotice = @"GSGlobalShortcutsReEnable";

/* The plists the system and the local administrator ship; the user's
 * domain overrides them (S-SHELL-224). */
static NSArray *SharedTablePaths(void)
{
  return @[
    @"/System/Library/Preferences/GlobalShortcuts.plist",
    @"/Library/Preferences/GlobalShortcuts.plist"
  ];
}

static NSDictionary *MergedTable(void)
{
  NSMutableArray *tables = [NSMutableArray array];
  for (NSString *path in SharedTablePaths()) {
    NSDictionary *table = [NSDictionary dictionaryWithContentsOfFile:path];
    if (table != nil) {
      [tables addObject:table];
    }
  }
  /* A new defaults object reads the file again; the shared one keeps what
   * it read first (Q-B-0034).  A new object holds no persistent domain
   * until it is synchronized, so without that the user's lines were never
   * seen. */
  NSUserDefaults *fresh = [[NSUserDefaults alloc] init];
  [fresh synchronize];
  NSDictionary *user = [fresh persistentDomainForName:GWGlobalShortcutsDomain];
  if (user != nil) {
    [tables addObject:user];
  }
  return GWShortcutMergeTables(tables);
}

@implementation GWGlobalShortcuts {
  id<GWKeyGrabbing> _grabber;
  GWShortcutState *_state;
  /* What the table says, and what of it the grabber accepted. */
  NSArray *_wanted;
  NSArray *_entries;
  NSArray *_textRejections;  /* lines of the table that cannot be used */
  NSArray *_inUseRejections; /* lines another client holds */
}

@synthesize tableProvider = _tableProvider;
@synthesize runner = _runner;
@synthesize entries = _entries;

- (instancetype)initWithGrabber:(id<GWKeyGrabbing>)grabber
{
  self = [super init];
  if (self != nil) {
    _grabber = grabber;
    _state = [[GWShortcutState alloc] init];
    _entries = @[];
    _textRejections = @[];
    _inUseRejections = @[];
    _wanted = @[];
    _tableProvider = ^NSDictionary * {
      return MergedTable();
    };
    _runner = ^(NSArray *words) {
      NSString *program = GWShortcutResolveProgram(
          [words objectAtIndex:0],
          [[[NSProcessInfo processInfo] environment] objectForKey:@"PATH"]);
      if (program == nil) {
        NSLog(@"Global shortcut: %@ is not a program", [words objectAtIndex:0]);
        return;
      }
      /* The launcher gives the environment of every program started for
       * the user and watches the start (S-SHELL-100). */
      [GWLauncher launchProgramAtPath:program
                            arguments:[words subarrayWithRange:NSMakeRange(1, [words count] - 1)]
                            directory:NSHomeDirectory()];
    };
  }
  return self;
}

- (NSArray *)rejections
{
  return [_textRejections arrayByAddingObjectsFromArray:_inUseRejections];
}

- (GWShortcutPhase)phase
{
  return [_state phase];
}

/* Grabs the wanted lines; the ones another client holds are reported and
 * the others stay. */
- (void)grabWanted
{
  NSMutableArray *grabbed = [NSMutableArray array];
  NSMutableArray *refused = [NSMutableArray array];

  for (GWShortcutEntry *entry in _wanted) {
    if ([_grabber grabKey:[[entry combo] keyName] modifiers:[[entry combo] modifiers]]) {
      [grabbed addObject:entry];
    }
    else {
      NSLog(@"Global shortcut %@ is in use by another program or names no key",
            [[entry combo] canonicalString]);
      [refused addObject:[GWShortcutRejection rejectionWithText:[[entry combo] canonicalString]
                                                         reason:GWShortcutRejectInUse]];
    }
  }
  _entries = grabbed;
  _inUseRejections = refused;
}

/* Takes the table as the wanted lines, with the rejections of the text. */
- (void)readTable:(NSDictionary *)table
{
  NSArray *refused = nil;

  _wanted = [GWShortcutTable entriesFromDictionary:table rejections:&refused];
  _textRejections = refused;
  for (GWShortcutRejection *rejection in refused) {
    NSLog(@"Global shortcut %@ is not used: %@", [rejection text], [rejection reason]);
  }
}

- (BOOL)start
{
  if ([_state phase] != GWShortcutPhaseStopped || ![_grabber keyGrabsAvailable]) {
    return NO;
  }
  [_state start];
  __weak GWGlobalShortcuts *weakSelf = self;
  [_grabber setKeyHandler:^(NSString *keyName, GWKeyModifiers modifiers) {
    [weakSelf handleKey:keyName modifiers:modifiers];
  }];
  [self readTable:_tableProvider()];
  [self grabWanted];
  [self observeNotices];
  return YES;
}

- (void)stop
{
  if (![_state stop]) {
    return;
  }
  [[NSDistributedNotificationCenter defaultCenter] removeObserver:self];
  [_grabber releaseKeyGrabs];
  [_grabber setKeyHandler:nil];
  _entries = @[];
}

#pragma mark - The preferences pane

- (void)observeNotices
{
  NSDistributedNotificationCenter *center = [NSDistributedNotificationCenter defaultCenter];
  [center addObserver:self
             selector:@selector(configurationChanged:)
                 name:GWGlobalShortcutsChangedNotice
               object:GWGlobalShortcutsNoticeObject];
  [center addObserver:self
             selector:@selector(temporaryDisable:)
                 name:GWGlobalShortcutsDisableNotice
               object:GWGlobalShortcutsNoticeObject];
  [center addObserver:self
             selector:@selector(reEnable:)
                 name:GWGlobalShortcutsEnableNotice
               object:GWGlobalShortcutsNoticeObject];
}

- (void)configurationChanged:(NSNotification *)notice
{
  /* The pane sends the table it merged itself, which is newer than any
   * file that is still being written. */
  NSDictionary *table = GWShortcutTableFromPayload([[notice userInfo] objectForKey:@"shortcuts"]);
  if (table != nil) {
    [self reloadFromTable:table];
  }
  else {
    [self reload];
  }
}

- (void)temporaryDisable:(NSNotification *)notice
{
  [self suspend];
}

- (void)reEnable:(NSNotification *)notice
{
  [self resume];
}

- (BOOL)suspend
{
  if (![_state suspend]) {
    return NO;
  }
  [_grabber releaseKeyGrabs];
  _entries = @[];
  return YES;
}

- (BOOL)resume
{
  if (![_state resume]) {
    return NO;
  }
  [self grabWanted];
  return YES;
}

- (void)reload
{
  if ([_state phase] != GWShortcutPhaseStopped) {
    [self reloadFromTable:_tableProvider()];
  }
}

- (void)reloadFromTable:(NSDictionary *)table
{
  if ([_state phase] == GWShortcutPhaseStopped) {
    return;
  }
  NSArray *before = _wanted;
  [self readTable:table];
  if (![GWShortcutTable entries:before differFromEntries:_wanted]) {
    return;
  }
  /* Only a changed pair costs the grabs; a Suspended manager grabs the new
   * table because the user has just recorded it (Q-B-0033). */
  [_grabber releaseKeyGrabs];
  _entries = @[];
  if ([_state reconfigure]) {
    [self grabWanted];
  }
}

- (void)handleKey:(NSString *)keyName modifiers:(GWKeyModifiers)modifiers
{
  if ([_state phase] != GWShortcutPhaseRunning) {
    return;
  }
  for (GWShortcutEntry *entry in _entries) {
    if ([[[entry combo] keyName] isEqualToString:keyName] &&
        [[entry combo] modifiers] == modifiers) {
      NSArray *words = GWShortcutSplitCommandLine([entry command]);
      if (words == nil) {
        NSLog(@"Global shortcut %@: the command cannot be read", [[entry combo] canonicalString]);
        return;
      }
      _runner(words);
      return;
    }
  }
}

+ (GWGlobalShortcuts *)startShared
{
  /* A connection of its own: the grabs and their events must not share the
   * queue of the toolkit's connection (S-PLAT-404). */
  GWWindowServer *server = [[GWWindowServer alloc] initWithDisplayName:nil];
  GWGlobalShortcuts *shortcuts = [[GWGlobalShortcuts alloc] initWithGrabber:server];
  if (![shortcuts start]) {
    [server close];
    return nil;
  }
  return shortcuts;
}

@end
