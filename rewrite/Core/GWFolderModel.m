/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWFolderModel.h"
#import "GWAdministrator.h"
#import "GWEventsChangeSource.h"
#import "GWFolderListing.h"
#import "GWHiddenPolicy.h"
#import "GWItem.h"
#import "GWItemPrivate.h"
#import "GWPollingChangeSource.h"
#import "GWSettings.h"
#import "GWStallGuard.h"

#include <dirent.h>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

/* A burst of file operations lands in one batch (S-CORE-035). */
static const NSTimeInterval GWCoalescingDelay = 0.05;

/* The registry holds models weakly: a model lives only while someone
 * observes it or holds it.  (A weak map table is not reliable on every
 * GNUstep runtime, so the weak reference sits in a small box.) */
@interface GWModelBox : NSObject
@property (nonatomic, weak) GWFolderModel *model;
@end

@implementation GWModelBox
@end

static NSMutableDictionary *LiveModels; /* path -> GWModelBox */
static id<GWChangeSource> ChangeSource;

static GWFolderModel *RegisteredModel(NSString *path)
{
  return [(GWModelBox *)[LiveModels objectForKey:path] model];
}

static void Register(GWFolderModel *model, NSString *path)
{
  GWModelBox *box = [[GWModelBox alloc] init];
  box.model = model;
  [LiveModels setObject:box forKey:path];
}

/* Whether a descriptor held on a folder of this device keeps a volume from
 * being unmounted.  The system disk and the home folder's disk cannot go. */
static BOOL CanBeUnmounted(dev_t device)
{
  struct stat other;
  if (stat("/", &other) == 0 && other.st_dev == device) {
    return NO;
  }
  return stat([NSHomeDirectory() fileSystemRepresentation], &other) != 0 || other.st_dev != device;
}

/* Every model still alive; boxes of models that are gone are dropped. */
static NSArray *AllLiveModels(void)
{
  NSMutableArray *models = [NSMutableArray array];
  for (NSString *path in [LiveModels allKeys]) {
    GWFolderModel *model = RegisteredModel(path);
    if (model != nil) {
      [models addObject:model];
    }
    else {
      [LiveModels removeObjectForKey:path];
    }
  }
  return models;
}

static BOOL FolderIsWritable(NSString *path)
{
  return access([path fileSystemRepresentation], W_OK) == 0;
}

/* Everything a listing reads from the folder: the entries (NSNull when it
 * cannot be read), the names it hides, whether it is writable and whether
 * it takes items.  One unit, so it can be read on any thread. */
static NSArray *ReadFolder(NSString *path)
{
  NSArray *entries = [GWFolderListing itemsInFolder:path];
  return @[
    entries ?: [NSNull null], [GWFolderListing hiddenNamesInFolder:path] ?: [NSSet set],
    @(FolderIsWritable(path)), @(GWFolderTakesItems(path))
  ];
}

@interface GWFolderModel ()
- (void)folderUnreadable;
@end

@implementation GWFolderModel {
  NSArray *_entries; /* every listed item, hidden or not */
  NSSet *_folderHiddenNames;
  GWHiddenPolicy *_policy;
  NSDictionary *_indexByIdentity;
  NSDictionary *_itemsByName;
  NSHashTable *_observers;
  GWFolderModel *_keepAlive; /* a model lives while somebody observes it */
  id _watchToken;
  int _folderDescriptor;
  dev_t _device; /* the watched folder's identity */
  ino_t _inode;
  NSMutableSet *_pendingNames;
  BOOL _flushScheduled;
  BOOL _vanished;
  NSMutableDictionary *_expectedPositions;
  /* (T-036) Listings read off the main thread carry the generation they
   * were started in; any later listing makes them stale (S-CORE-047). */
  NSUInteger _generation;
  NSMutableSet *_hintsInFlight;
  /* When the listing the items come from started: every item was there
   * by then. */
  NSDate *_listedAt;
  /* Listed in this turn of the run loop, so nothing can have been missed
   * yet: the first observer of a model just made needs no second listing
   * of what may be tens of thousands of entries. */
  BOOL _listedThisTurn;
  /* The folder's volume did not answer (GWStallGuard): the model shows
   * what it had, and lists and watches again once the volume answers. */
  BOOL _awaitingVolume;
}

/* Listings still being read, and reports still waiting out their
 * coalescing delay; touched on the main thread only. */
static NSUInteger LoadsInFlight;
/* The end of the turn that listed a model is noted once for all models. */
static BOOL AgeingScheduled;

@synthesize items = _items;

#pragma mark - Registry

+ (void)initialize
{
  if (self != [GWFolderModel class]) {
    return;
  }
  LiveModels = [NSMutableDictionary dictionary];
  NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
  [center addObserver:self
             selector:@selector(settingsChanged:)
                 name:GWSettingsDidChangeNotification
               object:[GWSettings sharedSettings]];
  [center addObserver:self
             selector:@selector(cutSetChanged:)
                 name:GWCutSetDidChangeNotification
               object:nil];
}

+ (instancetype)modelForPath:(NSString *)path
{
  NSString *key = [path stringByStandardizingPath];
  GWFolderModel *model = RegisteredModel(key);
  if (model == nil) {
    model = [[self alloc] initWithPath:key];
    Register(model, key);
  }
  return model;
}

+ (void)noteChangedNames:(NSSet *)names inFolder:(NSString *)folder
{
  [RegisteredModel([folder stringByStandardizingPath]) sourceReported:names];
}

+ (void)setChangeSource:(id<GWChangeSource>)source
{
  ChangeSource = source;
}

+ (id<GWChangeSource>)changeSource
{
  if (ChangeSource == nil) {
    ChangeSource = [GWEventsChangeSource isAvailable] ? [[GWEventsChangeSource alloc] init]
                                                       : [[GWPollingChangeSource alloc] init];
  }
  return ChangeSource;
}

+ (void)settingsChanged:(NSNotification *)note
{
  if (![[note.userInfo objectForKey:GWSettingsGroupKey] isEqual:GWSettingsGroupHiddenFiles]) {
    return;
  }
  GWHiddenPolicy *policy = [GWHiddenPolicy currentPolicy];
  for (GWFolderModel *model in AllLiveModels()) {
    [model applyHiddenPolicy:policy];
  }
}

+ (void)cutSetChanged:(NSNotification *)note
{
  NSSet *paths = [note.userInfo objectForKey:GWCutSetPathsKey];
  for (GWFolderModel *model in AllLiveModels()) {
    [model cutStateChangedForPaths:paths];
  }
}

#pragma mark - Life cycle

- (instancetype)initWithPath:(NSString *)path
{
  self = [super init];
  if (self != nil) {
    _path = [path copy];
    _folderDescriptor = -1;
    _observers = [NSHashTable weakObjectsHashTable];
    _expectedPositions = [NSMutableDictionary dictionary];
    _policy = [GWHiddenPolicy currentPolicy];
    _sortKey = [[GWSettings sharedSettings] defaultSortKey];
    _ascending = YES;
    [self loadSilently];
  }
  return self;
}

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver:self];
  [self stopWatching];
}

- (NSArray *)liveObservers
{
  return [_observers allObjects];
}

- (void)addObserver:(id<GWFolderModelObserver>)observer
{
  if ([_observers containsObject:observer]) {
    return;
  }
  if ([[self liveObservers] count] == 0) {
    _keepAlive = self;
    /* Nobody was told about changes meanwhile: catch up before anyone listens. */
    if (!_listedThisTurn) {
      [self listNow];
    }
    [self startWatching];
  }
  _listedThisTurn = NO;
  [_observers addObject:observer];
}

- (void)removeObserver:(id<GWFolderModelObserver>)observer
{
  [_observers removeObject:observer];
  if ([[self liveObservers] count] == 0) {
    [self stopWatching];
    _keepAlive = nil;
  }
}

#pragma mark - Watching

- (void)startWatching
{
  if (_watchToken != nil || _vanished) {
    return;
  }
  /* Registering a watch looks the folder up, which waits on a volume that
   * does not answer; the watch starts once it does. */
  BOOL known = YES;
  GWGuardedFileExists(_path, NULL, &known);
  if (!known) {
    [self awaitVolume];
    return;
  }
  __weak GWFolderModel *weakSelf = self;
  _watchToken = [[GWFolderModel changeSource] watchPath:_path
                                                handler:^(NSSet *names) {
                                                  [weakSelf sourceReported:names];
                                                }];
  struct stat info;
  if (stat([_path fileSystemRepresentation], &info) != 0) {
    _inode = 0;
    return;
  }
  _device = info.st_dev;
  _inode = info.st_ino;
  /* An open descriptor follows the folder when it moves (S-CORE-043), but
   * never on a volume, which it would keep busy. */
  if (!CanBeUnmounted(info.st_dev)) {
    _folderDescriptor = open([_path fileSystemRepresentation], O_RDONLY | O_CLOEXEC);
  }
}

- (void)stopWatching
{
  if (_watchToken != nil) {
    [[GWFolderModel changeSource] unwatch:_watchToken];
    _watchToken = nil;
  }
  if (_folderDescriptor >= 0) {
    close(_folderDescriptor);
    _folderDescriptor = -1;
  }
  [NSObject cancelPreviousPerformRequestsWithTarget:self
                                           selector:@selector(flushPending)
                                             object:nil];
  if (_flushScheduled) {
    _flushScheduled = NO;
    LoadsInFlight--;
  }
  _pendingNames = nil;
}

- (void)sourceReported:(NSSet *)names
{
  if (_pendingNames == nil) {
    _pendingNames = [NSMutableSet set];
  }
  /* Saving the folder's store must not stir the windows (S-CORE-007). */
  BOOL onlyUnlisted = [names count] > 0;
  for (NSString *name in names) {
    if (![GWHiddenPolicy isAlwaysHiddenName:name]) {
      [_pendingNames addObject:name];
      onlyUnlisted = NO;
    }
  }
  if (onlyUnlisted) {
    return;
  }
  if (!_flushScheduled) {
    _flushScheduled = YES;
    LoadsInFlight++;
    [self performSelector:@selector(flushPending) withObject:nil afterDelay:GWCoalescingDelay];
  }
}

/* (T-036) A watcher's report is read off the main thread, so a folder of
 * tens of thousands of entries leaves the window usable (S-CORE-047).  The
 * hints wait in _hintsInFlight until a listing that is not stale lands. */
- (void)flushPending
{
  if (_hintsInFlight == nil) {
    _hintsInFlight = [NSMutableSet set];
  }
  [_hintsInFlight unionSet:_pendingNames ?: [NSSet set]];
  _pendingNames = nil;
  _flushScheduled = NO;
  LoadsInFlight--;
  if (_vanished) {
    return;
  }
  _generation++;
  LoadsInFlight++;
  [NSThread detachNewThreadSelector:@selector(listInBackground:)
                           toTarget:self
                         withObject:@[ _path, @(_generation) ]];
}

- (void)listInBackground:(NSArray *)job
{
  @autoreleasepool {
    NSString *path = [job objectAtIndex:0];
    NSDate *started = [NSDate date];
    NSArray *read = ReadFolder(path);
    NSArray *result = @[
      [job objectAtIndex:1], [read objectAtIndex:0], [read objectAtIndex:1], [read objectAtIndex:2],
      [read objectAtIndex:3], started
    ];
    [self performSelectorOnMainThread:@selector(finishListing:) withObject:result waitUntilDone:NO];
  }
}

- (void)finishListing:(NSArray *)result
{
  LoadsInFlight--;
  if ([[result objectAtIndex:0] unsignedIntegerValue] != _generation || _vanished) {
    return;
  }
  _writable = [[result objectAtIndex:3] boolValue];
  _takesItems = [[result objectAtIndex:4] boolValue];
  [self applyEntries:[result objectAtIndex:1]
         hiddenNames:[result objectAtIndex:2]
            listedAt:[result objectAtIndex:5]];
}

+ (BOOL)isLoading
{
  return LoadsInFlight > 0;
}

#pragma mark - Reading the folder

- (void)reload
{
  [self listNow];
}

- (void)loadSilently
{
  _listedAt = [NSDate date];
  NSArray *read = [self readFolder];
  _entries = @[];
  _folderHiddenNames = [NSSet set];
  if (read != nil) {
    id entries = [read objectAtIndex:0];
    _entries = entries == [NSNull null] ? @[] : entries;
    _folderHiddenNames = [read objectAtIndex:1];
    _writable = [[read objectAtIndex:2] boolValue];
    _takesItems = [[read objectAtIndex:3] boolValue];
  }
  NSArray *sorted = GWSortedItems([self shownEntries], _sortKey, _ascending);
  [self installItems:sorted];
  _listedThisTurn = YES;
  if (!AgeingScheduled) {
    AgeingScheduled = YES;
    [GWFolderModel performSelector:@selector(listingsAged) withObject:nil afterDelay:0];
  }
}

/* Held by the class, not the models, so a model that nobody keeps still
 * goes away. */
+ (void)listingsAged
{
  AgeingScheduled = NO;
  for (GWFolderModel *model in AllLiveModels()) {
    model->_listedThisTurn = NO;
  }
}

- (NSArray *)shownEntries
{
  NSMutableArray *shown = [NSMutableArray arrayWithCapacity:[_entries count]];
  NSSet *cut = [[GWCutSet sharedCutSet] paths];
  for (GWItem *item in _entries) {
    if ([_policy showsItem:item folderHiddenNames:_folderHiddenNames]) {
      item.cut = [cut containsObject:item.path];
      [shown addObject:item];
    }
  }
  return shown;
}

- (void)installItems:(NSArray *)sorted
{
  NSMutableDictionary *index = [NSMutableDictionary dictionaryWithCapacity:[sorted count]];
  NSMutableDictionary *names = [NSMutableDictionary dictionaryWithCapacity:[sorted count]];
  [sorted enumerateObjectsUsingBlock:^(GWItem *item, NSUInteger position, BOOL *stop) {
    [index setObject:@(position) forKey:item.identity];
    [names setObject:item forKey:item.name];
  }];
  _items = [sorted copy];
  _indexByIdentity = index;
  _itemsByName = names;
}

/* Reads the folder on the main thread.  Hints waiting for a listing in
 * flight are names the source said changed; they count as changed even if
 * nothing visible differs. */
- (void)listNow
{
  if (_vanished) {
    return;
  }
  /* (T-036) A listing read now makes one still in flight stale. */
  _generation++;
  NSDate *started = [NSDate date];
  NSArray *read = [self readFolder];
  if (read == nil) {
    return;
  }
  _writable = [[read objectAtIndex:2] boolValue];
  _takesItems = [[read objectAtIndex:3] boolValue];
  [self applyEntries:[read objectAtIndex:0] hiddenNames:[read objectAtIndex:1] listedAt:started];
}

/* ReadFolder on the main thread, or nil when the folder's volume does not
 * answer: then the model waits for it rather than the application. */
- (NSArray *)readFolder
{
  NSString *path = _path;
  NSArray *read = nil;
  if (![GWStallGuard
          performWork:^id {
            return ReadFolder(path);
          }
              forPath:path
               result:&read
                 late:nil]) {
    [self awaitVolume];
    return nil;
  }
  return read;
}

- (void)awaitVolume
{
  if (_awaitingVolume) {
    return;
  }
  _awaitingVolume = YES;
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(volumeRecovered:)
                                               name:GWStallGuardVolumeDidRecoverNotification
                                             object:nil];
}

/* The volume answers again: what was missed is listed off the main thread,
 * as a watcher's report would be, and the watch starts. */
- (void)volumeRecovered:(NSNotification *)note
{
  if (!_awaitingVolume || [GWStallGuard isStalledAtPath:_path]) {
    return;
  }
  _awaitingVolume = NO;
  [[NSNotificationCenter defaultCenter] removeObserver:self
                                                  name:GWStallGuardVolumeDidRecoverNotification
                                                object:nil];
  if ([[self liveObservers] count] > 0) {
    [self startWatching];
  }
  [self sourceReported:nil];
}

/* entries is NSNull when the folder could not be read. */
- (void)applyEntries:(id)entries hiddenNames:(NSSet *)hiddenNames listedAt:(NSDate *)listedAt
{
  NSSet *hints = [_hintsInFlight copy];
  _hintsInFlight = nil;
  if (entries == [NSNull null]) {
    [self folderUnreadable];
    return;
  }
  _folderHiddenNames = hiddenNames;
  _entries = entries;
  [self publishDifferenceWithHints:hints];
  _listedAt = listedAt;
}

#pragma mark - Diff

- (void)publishDifferenceWithHints:(NSSet *)hints
{
  NSMutableArray *next = [NSMutableArray array];
  NSMutableArray *inserted = [NSMutableArray array];
  NSMutableArray *changed = [NSMutableArray array];
  NSMutableDictionary *nextIdentityByName = [NSMutableDictionary dictionary];

  for (GWItem *fresh in [self shownEntries]) {
    GWItem *old = [_itemsByName objectForKey:fresh.name];
    [nextIdentityByName setObject:fresh.identity forKey:fresh.name];
    if (old == nil || ![old.identity isEqual:fresh.identity]) {
      [inserted addObject:fresh];
      [next addObject:fresh];
    }
    else if ([hints containsObject:fresh.name] || [old isStaleComparedTo:fresh]) {
      [old copyModelDecorationTo:fresh];
      [changed addObject:fresh];
      [next addObject:fresh];
    }
    else {
      [next addObject:old];
    }
  }

  NSMutableDictionary *removedByIdentity = [NSMutableDictionary dictionary];
  for (GWItem *old in _items) {
    if (![[nextIdentityByName objectForKey:old.name] isEqual:old.identity]) {
      [removedByIdentity setObject:old forKey:old.identity];
    }
  }

  /* The same identity under another name is a rename, not two events,
   * unless the entry was written after the last listing saw the old one:
   * then the old file went and the system gave its inode number to a new
   * one, which must not inherit its selection, place or decoration. */
  NSMutableDictionary *renamed = [NSMutableDictionary dictionary];
  NSMutableArray *replaced = [NSMutableArray array];
  for (GWItem *item in [inserted copy]) {
    GWItem *before = [removedByIdentity objectForKey:item.identity];
    if (before != nil && _listedAt != nil && [item wasModifiedAfter:_listedAt]) {
      [replaced addObject:before];
      [removedByIdentity removeObjectForKey:before.identity];
    }
    else if (before != nil) {
      [before copyModelDecorationTo:item];
      [renamed setObject:item forKey:before.identity];
      [removedByIdentity removeObjectForKey:before.identity];
      [inserted removeObject:item];
    }
  }

  if ([replaced count] > 0) {
    [self publishRemovalOf:replaced];
  }

  NSArray *sorted = GWSortedItems(next, _sortKey, _ascending);
  GWFolderChange *change = [[GWFolderChange alloc] initWithInserted:inserted
                                                            removed:[removedByIdentity allValues]
                                                            changed:changed
                                                            renamed:renamed
                                                       orderChanged:[self order:sorted
                                                                        differsFromCurrent:_items]];
  if ([change isEmpty]) {
    return;
  }
  [self installItems:sorted];
  [self publish:change];
}

/* The old items of reused inode numbers go in a change of their own: the
 * observers key their selection by identity, so in one change with the new
 * items the identity would never be seen to go. */
- (void)publishRemovalOf:(NSArray *)gone
{
  NSMutableArray *kept = [NSMutableArray arrayWithArray:_items];
  [kept removeObjectsInArray:gone];
  [self installItems:kept];
  [self publish:[[GWFolderChange alloc] initWithInserted:@[]
                                                 removed:gone
                                                 changed:@[]
                                                 renamed:@{}
                                            orderChanged:NO]];
}

/* Whether the items both lists share are in another relative order. */
- (BOOL)order:(NSArray *)next differsFromCurrent:(NSArray *)current
{
  NSMutableArray *before = [NSMutableArray array];
  NSMutableArray *after = [NSMutableArray array];
  NSMutableSet *nextIdentities = [NSMutableSet setWithCapacity:[next count]];
  for (GWItem *item in next) {
    [nextIdentities addObject:item.identity];
  }
  for (GWItem *item in current) {
    if ([nextIdentities containsObject:item.identity]) {
      [before addObject:item.identity];
    }
  }
  NSSet *kept = [NSSet setWithArray:before];
  for (GWItem *item in next) {
    if ([kept containsObject:item.identity]) {
      [after addObject:item.identity];
    }
  }
  return ![before isEqualToArray:after];
}

- (void)publish:(GWFolderChange *)change
{
  /* Every observer hears the batch before any of them reacts to it by
   * changing its selection, because they are all told in this one loop. */
  for (id<GWFolderModelObserver> observer in [self liveObservers]) {
    [observer folderModel:self didChange:change];
  }
}

#pragma mark - Folder gone or moved

- (void)folderUnreadable
{
  NSString *now = [self pathOfOpenFolder];
  if (now != nil && [self isMoveTarget:now]) {
    [self followFolderTo:now];
  }
  else {
    [self vanish];
  }
}

/* Where the folder is now: from the descriptor opened while watching, only
 * where the system can name a descriptor's path; on a volume, where no
 * descriptor is held, by its identity among its former neighbours.  A
 * folder not found counts as gone. */
- (NSString *)pathOfOpenFolder
{
  if (_folderDescriptor < 0) {
    return [self pathOfRenamedFolder];
  }
#if defined(__linux__)
  char buffer[4096];
  NSString *link = [NSString stringWithFormat:@"/proc/self/fd/%d", _folderDescriptor];
  ssize_t length = readlink([link fileSystemRepresentation], buffer, sizeof(buffer) - 1);
  if (length <= 0) {
    return nil;
  }
  buffer[length] = '\0';
  NSString *path = [NSString stringWithUTF8String:buffer];
  return [path hasSuffix:@" (deleted)"] ? nil : path;
#else
  return nil;
#endif
}

- (NSString *)pathOfRenamedFolder
{
  if (_inode == 0) {
    return nil;
  }
  NSString *parent = [[_path stringByDeletingLastPathComponent] stringByResolvingSymlinksInPath];
  DIR *directory = opendir([parent fileSystemRepresentation]);
  if (directory == NULL) {
    return nil;
  }
  NSString *found = nil;
  struct dirent *entry;
  while (found == nil && (entry = readdir(directory)) != NULL) {
    struct stat info;
    if (entry->d_ino == _inode &&
        fstatat(dirfd(directory), entry->d_name, &info, AT_SYMLINK_NOFOLLOW) == 0 &&
        info.st_dev == _device && S_ISDIR(info.st_mode)) {
      found = [parent
          stringByAppendingPathComponent:[[NSFileManager defaultManager]
                                             stringWithFileSystemRepresentation:entry->d_name
                                                                         length:strlen(
                                                                                    entry
                                                                                        ->d_name)]];
    }
  }
  closedir(directory);
  return found;
}

- (BOOL)isMoveTarget:(NSString *)now
{
  NSString *parent = [[_path stringByDeletingLastPathComponent] stringByResolvingSymlinksInPath];
  NSString *resolvedOld = [parent stringByAppendingPathComponent:[_path lastPathComponent]];
  return ![now isEqualToString:resolvedOld];
}

- (void)followFolderTo:(NSString *)newPath
{
  NSString *oldPath = _path;
  BOOL watching = _watchToken != nil;
  [self stopWatching];
  [LiveModels removeObjectForKey:oldPath];
  _path = [newPath copy];
  if (RegisteredModel(_path) == nil) {
    Register(self, _path);
  }
  /* Items carry their folder's path, so they are made again. */
  [self loadSilently];
  if (watching) {
    [self startWatching];
  }
  for (id<GWFolderModelObserver> observer in [self liveObservers]) {
    if ([observer respondsToSelector:@selector(folderModel:didMoveFromPath:)]) {
      [observer folderModel:self didMoveFromPath:oldPath];
    }
  }
  /* A rename further up raises no event on the folders below it: they are
   * told to look where they went (S-CORE-043). */
  NSString *below = [oldPath stringByAppendingString:@"/"];
  for (GWFolderModel *model in AllLiveModels()) {
    if ([model.path hasPrefix:below]) {
      [model folderUnreadable];
    }
  }
}

- (void)vanish
{
  _vanished = YES;
  [self stopWatching];
  [LiveModels removeObjectForKey:_path];
  for (id<GWFolderModelObserver> observer in [self liveObservers]) {
    if ([observer respondsToSelector:@selector(folderModelDidVanish:)]) {
      [observer folderModelDidVanish:self];
    }
  }
}

#pragma mark - Order, policy, lookup

- (void)setSortKey:(GWSortKey)sortKey
{
  if (sortKey != _sortKey) {
    _sortKey = sortKey;
    [self publishDifferenceWithHints:nil];
  }
}

- (void)setAscending:(BOOL)ascending
{
  if (ascending != _ascending) {
    _ascending = ascending;
    [self publishDifferenceWithHints:nil];
  }
}

- (void)applyHiddenPolicy:(GWHiddenPolicy *)policy
{
  _policy = policy;
  [self publishDifferenceWithHints:nil];
}

- (NSUInteger)indexOfItemWithIdentity:(GWItemIdentity *)identity
{
  NSNumber *index = [_indexByIdentity objectForKey:identity];
  return index != nil ? [index unsignedIntegerValue] : NSNotFound;
}

- (GWItem *)itemWithIdentity:(GWItemIdentity *)identity
{
  NSUInteger index = [self indexOfItemWithIdentity:identity];
  return index != NSNotFound ? [_items objectAtIndex:index] : nil;
}

- (GWItem *)itemNamed:(NSString *)name
{
  return [_itemsByName objectForKey:name];
}

#pragma mark - Cut state and expected positions

- (void)cutStateChangedForPaths:(NSSet *)paths
{
  NSSet *cut = [[GWCutSet sharedCutSet] paths];
  NSMutableArray *changed = [NSMutableArray array];
  for (NSString *path in paths) {
    if (![[path stringByDeletingLastPathComponent] isEqualToString:_path]) {
      continue;
    }
    GWItem *item = [_itemsByName objectForKey:[path lastPathComponent]];
    if (item != nil) {
      item.cut = [cut containsObject:path];
      [changed addObject:item];
    }
  }
  if ([changed count] > 0) {
    [self publish:[[GWFolderChange alloc] initWithInserted:nil
                                                   removed:nil
                                                   changed:changed
                                                   renamed:nil
                                              orderChanged:NO]];
  }
}

- (void)expectItemsAtPositions:(NSDictionary *)positions
{
  [_expectedPositions addEntriesFromDictionary:positions];
}

- (NSValue *)takeExpectedPositionForName:(NSString *)name
{
  NSValue *position = [_expectedPositions objectForKey:name];
  [_expectedPositions removeObjectForKey:name];
  return position;
}

@end
