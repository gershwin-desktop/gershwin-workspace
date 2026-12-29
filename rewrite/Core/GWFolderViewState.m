/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWFolderViewState.h"
#import "GSFileMetadata.h"
#import "GWAlias.h"
#import "GWAskWithin.h"
#import "GWDSStore.h"
#import "GWExtendedAttributes.h"
#import "GWFolderModel.h"
#import "GWHiddenPolicy.h"
#import "GWItemInfo.h"
#import "GWSettings.h"
#import "GWSort.h"
#import "GWStallGuard.h"

#include <dirent.h>
#include <limits.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/param.h>
#include <sys/stat.h>
#if defined(__linux__)
#include <sys/vfs.h>
#endif
#if defined(__NetBSD__)
/* NetBSD replaced statfs with statvfs, which has the same f_mntonname,
 * f_mntfromname and f_fstypename. */
#include <sys/statvfs.h>
#define statfs statvfs
#endif
#include <unistd.h>

NSString *const GWViewRecordWindow = @"bwsp";
NSString *const GWViewRecordIcons = @"icvp";
NSString *const GWViewRecordList = @"lsvp";
static NSString *const ViewStyleCode = @"vstl";
static NSString *const LegacyWindowCode = @"fwi0";
static NSString *const StoreName = @".DS_Store";
static NSString *const LegacySettingsName = @".gwdir";
static NSString *const BackgroundAliasKey = @"backgroundImageAlias";
static NSString *const NoNetworkStoresKey = @"DSDontWriteNetworkStores";

/* The view style codes of vstl and the names the app uses. */
static NSDictionary *ViewStyleNames(void)
{
  return @{ @"icnv" : @"icon", @"Nlsv" : @"list", @"clmv" : @"column", @"Flwv" : @"flow" };
}

/* The full key sets Finder writes, since Finder ignores a record that
 * lacks a key it needs (S-VIEW-328). */
static NSDictionary *DefaultRecord(NSString *code)
{
  if ([code isEqualToString:GWViewRecordWindow]) {
    return @{
      @"ShowPathbar" : @NO,
      @"ShowSidebar" : @YES,
      @"ShowStatusBar" : @NO,
      @"ShowToolbar" : @YES,
      @"SidebarWidth" : @192
    };
  }
  if ([code isEqualToString:GWViewRecordIcons]) {
    return @{
      @"arrangeBy" : @"none",
      @"backgroundColorBlue" : @1.0,
      @"backgroundColorGreen" : @1.0,
      @"backgroundColorRed" : @1.0,
      @"backgroundType" : @0,
      @"gridOffsetX" : @0.0,
      @"gridOffsetY" : @0.0,
      @"gridSpacing" : @54.0,
      @"iconSize" : @64.0,
      @"labelOnBottom" : @YES,
      @"showIconPreview" : @YES,
      @"showItemInfo" : @NO,
      @"textSize" : @12.0,
      @"viewOptionsVersion" : @0
    };
  }
  NSDictionary * (^column)(int, int, BOOL, BOOL) = ^(int index, int width, BOOL visible, BOOL up) {
    return
        @{@"index" : @(index),
          @"width" : @(width),
          @"visible" : @(visible),
          @"ascending" : @(up)};
  };
  return @{
    @"calculateAllSizes" : @NO,
    @"columns" : @{
      @"name" : column(0, 300, YES, YES),
      @"dateModified" : column(1, 181, YES, NO),
      @"dateCreated" : column(2, 181, NO, NO),
      @"size" : column(3, 97, YES, NO),
      @"kind" : column(4, 115, YES, YES),
      @"label" : column(5, 100, NO, YES),
      @"version" : column(6, 75, NO, YES),
      @"comments" : column(7, 300, NO, YES),
      @"dateLastOpened" : column(8, 200, NO, NO)
    },
    @"iconSize" : @16.0,
    @"showIconPreview" : @YES,
    @"sortColumn" : @"name",
    @"textSize" : @12.0,
    @"useRelativeDates" : @YES,
    @"viewOptionsVersion" : @0
  };
}

static NSArray *RecordCodes(void)
{
  return @[ GWViewRecordWindow, GWViewRecordIcons, GWViewRecordList ];
}

static BOOL DirectoryIsWritable(NSString *path)
{
  return access([path fileSystemRepresentation], W_OK | X_OK) == 0;
}

GWPositionReadCounts GWPositionReads;

/* The stored icon positions of one folder, by name (S-VIEW-031): read once,
 * when first asked or ahead of that on a worker thread, never when the state
 * is made.  It is a dictionary, so whoever is handed the positions and never
 * looks at them (a view kept arranged, a list) reads nothing at all.
 *
 * The positions the stores hold are read ahead.  The ones the entries carry
 * themselves are added when the dictionary is first asked: the folder's
 * listing has read every entry's information by then and knows the few
 * that carry one, so the folder is not read through a second time
 * (S-VIEW-420); only where no listing can tell is every entry asked. */
@interface GWStoredPositions : NSDictionary
/* shownPath is the folder as the window names it, where that differs from
 * path with its links resolved. */
- (instancetype)initWithFolder:(NSString *)path shownPath:(NSString *)shownPath;
/* Starts the read on a worker thread; asking then waits for that read. */
- (void)readAhead;
@end

@implementation NSDictionary (GWStoredPositions)

- (NSUInteger)countInStores
{
  return [self count];
}

@end

@implementation GWStoredPositions {
  NSString *_path;
  NSString *_shownPath;
  NSCondition *_condition;
  NSDictionary *_stores; /* what the stores hold, read ahead */
  NSDictionary *_read;   /* with what the entries carry themselves */
  BOOL _reading;
}

- (instancetype)initWithFolder:(NSString *)path shownPath:(NSString *)shownPath
{
  self = [super init];
  if (self != nil) {
    _path = [path copy];
    _shownPath = [shownPath copy];
    _condition = [[NSCondition alloc] init];
  }
  return self;
}

/* The abstract class sends this from -init; the positions are not objects
 * handed in but read later. */
- (instancetype)initWithObjects:(const id[])objects
                        forKeys:(const id<NSCopying>[])keys
                          count:(NSUInteger)count
{
  return self;
}

/* The position the entry itself carries: its information attribute, or the
 * "._" sidecar where the listing saw one. */
static BOOL OwnLocation(const char *path, const char *attribute, BOOL sidecar, NSPoint *point)
{
  unsigned char info[32];
  ssize_t got = GWXattrGet(path, attribute, info, sizeof(info));
  if (got >= (ssize_t)sizeof(info)) {
    return GWFinderInfoLocation(
        [NSData dataWithBytesNoCopy:info length:sizeof(info) freeWhenDone:NO], point);
  }
  if (sidecar || (got < 0 && errno == ERANGE)) {
    NSString *file =
        [[NSFileManager defaultManager] stringWithFileSystemRepresentation:path
                                                                    length:strlen(path)];
    return GWFinderInfoLocation(GWReadFinderInfo(file), point);
  }
  return NO;
}

/* The positions of the folder store and, below it, the per-volume cache
 * (S-VIEW-031).  The stores are walked by their own entries, and an entry
 * whose name is no child is a ghost (S-VIEW-034). */
static NSMutableDictionary *ReadStorePositions(NSString *folder)
{
  NSMutableDictionary *positions = [NSMutableDictionary dictionary];
  GWDSStore *store = [GWDSStore storeAtPath:[folder stringByAppendingPathComponent:StoreName]];
  GWDSStore *cache = [GWDSStore storeAtPath:[GWFolderViewState cacheFileForPath:folder]];
  NSString *prefix = [folder hasSuffix:@"/"] ? folder : [folder stringByAppendingString:@"/"];
  NSPoint point;
  for (NSString *key in [cache names]) {
    /* The cache serves the whole volume; its keys are full paths. */
    if ([key hasPrefix:prefix] && [cache getIconLocation:&point forName:key]) {
      NSString *name = [key substringFromIndex:[prefix length]];
      if ([name length] > 0 && [name rangeOfString:@"/"].location == NSNotFound) {
        [positions setObject:[NSValue valueWithPoint:point] forKey:name];
      }
    }
  }
  for (NSString *name in [store names]) {
    if ([store getIconLocation:&point forName:name]) {
      [positions setObject:[NSValue valueWithPoint:point] forKey:name];
    }
  }
  for (NSString *name in [positions allKeys]) {
    struct stat st;
    if (lstat([[prefix stringByAppendingString:name] fileSystemRepresentation], &st) != 0) {
      [positions removeObjectForKey:name];
    }
  }
  return positions;
}

/* Puts the positions the entries carry themselves over those of the stores:
 * the file's own position comes first (S-VIEW-031).  carriers are the names
 * a listing found to carry one; without them one pass over the folder's
 * entries asks each, with no object made for an entry that has none. */
static void AddOwnPositions(NSMutableDictionary *positions, NSString *folder, NSArray *carriers)
{
  NSString *prefix = [folder hasSuffix:@"/"] ? folder : [folder stringByAppendingString:@"/"];
  NSPoint point;
  const char *attribute = [GSXATTR_FINDERINFO UTF8String];
  if (carriers != nil) {
    for (NSString *name in carriers) {
      const char *file = [[prefix stringByAppendingString:name] fileSystemRepresentation];
      if (OwnLocation(file, attribute, YES, &point)) {
        [positions setObject:[NSValue valueWithPoint:point] forKey:name];
      }
    }
    return;
  }
  char path[PATH_MAX];
  const char *base = [prefix fileSystemRepresentation];
  size_t length = strlen(base);
  DIR *directory = length < sizeof(path) ? opendir(base) : NULL;
  if (directory == NULL) {
    return;
  }
  memcpy(path, base, length);
  GWPositionReads.scans++;
  BOOL asker = [NSThread isMainThread];
  NSFileManager *manager = [NSFileManager defaultManager];
  NSMutableArray *sidecars = nil;
  struct dirent *entry;
  while ((entry = readdir(directory)) != NULL) {
    const char *raw = entry->d_name;
    size_t rawLength = strlen(raw);
    if (strcmp(raw, ".") == 0 || strcmp(raw, "..") == 0 || length + rawLength >= sizeof(path)) {
      continue;
    }
    GWPositionReads.entries++;
    GWPositionReads.waited += asker ? 1 : 0;
    if (rawLength > 2 && raw[0] == '.' && raw[1] == '_') {
      sidecars = sidecars ?: [NSMutableArray array];
      [sidecars addObject:[manager stringWithFileSystemRepresentation:raw + 2
                                                               length:rawLength - 2]];
    }
    memcpy(path + length, raw, rawLength + 1);
    if (OwnLocation(path, attribute, NO, &point)) {
      NSString *name = [manager stringWithFileSystemRepresentation:raw length:rawLength];
      if (name != nil) {
        [positions setObject:[NSValue valueWithPoint:point] forKey:name];
      }
    }
  }
  closedir(directory);
  /* An entry with a sidecar may carry its position there. */
  for (NSString *name in sidecars) {
    const char *file = [[prefix stringByAppendingString:name] fileSystemRepresentation];
    struct stat st;
    if (lstat(file, &st) == 0 && OwnLocation(file, attribute, YES, &point)) {
      [positions setObject:[NSValue valueWithPoint:point] forKey:name];
    }
  }
}

- (void)readAhead
{
  [_condition lock];
  BOOL start = _read == nil && _stores == nil && !_reading;
  _reading = _reading || start;
  [_condition unlock];
  if (!start) {
    return;
  }
  /* A folder whose listing will not read every entry's information (dot
   * files are shown, so nothing is tested) is read through here, ahead. */
  BOOL whole = ![[GWSettings sharedSettings] hideDotFiles];
  GWDetach(
      ^{
        NSMutableDictionary *read = ReadStorePositions(self->_path);
        if (whole) {
          AddOwnPositions(read, self->_path, nil);
        }
        [self->_condition lock];
        if (whole) {
          self->_read = read;
        }
        else {
          self->_stores = read;
        }
        self->_reading = NO;
        [self->_condition broadcast];
        [self->_condition unlock];
      },
      nil);
}

/* The positions, read now unless a read is under way, which is waited for:
 * it reads one local folder and was started when the state was made. */
- (NSDictionary *)read
{
  [_condition lock];
  while (_reading) {
    [_condition wait];
  }
  if (_read == nil) {
    NSMutableDictionary *positions =
        _stores != nil ? [_stores mutableCopy] : ReadStorePositions(_path);
    NSArray *carriers = [GWFolderModel namesWithOwnPositionInFolder:_shownPath ?: _path];
    if (carriers == nil && _shownPath != nil) {
      carriers = [GWFolderModel namesWithOwnPositionInFolder:_path];
    }
    AddOwnPositions(positions, _path, carriers);
    _read = positions;
    _stores = nil;
  }
  NSDictionary *read = _read;
  [_condition unlock];
  return read;
}

/* How many positions the stores hold, without asking any entry: what a
 * view goes by while the folder's listing is still being read. */
- (NSUInteger)countInStores
{
  [_condition lock];
  while (_reading) {
    [_condition wait];
  }
  if (_read == nil && _stores == nil) {
    _stores = ReadStorePositions(_path);
  }
  NSUInteger count = [_read ?: _stores count];
  [_condition unlock];
  return count;
}

- (NSUInteger)count
{
  return [[self read] count];
}

- (id)objectForKey:(id)key
{
  return [[self read] objectForKey:key];
}

- (NSEnumerator *)keyEnumerator
{
  return [[self read] keyEnumerator];
}

/* It never changes, so a copy is the object itself, still unread. */
- (id)copyWithZone:(NSZone *)zone
{
  return self;
}

@end

@implementation GWFolderViewState {
  NSUserDefaults *_defaults;
  /* Per record code: the values as read (defaults below them) and the keys
   * this object changed. */
  NSMutableDictionary *_values;
  NSMutableDictionary *_changedKeys;
  /* Per record code: the keys a store held, so a default can tell itself
   * from a stored value. */
  NSMutableDictionary *_storedKeys;
  BOOL _hadViewStyle;
  /* The view type the folder's style names, nil for one the views cannot
   * show; it counts only while the style is kept (-storedViewStyle). */
  NSString *_styleViewType;
  BOOL _viewStyleChanged;
  /* "Always open in" was unticked: the style goes from the record. */
  BOOL _dropViewStyle;
  /* The positions as stored, unread until asked for, and the positions set
   * over them, nil while none were. */
  GWStoredPositions *_storedPositions;
  NSMutableDictionary *_positions;
  BOOL _positionsChanged;
  /* Names whose position changed since the last save (S-VIEW-035 a). */
  NSMutableSet *_movedNames;
  NSMutableDictionary *_remainder;
  BOOL _remainderChanged;
  /* What the records alone found, and whether the view type came from the
   * remainder, for -adoptSpatial:. */
  BOOL _recordsHadState;
  BOOL _viewTypeFromRemainder;
  BOOL _haveFrame;
  BOOL _haveWindowRecord;
  NSRect _frame;
  BOOL _haveLegacyRect;
  NSRect _legacyRect;
}

@synthesize viewType = _viewType;

+ (NSDictionary *)defaultRecordForCode:(NSString *)code
{
  return DefaultRecord(code);
}

+ (NSString *)defaultsKeyForPath:(NSString *)path spatial:(BOOL)spatial
{
  return [GWFolderViewState defaultsKeyForPath:path spatial:spatial uniqueNumber:0];
}

+ (NSString *)defaultsKeyForPath:(NSString *)path
                         spatial:(BOOL)spatial
                    uniqueNumber:(NSUInteger)number
{
  NSString *key = [(spatial ? @"spatial_viewer_at_" : @"viewer_at_") stringByAppendingString:path];
  /* The number comes last so the key still starts with the kind and the path. */
  return number == 0 ? key : [key stringByAppendingFormat:@"#%lu", (unsigned long)number];
}

+ (NSUInteger)uniqueNumberAvoiding:(NSArray *)used
{
  NSUInteger number = 0;
  while ([used containsObject:@(number)]) {
    number++;
  }
  return number;
}

/* The mount point of the volume holding path: the highest ancestor on the same device.  The
 * device number itself is only used to find it, never kept. */
static NSString *MountPointOfPath(NSString *path)
{
  struct stat st;
  if (stat([path fileSystemRepresentation], &st) != 0) {
    return @"";
  }
  dev_t device = st.st_dev;
  NSString *mount = path;
  while (![mount isEqualToString:@"/"]) {
    NSString *parent = [mount stringByDeletingLastPathComponent];
    if (stat([parent fileSystemRepresentation], &st) != 0 || st.st_dev != device) {
      break;
    }
    mount = parent;
  }
  return mount;
}

/* The file system type as the platform reports it: a number on Linux, a name on the BSDs. */
static NSString *FileSystemTypeOfPath(NSString *path)
{
  struct statfs fs;
  if (statfs([path fileSystemRepresentation], &fs) != 0) {
    return @"";
  }
#if defined(__linux__)
  return [NSString stringWithFormat:@"%lx", (unsigned long)fs.f_type];
#else
  return [NSString stringWithUTF8String:fs.f_fstypename];
#endif
}

+ (NSString *)cacheFileForVolumeAtMountPoint:(NSString *)mountPoint fileSystemType:(NSString *)type
{
  /* 64 bit FNV-1a, since the hash of a string is not stable between runs. */
  unsigned long long hash = 14695981039346656037ULL;
  const char *bytes = [[NSString stringWithFormat:@"%@\n%@", mountPoint, type] UTF8String];
  for (; *bytes != 0; bytes++) {
    hash = (hash ^ (unsigned char)*bytes) * 1099511628211ULL;
  }
  NSString *caches =
      [NSHomeDirectory() stringByAppendingPathComponent:@"Library/Caches/com.apple.finder"];
  return [caches
      stringByAppendingPathComponent:[NSString stringWithFormat:@"%llx%@", hash, StoreName]];
}

+ (NSString *)cacheFileForPath:(NSString *)path
{
  /* The device number changes whenever a removable medium is inserted again, so the volume is
   * named by where it is mounted and what it holds (Q-C-0165). */
  return [self cacheFileForVolumeAtMountPoint:MountPointOfPath(path)
                               fileSystemType:FileSystemTypeOfPath(path)];
}

/* A volume root and the home folder have no parent record and keep their
 * own as "." in their own store (S-VIEW-325). */
- (BOOL)keepsOwnRecord
{
  NSString *home = [[NSHomeDirectory() stringByStandardizingPath] stringByResolvingSymlinksInPath];
  return [_path isEqualToString:@"/"] || [_path isEqualToString:home];
}

- (NSString *)recordStoreDirectory
{
  return [self keepsOwnRecord] ? _path : [_path stringByDeletingLastPathComponent];
}

- (NSString *)recordName
{
  return [self keepsOwnRecord] ? @"." : [_path lastPathComponent];
}

- (instancetype)initWithFolder:(NSString *)path
                       spatial:(BOOL)spatial
                      defaults:(NSUserDefaults *)defaults
{
  return [self initWithFolder:path spatial:spatial uniqueNumber:0 defaults:defaults];
}

- (instancetype)initWithFolder:(NSString *)path
                       spatial:(BOOL)spatial
                  uniqueNumber:(NSUInteger)number
                      defaults:(NSUserDefaults *)defaults
{
  if (![GWStallGuard mayStallAtPath:path]) {
    return [self initReadingFolder:path spatial:spatial uniqueNumber:number defaults:defaults];
  }
  /* Reading resolves the path and reads the folder's stores, which waits
   * for a share that does not answer.  The state is read whole on the
   * guard's thread, where nothing else sees it until it is done. */
  GWFolderViewState *read = nil;
  NSUserDefaults *chosen = defaults;
  if ([GWStallGuard
          performWork:^id {
            return [[GWFolderViewState alloc] initReadingFolder:path
                                                        spatial:spatial
                                                   uniqueNumber:number
                                                       defaults:chosen];
          }
              forPath:path
               result:&read
                 late:nil] &&
      read != nil) {
    return read;
  }
  self = [self initFolder:[path stringByStandardizingPath]
                  spatial:spatial
             uniqueNumber:number
                 defaults:defaults];
  if (self != nil) {
    _folderUnread = YES;
    [self readRemainder];
  }
  return self;
}

/* The defaults alone, before anything is read. */
- (instancetype)initFolder:(NSString *)path
                   spatial:(BOOL)spatial
              uniqueNumber:(NSUInteger)number
                  defaults:(NSUserDefaults *)defaults
{
  self = [super init];
  if (self == nil) {
    return nil;
  }
  _uniqueNumber = number;
  _path = [path copy];
  _spatial = spatial;
  _defaults = defaults ?: [NSUserDefaults standardUserDefaults];
  _values = [NSMutableDictionary dictionary];
  _changedKeys = [NSMutableDictionary dictionary];
  _storedKeys = [NSMutableDictionary dictionary];
  for (NSString *code in RecordCodes()) {
    [_values setObject:[DefaultRecord(code) mutableCopy] forKey:code];
    [_changedKeys setObject:[NSMutableSet set] forKey:code];
    [_storedKeys setObject:[NSMutableSet set] forKey:code];
  }
  return self;
}

- (instancetype)initReadingFolder:(NSString *)path
                          spatial:(BOOL)spatial
                     uniqueNumber:(NSUInteger)number
                         defaults:(NSUserDefaults *)defaults
{
  NSString *shownPath = [path stringByStandardizingPath];
  self = [self initFolder:[shownPath stringByResolvingSymlinksInPath]
                  spatial:spatial
             uniqueNumber:number
                 defaults:defaults];
  if (self == nil) {
    return nil;
  }
  [self readRecords];
  _storedPositions = [[GWStoredPositions alloc]
      initWithFolder:_path
           shownPath:[shownPath isEqualToString:_path] ? nil : shownPath];
  _recordsHadState = _hasStoredState;
  [self readRemainder];
  [self migrateLegacySettings];
  /* A folder kept in an order that needs every entry's attributes: its
   * listing reads them on its worker (S-CORE-140). */
  for (NSString *order in @[
         [self option:@"sortColumn" ofRecord:GWViewRecordList] ?: @"",
         [self option:@"arrangeBy" ofRecord:GWViewRecordIcons] ?: @""
       ]) {
    if ([@[ @"dateModified", @"dateCreated", @"size", @"owner" ] containsObject:order]) {
      GWNoteAttributeOrderInFolder(shownPath);
      GWNoteAttributeOrderInFolder(_path);
    }
  }
  if ([GWStallGuard mayStallAtPath:_path]) {
    /* This is the stall guard's thread: the positions are read here, where
     * a share that does not answer holds nothing up. */
    (void)[_storedPositions count];
  }
  else if ([self showsFreeIcons]) {
    [_storedPositions readAhead];
  }
  return self;
}

#pragma mark - Reading

/* The values kept in the defaults under the key of this kind of window. */
- (void)readRemainder
{
  NSDictionary *remainder =
      [_defaults dictionaryForKey:[GWFolderViewState defaultsKeyForPath:_path
                                                                spatial:_spatial
                                                           uniqueNumber:_uniqueNumber]];
  _remainder = remainder != nil ? [remainder mutableCopy] : [NSMutableDictionary dictionary];
  _hasStoredState = _recordsHadState || remainder != nil;
  _viewTypeFromRemainder = _viewType == nil && [_remainder objectForKey:@"viewtype"] != nil;
  if (_viewTypeFromRemainder) {
    _viewType = [[_remainder objectForKey:@"viewtype"] copy];
  }
}

- (void)adoptSpatial:(BOOL)spatial
{
  if (spatial == _spatial) {
    return;
  }
  _spatial = spatial;
  if (_viewTypeFromRemainder) {
    _viewType = nil;
  }
  [self readRemainder];
}

/* Takes the folder records found in store under name; answers whether
 * there were any. */
- (BOOL)takeRecordsFromStore:(GWDSStore *)store name:(NSString *)name
{
  BOOL found = NO;
  for (NSString *code in RecordCodes()) {
    NSDictionary *stored = [store plistForName:name code:code];
    if (stored != nil) {
      [[_values objectForKey:code] addEntriesFromDictionary:stored];
      [[_storedKeys objectForKey:code] addObjectsFromArray:[stored allKeys]];
      _haveWindowRecord = _haveWindowRecord || [code isEqualToString:GWViewRecordWindow];
      found = YES;
    }
  }
  NSString *style = [store typeCodeForName:name code:ViewStyleCode];
  if (style != nil) {
    _hadViewStyle = YES;
    /* A style the views cannot show stays stored and reads as none
     * (S-VIEW-018). */
    _viewType = [[ViewStyleNames() objectForKey:style] copy];
    _styleViewType = [_viewType copy];
    found = YES;
  }
  if ([self takeLegacyWindowFromStore:store name:name]) {
    found = YES;
  }
  return found;
}

/* fwi0: top, left, bottom, right as big-endian 16-bit words, then the view
 * style.  It fills only what the modern records left open (S-VIEW-327). */
- (BOOL)takeLegacyWindowFromStore:(GWDSStore *)store name:(NSString *)name
{
  NSData *blob = [[store recordForName:name code:LegacyWindowCode] blob];
  if ([blob length] < 12) {
    return NO;
  }
  const unsigned char *b = [blob bytes];
  int16_t top = (int16_t)((b[0] << 8) | b[1]);
  int16_t left = (int16_t)((b[2] << 8) | b[3]);
  int16_t bottom = (int16_t)((b[4] << 8) | b[5]);
  int16_t right = (int16_t)((b[6] << 8) | b[7]);
  if (right > left && bottom > top) {
    _legacyRect = NSMakeRect(left, top, right - left, bottom - top);
    _haveLegacyRect = YES;
  }
  if (_viewType == nil) {
    NSString *style = [[NSString alloc] initWithBytes:b + 8
                                               length:4
                                             encoding:NSASCIIStringEncoding];
    _viewType = [[ViewStyleNames() objectForKey:style] copy];
  }
  return YES;
}

- (void)readRecords
{
  NSString *name = [self recordName];
  GWDSStore *store = [GWDSStore
      storeAtPath:[[self recordStoreDirectory] stringByAppendingPathComponent:StoreName]];
  BOOL found = [self takeRecordsFromStore:store name:name];
  if (!found && ![self keepsOwnRecord]) {
    /* The parent rule: the parent's record wins, a "." of the folder's own
     * store is the fallback. */
    GWDSStore *own = [GWDSStore storeAtPath:[_path stringByAppendingPathComponent:StoreName]];
    found = [self takeRecordsFromStore:own name:@"."];
  }
  if (!found) {
    GWDSStore *cache = [GWDSStore storeAtPath:[GWFolderViewState cacheFileForPath:_path]];
    found = [self takeRecordsFromStore:cache name:_path];
  }
  _hasStoredState = found;
  NSString *bounds = [[_values objectForKey:GWViewRecordWindow] objectForKey:@"WindowBounds"];
  if ([bounds isKindOfClass:[NSString class]]) {
    NSRect frame = NSRectFromString(bounds);
    if (frame.size.width > 0 && frame.size.height > 0) {
      _frame = frame;
      _haveFrame = YES;
    }
  }
  if (!_haveFrame && !_haveLegacyRect) {
    /* The classic spatial channel, the folder's own Finder information,
     * has the layout of fwi0.  Its view code chooses no view: the old
     * application ignores it too (S-VIEW-325). */
    NSRect rect = [[GSFileMetadata metadataForFileAtPath:_path] windowBoundsForDirectory];
    if (rect.size.width > 0 && rect.size.height > 0) {
      _legacyRect = rect;
      _haveLegacyRect = YES;
    }
  }
}

/* The per-volume cache holds the positions of folders that cannot keep a
 * store, one shared file per volume, so its keys are full paths. */
- (NSString *)cacheKeyForName:(NSString *)name
{
  return [_path stringByAppendingPathComponent:name];
}

/* Whether a window of the folder is likely to lay icons out where they were
 * put: an icon view that no order arranges.  Only then are the positions
 * read ahead; any other window reads them when it first asks. */
- (BOOL)showsFreeIcons
{
  NSString *type = [self storedViewStyle] ?: _viewType;
  if (type != nil && ![type isEqualToString:@"icon"]) {
    return NO;
  }
  NSString *arrange = [[_values objectForKey:GWViewRecordIcons] objectForKey:@"arrangeBy"];
  return ![arrange isKindOfClass:[NSString class]] || [arrange length] == 0 ||
         [arrange isEqualToString:@"none"] || [arrange isEqualToString:@"grid"];
}

/* The positions for changing: the stored ones until others are set. */
- (NSMutableDictionary *)positions
{
  if (_positions == nil) {
    _positions =
        _storedPositions != nil ? [_storedPositions mutableCopy] : [NSMutableDictionary dictionary];
  }
  return _positions;
}

/* A settings file of old Workspace versions fills what the records left
 * open, once, and is deleted (S-VIEW-327). */
- (void)migrateLegacySettings
{
  NSString *legacyPath = [_path stringByAppendingPathComponent:LegacySettingsName];
  NSDictionary *legacy = [NSDictionary dictionaryWithContentsOfFile:legacyPath];
  if (legacy == nil) {
    return;
  }
  NSString *type = [[legacy objectForKey:@"viewtype"] description];
  if (_viewType == nil && type != nil) {
    NSDictionary *names = @{ @"Icon" : @"icon", @"List" : @"list", @"Browser" : @"column" };
    NSString *mapped = [names objectForKey:type];
    if (mapped != nil) {
      [self setViewType:mapped];
    }
  }
  id iconSize = [legacy objectForKey:@"iconsize"];
  if (iconSize != nil && !_hasStoredState) {
    [self setOption:@([iconSize doubleValue]) forKey:@"iconSize" ofRecord:GWViewRecordIcons];
  }
  [[NSFileManager defaultManager] removeItemAtPath:legacyPath error:NULL];
}

#pragma mark - Values

- (BOOL)getWindowFrame:(NSRect *)frame
{
  if (_haveFrame) {
    *frame = _frame;
  }
  return _haveFrame;
}

- (BOOL)getLegacyWindowRect:(NSRect *)rect
{
  if (_haveLegacyRect && !_haveFrame) {
    *rect = _legacyRect;
    return YES;
  }
  return NO;
}

- (void)setWindowFrame:(NSRect)frame
{
  if (_haveFrame && NSEqualRects(frame, _frame)) {
    return;
  }
  _frame = frame;
  _haveFrame = YES;
  /* NSStringFromRect writes another form, which other file managers do
   * not read (S-VIEW-329). */
  NSString *bounds = [NSString stringWithFormat:@"{{%g, %g}, {%g, %g}}", NSMinX(frame),
                                                NSMinY(frame), NSWidth(frame), NSHeight(frame)];
  [self setOption:bounds forKey:@"WindowBounds" ofRecord:GWViewRecordWindow];
}

- (void)noteKindChosen
{
  [[_values objectForKey:GWViewRecordWindow] setObject:@(!_spatial) forKey:@"ShowToolbar"];
  [[_changedKeys objectForKey:GWViewRecordWindow] addObject:@"ShowToolbar"];
}

- (NSInteger)storedShowToolbar
{
  if (!_haveWindowRecord) {
    return -1;
  }
  id value = [[_values objectForKey:GWViewRecordWindow] objectForKey:@"ShowToolbar"];
  return value != nil ? (NSInteger)[value boolValue] : -1;
}

- (CGFloat)sidebarWidth
{
  return [[self option:@"SidebarWidth" ofRecord:GWViewRecordWindow] doubleValue];
}

- (void)setSidebarWidth:(CGFloat)width
{
  [self setOption:@((int)width) forKey:@"SidebarWidth" ofRecord:GWViewRecordWindow];
}

- (void)setViewType:(NSString *)viewType
{
  if ([viewType isEqualToString:_viewType]) {
    return;
  }
  _viewType = [viewType copy];
  /* vstl is written only where the folder already had one (S-VIEW-328);
   * the choice itself is kept with the remainder. */
  _viewStyleChanged = _viewStyleChanged || (_hadViewStyle && !_dropViewStyle);
  if ([self alwaysOpensInViewType]) {
    _styleViewType = [_viewType copy];
  }
  [self setRemainderValue:viewType forKey:@"viewtype"];
}

- (BOOL)alwaysOpensInViewType
{
  return (_hadViewStyle || _viewStyleChanged) && !_dropViewStyle;
}

- (void)setAlwaysOpensInViewType:(BOOL)always
{
  if (always == [self alwaysOpensInViewType]) {
    return;
  }
  _dropViewStyle = !always;
  /* Unticking a style that was never written changes nothing on disk. */
  _viewStyleChanged = always || _hadViewStyle;
  _styleViewType = always ? [_viewType copy] : nil;
}

- (void)chooseViewType:(NSString *)type
{
  self.viewType = type;
  self.alwaysOpensInViewType = YES;
}

- (NSString *)storedViewStyle
{
  return [self alwaysOpensInViewType] ? _styleViewType : nil;
}

+ (NSString *)viewTypeForStoredStyle:(NSString *)style
                       shownViewType:(NSString *)shown
                  rememberedViewType:(NSString *)remembered
{
  return style ?: (shown ?: (remembered ?: [ViewStyleNames() objectForKey:@"icnv"]));
}

- (id)option:(NSString *)key ofRecord:(NSString *)code
{
  return [[_values objectForKey:code] objectForKey:key];
}

- (BOOL)hasStoredOption:(NSString *)key ofRecord:(NSString *)code
{
  return [[_storedKeys objectForKey:code] containsObject:key] ||
         [[_changedKeys objectForKey:code] containsObject:key];
}

- (double)iconSizeWithDefault:(double)appSize
{
  if (![self hasStoredOption:@"iconSize" ofRecord:GWViewRecordIcons]) {
    return appSize;
  }
  return MAX(16, [[self option:@"iconSize" ofRecord:GWViewRecordIcons] doubleValue]);
}

- (void)setOption:(id)value forKey:(NSString *)key ofRecord:(NSString *)code
{
  NSMutableDictionary *values = [_values objectForKey:code];
  if (values == nil || [[values objectForKey:key] isEqual:value]) {
    return;
  }
  if (value != nil) {
    [values setObject:value forKey:key];
  }
  else {
    [values removeObjectForKey:key];
  }
  [[_changedKeys objectForKey:code] addObject:key];
}

- (NSString *)backgroundPicture
{
  NSData *record = [self option:BackgroundAliasKey ofRecord:GWViewRecordIcons];
  if ([[self option:@"backgroundType" ofRecord:GWViewRecordIcons] integerValue] != 2 ||
      ![record isKindOfClass:[NSData class]]) {
    return nil;
  }
  /* By the path the record names, never by a search: the picture of
   * another system's folder is not here. */
  NSString *path = [[GWAlias aliasWithRecord:record] targetPath];
  return [[NSFileManager defaultManager] fileExistsAtPath:path] ? path : nil;
}

- (void)setBackgroundPicture:(NSString *)path
{
  GWAlias *alias = [path length] > 0 ? [GWAlias aliasForPath:path] : nil;
  [self setOption:@(alias != nil ? 2 : 0) forKey:@"backgroundType" ofRecord:GWViewRecordIcons];
  if (alias != nil) {
    [self setOption:[alias record] forKey:BackgroundAliasKey ofRecord:GWViewRecordIcons];
  }
}

- (BOOL)storeListSortColumn:(NSString *)column
                    columns:(NSDictionary *)columns
             whileSearching:(BOOL)searching
{
  if (searching) {
    return NO;
  }
  [self setOption:columns forKey:@"columns" ofRecord:GWViewRecordList];
  [self setOption:column forKey:@"sortColumn" ofRecord:GWViewRecordList];
  return YES;
}

- (NSDictionary *)iconPositions
{
  if (_positions == nil && _storedPositions != nil) {
    return _storedPositions;
  }
  return [[self positions] copy];
}

- (void)setIconPositions:(NSDictionary *)positions
{
  NSDictionary *before = [self positions];
  if ([positions isEqualToDictionary:before]) {
    return;
  }
  _movedNames = _movedNames ?: [NSMutableSet set];
  for (NSString *name in positions) {
    if (![[positions objectForKey:name] isEqual:[before objectForKey:name]]) {
      [_movedNames addObject:name];
    }
  }
  _positions = [positions mutableCopy];
  _positionsChanged = YES;
}

- (id)remainderValueForKey:(NSString *)key
{
  return [_remainder objectForKey:key];
}

- (void)setRemainderValue:(id)value forKey:(NSString *)key
{
  if ([[_remainder objectForKey:key] isEqual:value]) {
    return;
  }
  if (value != nil) {
    [_remainder setObject:value forKey:key];
  }
  else {
    [_remainder removeObjectForKey:key];
  }
  _remainderChanged = YES;
}

- (BOOL)recordsChanged
{
  for (NSString *code in RecordCodes()) {
    if ([[_changedKeys objectForKey:code] count] > 0) {
      return YES;
    }
  }
  return _viewStyleChanged;
}

- (BOOL)isDirty
{
  return [self recordsChanged] || _positionsChanged || _remainderChanged;
}

#pragma mark - Saving

/* Folds the changed records into store under name, over what it holds. */
- (void)applyRecordsToStore:(GWDSStore *)store name:(NSString *)name bars:(NSDictionary *)bars
{
  for (NSString *code in RecordCodes()) {
    NSSet *changed = [_changedKeys objectForKey:code];
    if ([changed count] == 0) {
      continue;
    }
    /* Defaults, then what is stored now, then ours (S-VIEW-328). */
    NSMutableDictionary *record = [DefaultRecord(code) mutableCopy];
    NSDictionary *stored = [store plistForName:name code:code];
    if (stored != nil) {
      [record addEntriesFromDictionary:stored];
    }
    NSDictionary *values = [_values objectForKey:code];
    for (NSString *key in changed) {
      id value = [values objectForKey:key];
      if (value != nil && ![[record objectForKey:key] isEqual:value]) {
        [record setObject:value forKey:key];
      }
    }
    if ([code isEqualToString:GWViewRecordWindow]) {
      if ([record objectForKey:@"WindowBounds"] == nil) {
        /* A window record without a known frame is not written. */
        continue;
      }
      [record addEntriesFromDictionary:bars];
      [record setObject:@(!_spatial) forKey:@"ShowToolbar"];
    }
    [store setPlist:record forName:name code:code];
  }
  if (_viewStyleChanged && _dropViewStyle) {
    [store removeRecordsForName:name codes:[NSSet setWithObject:ViewStyleCode]];
  }
  else if (_viewStyleChanged) {
    NSString *code = [[ViewStyleNames() allKeysForObject:_viewType] firstObject];
    if (code != nil) {
      [store setTypeCode:code forName:name code:ViewStyleCode];
    }
  }
}

+ (BOOL)writesStoresOnFileSystemType:(NSString *)type defaults:(NSUserDefaults *)defaults
{
  return ![(defaults ?: [NSUserDefaults standardUserDefaults]) boolForKey:NoNetworkStoresKey] ||
         !GWFileSystemTypeIsNetwork(type);
}

/* Whether a store may be written into directory: the type of its volume
 * is asked only when the user keeps stores off shares, as statfs is not
 * free there. */
- (BOOL)mayWriteStoreIn:(NSString *)directory
{
  if (!DirectoryIsWritable(directory)) {
    return NO;
  }
  return ![_defaults boolForKey:NoNetworkStoresKey] ||
         [GWFolderViewState writesStoresOnFileSystemType:GWFileSystemTypeAtPath(directory)
                                                defaults:_defaults];
}

- (BOOL)saveRecordsWithBars:(NSDictionary *)bars
{
  NSString *directory = [self recordStoreDirectory];
  NSString *storePath = [directory stringByAppendingPathComponent:StoreName];
  NSString *cachePath = [GWFolderViewState cacheFileForPath:_path];
  if ([self mayWriteStoreIn:directory]) {
    GWDSStore *store = [GWDSStore storeAtPath:storePath];
    if (store != nil) {
      [self applyRecordsToStore:store name:[self recordName] bars:bars];
      if ([store writeToPath:storePath]) {
        /* The cache held the record only while the store could not. */
        GWDSStore *cache = [GWDSStore storeAtPath:cachePath];
        if ([[cache names] containsObject:_path]) {
          [cache removeRecordsForName:_path codes:nil];
          [cache writeToPath:cachePath];
        }
        return YES;
      }
    }
  }
  [[NSFileManager defaultManager]
            createDirectoryAtPath:[cachePath stringByDeletingLastPathComponent]
      withIntermediateDirectories:YES
                       attributes:nil
                            error:NULL];
  GWDSStore *cache = [GWDSStore storeAtPath:cachePath] ?: [[GWDSStore alloc] init];
  [self applyRecordsToStore:cache name:_path bars:bars];
  return [cache writeToPath:cachePath];
}

- (void)savePositions
{
  NSDictionary *positions = [self positions];
  NSString *storePath = [_path stringByAppendingPathComponent:StoreName];
  BOOL ownStore = [self mayWriteStoreIn:_path];
  NSString *target = ownStore ? storePath : [GWFolderViewState cacheFileForPath:_path];
  GWDSStore *store = [GWDSStore storeAtPath:target];
  if (store == nil) {
    return;
  }
  NSSet *children = [NSSet
      setWithArray:[[NSFileManager defaultManager] contentsOfDirectoryAtPath:_path error:NULL]];
  if (ownStore) {
    /* The layout shown replaces every stored position, and entries of
     * names that are gone are removed (S-VIEW-034, S-VIEW-035). */
    for (NSString *name in [store names]) {
      if ([store recordForName:name code:@"Iloc"] != nil &&
          (![children containsObject:name] || [positions objectForKey:name] == nil)) {
        [store removeRecordsForName:name codes:[NSSet setWithObject:@"Iloc"]];
      }
    }
  }
  for (NSString *name in positions) {
    if ([children containsObject:name] && ![GWHiddenPolicy isAlwaysHiddenName:name]) {
      [store setIconLocation:[[positions objectForKey:name] pointValue]
                     forName:ownStore ? name : [self cacheKeyForName:name]];
    }
  }
  if (ownStore || ![store isEmpty]) {
    [[NSFileManager defaultManager] createDirectoryAtPath:[target stringByDeletingLastPathComponent]
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:NULL];
    [store writeToPath:target];
  }
  /* The folder store is written first, then the file's own position. */
  for (NSString *name in _movedNames) {
    NSString *path = [_path stringByAppendingPathComponent:name];
    if ([children containsObject:name] && ![GWHiddenPolicy isAlwaysHiddenName:name]) {
      GWWriteFinderInfo(path, GWFinderInfoWithLocation(GWReadFinderInfo(path),
                                                       [[positions objectForKey:name] pointValue]));
    }
  }
  [_movedNames removeAllObjects];
}

- (void)saveWithBarSnapshot:(NSDictionary *)bars
{
  /* A share that does not answer keeps what changed for a later save; one
   * never read must not get the defaults written over what it stores. */
  BOOL folderReachable = !_folderUnread && ![GWStallGuard isStalledAtPath:_path];
  if (folderReachable && [self recordsChanged] && [self saveRecordsWithBars:bars ?: @{}]) {
    for (NSString *code in RecordCodes()) {
      [[_changedKeys objectForKey:code] removeAllObjects];
    }
    _hadViewStyle = (_hadViewStyle || _viewStyleChanged) && !_dropViewStyle;
    _viewStyleChanged = NO;
    _dropViewStyle = NO;
  }
  if (folderReachable && _positionsChanged) {
    [self savePositions];
    _positionsChanged = NO;
  }
  if (_remainderChanged) {
    /* The geometry lives in the records, never here (Q-C-0083). */
    [_remainder removeObjectForKey:@"geometry"];
    [_remainder removeObjectForKey:@"frame"];
    [_defaults setObject:[_remainder copy]
                  forKey:[GWFolderViewState defaultsKeyForPath:_path
                                                       spatial:_spatial
                                                  uniqueNumber:_uniqueNumber]];
    [_defaults synchronize];
    _remainderChanged = NO;
  }
}

@end
