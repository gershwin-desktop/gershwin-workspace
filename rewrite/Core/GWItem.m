/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWItem.h"
#import "GWItemInfo.h"
#import "GWItemPrivate.h"
#import "GWSettings.h"

#include <pwd.h>
#include <sys/stat.h>
#include <sys/types.h>

#if defined(__linux__)
#define GW_MTIME(st) ((st).st_mtim)
#define GW_CTIME(st) ((st).st_ctim)
#else
#define GW_MTIME(st) ((st).st_mtimespec)
#define GW_CTIME(st) ((st).st_ctimespec)
#endif

/* The Finder flags word inside the 32 byte FinderInfo value. */
enum {
  GWFinderFlagsOffset = 8,
  GWFinderFlagLabelMask = 0x000E,
  GWFinderFlagExtensionHidden = 0x0010,
  GWFinderFlagNameLocked = 0x1000,
  GWFinderFlagInvisible = 0x4000,
  GWFinderFlagIsAlias = 0x8000
};

/* The attribute name; GWReadExtendedAttribute adds the namespace each
 * system wants. */
static NSString *const GWFinderInfoName = @"com.apple.FinderInfo";

@implementation GWItemIdentity {
  unsigned long long _device;
  unsigned long long _inode;
  NSString *_name;
}

+ (instancetype)identityWithDevice:(unsigned long long)device inode:(unsigned long long)inode
{
  GWItemIdentity *identity = [[self alloc] init];
  identity->_device = device;
  identity->_inode = inode;
  return identity;
}

+ (instancetype)identityWithName:(NSString *)name
{
  GWItemIdentity *identity = [[self alloc] init];
  identity->_name = [name copy];
  return identity;
}

- (BOOL)isEqual:(id)other
{
  if (other == self) {
    return YES;
  }
  if (![other isKindOfClass:[GWItemIdentity class]]) {
    return NO;
  }
  GWItemIdentity *that = other;
  if (_name != nil || that->_name != nil) {
    return _name != nil && [_name isEqualToString:that->_name];
  }
  return _device == that->_device && _inode == that->_inode;
}

- (NSUInteger)hash
{
  return _name != nil ? [_name hash] : (NSUInteger)(_inode * 31 + _device);
}

- (id)copyWithZone:(NSZone *)zone
{
  return self;
}

- (NSString *)description
{
  return _name != nil ? [NSString stringWithFormat:@"<identity %@>", _name]
                      : [NSString stringWithFormat:@"<identity %llu:%llu>", _device, _inode];
}

@end

@implementation GWItem {
  NSString *_folder;
  BOOL _attributesLoaded;
  struct stat _stat;
  NSDate *_creationDate;
  BOOL _finderInfoLoaded;
  BOOL _isAlias;
  BOOL _hasCustomIcon;
  GWLabel _label;
  BOOL _nameLocked;
  BOOL _extensionHidden;
  BOOL _invisible;
  NSString *_displayName;
  GWExtensionDisplayMode _displayNameMode;
  NSString *_foldedName;
  NSString *_foldedFor;
}

@synthesize badge = _badge;
@synthesize cut = _cut;

- (instancetype)initWithFolder:(NSString *)folder
                          name:(NSString *)name
                          kind:(GWItemKind)kind
                      identity:(GWItemIdentity *)identity
{
  self = [super init];
  if (self != nil) {
    _folder = [folder copy];
    _name = [name copy];
    _kind = kind;
    _identity = identity;
    _path = [_folder stringByAppendingPathComponent:_name];
  }
  return self;
}

+ (instancetype)itemAtPath:(NSString *)path
{
  struct stat st;
  if (lstat([path fileSystemRepresentation], &st) != 0) {
    return nil;
  }
  GWItemKind kind = GWItemKindOther;
  if (S_ISDIR(st.st_mode)) {
    kind = GWItemKindFolder;
  }
  else if (S_ISREG(st.st_mode)) {
    kind = GWItemKindFile;
  }
  else if (S_ISLNK(st.st_mode)) {
    kind = GWItemKindSymbolicLink;
  }
  GWItemIdentity *identity = [GWItemIdentity identityWithDevice:(unsigned long long)st.st_dev
                                                          inode:(unsigned long long)st.st_ino];
  return [[self alloc] initWithFolder:[path stringByDeletingLastPathComponent]
                                 name:[path lastPathComponent]
                                 kind:kind
                             identity:identity];
}

#pragma mark - Lazy attributes

/* One lstat for everything the file system gives, taken on first use. */
- (void)loadAttributes
{
  if (_attributesLoaded) {
    return;
  }
  _attributesLoaded = YES;
  if (lstat([_path fileSystemRepresentation], &_stat) != 0) {
    memset(&_stat, 0, sizeof(_stat));
  }
}

- (unsigned long long)size
{
  [self loadAttributes];
  return (unsigned long long)_stat.st_size;
}

- (NSDate *)modificationDate
{
  [self loadAttributes];
  return [NSDate dateWithTimeIntervalSince1970:(NSTimeInterval)_stat.st_mtime];
}

- (NSDate *)creationDate
{
  if (_creationDate == nil) {
    [self loadAttributes];
    /* No portable birth time: where the file system keeps none, the
     * change time is the closest stable stand-in. */
    _creationDate = [NSDate dateWithTimeIntervalSince1970:(NSTimeInterval)_stat.st_ctime];
  }
  return _creationDate;
}

- (NSString *)owner
{
  [self loadAttributes];
  struct passwd *entry = getpwuid(_stat.st_uid);
  if (entry != NULL && entry->pw_name != NULL) {
    return [NSString stringWithUTF8String:entry->pw_name];
  }
  return [NSString stringWithFormat:@"%u", (unsigned)_stat.st_uid];
}

- (NSString *)kindDescription
{
  NSBundle *bundle = [NSBundle bundleForClass:[GWItem class]];
  switch (_kind) {
    case GWItemKindFolder:
      return [[_name pathExtension] isEqualToString:@"app"]
                 ? [bundle localizedStringForKey:@"Application" value:@"Application" table:nil]
                 : [bundle localizedStringForKey:@"Folder" value:@"Folder" table:nil];
    case GWItemKindSymbolicLink:
      return [bundle localizedStringForKey:@"Symbolic Link" value:@"Symbolic Link" table:nil];
    case GWItemKindFile: {
      NSString *extension = [[_name pathExtension] uppercaseString];
      if ([extension length] > 0) {
        return [extension stringByAppendingString:@" File"];
      }
      return [bundle localizedStringForKey:@"Document" value:@"Document" table:nil];
    }
    case GWItemKindOther:
      break;
  }
  return [bundle localizedStringForKey:@"Other" value:@"Other" table:nil];
}

#pragma mark - Display name

- (NSString *)displayName
{
  GWExtensionDisplayMode mode = [[GWSettings sharedSettings] extensionDisplayMode];
  if (_displayName != nil && _displayNameMode == mode) {
    return _displayName;
  }
  NSString *extension = [_name pathExtension];
  BOOL application = _kind == GWItemKindFolder && [extension isEqualToString:@"app"];
  BOOL strip = NO;
  switch (mode) {
    case GWExtensionsShowAll:
      break;
    case GWExtensionsHidePackagesAndFlagged:
      strip = application || self.extensionHidden;
      break;
    case GWExtensionsHideAll:
      strip = application || [extension length] > 0;
      break;
  }
  _displayName = strip && [extension length] > 0 ? [_name stringByDeletingPathExtension] : _name;
  _displayNameMode = mode;
  return _displayName;
}

#pragma mark - Decoration

/* FinderInfo is read once; a value set by the model first wins. */
- (void)loadFinderInfo
{
  if (_finderInfoLoaded) {
    return;
  }
  _finderInfoLoaded = YES;
  /* Reading metadata makes the item one the model compares on reload. */
  [self loadAttributes];
  /* Through the one attribute reader, so every system that keeps extended
   * attributes shows labels, flags and alias badges. */
  NSData *data = GWReadExtendedAttribute(_path, GWFinderInfoName);
  if ([data length] < GWFinderFlagsOffset + 2 && _kind != GWItemKindSymbolicLink) {
    /* Where attributes are refused the same bytes live in the "._"
     * sidecar (S-ALIAS-002), so aliases and labels show there too. */
    data = GWReadFinderInfo(_path);
  }
  if ([data length] >= GWFinderFlagsOffset + 2) {
    const unsigned char *info = [data bytes];
    unsigned flags = ((unsigned)info[GWFinderFlagsOffset] << 8) | info[GWFinderFlagsOffset + 1];
    _label = (GWLabel)((flags & GWFinderFlagLabelMask) >> 1);
    _nameLocked = (flags & GWFinderFlagNameLocked) != 0;
    _extensionHidden = (flags & GWFinderFlagExtensionHidden) != 0;
    _invisible = (flags & GWFinderFlagInvisible) != 0;
    _isAlias = _kind == GWItemKindFile && (flags & GWFinderFlagIsAlias) != 0;
    _hasCustomIcon = (flags & 0x0400) != 0;
  }
}

- (BOOL)hasCustomIcon
{
  [self loadFinderInfo];
  return _hasCustomIcon;
}

- (BOOL)isAlias
{
  if (_kind == GWItemKindSymbolicLink) {
    return YES;
  }
  [self loadFinderInfo];
  return _isAlias;
}

- (GWLabel)label
{
  [self loadFinderInfo];
  return _label;
}

- (void)setLabel:(GWLabel)label
{
  [self loadFinderInfo];
  _label = label;
}

- (BOOL)nameLocked
{
  [self loadFinderInfo];
  return _nameLocked;
}

- (void)setNameLocked:(BOOL)nameLocked
{
  [self loadFinderInfo];
  _nameLocked = nameLocked;
}

- (BOOL)extensionHidden
{
  [self loadFinderInfo];
  return _extensionHidden;
}

- (void)setExtensionHidden:(BOOL)extensionHidden
{
  [self loadFinderInfo];
  _extensionHidden = extensionHidden;
}

- (BOOL)invisible
{
  [self loadFinderInfo];
  return _invisible;
}

- (void)setInvisible:(BOOL)invisible
{
  [self loadFinderInfo];
  _invisible = invisible;
}

#pragma mark - Model support

- (BOOL)isStaleComparedTo:(GWItem *)fresh
{
  if (!_attributesLoaded) {
    return NO;
  }
  [fresh loadAttributes];
  /* The change time moves with extended attributes too (S-CORE-036). */
  struct timespec m0 = GW_MTIME(_stat), m1 = GW_MTIME(fresh->_stat);
  struct timespec c0 = GW_CTIME(_stat), c1 = GW_CTIME(fresh->_stat);
  return m0.tv_sec != m1.tv_sec || m0.tv_nsec != m1.tv_nsec || c0.tv_sec != c1.tv_sec ||
         c0.tv_nsec != c1.tv_nsec || _stat.st_size != fresh->_stat.st_size;
}

- (NSString *)foldedDisplayName
{
  NSString *shown = self.displayName;
  if (_foldedName == nil || _foldedFor != shown) {
    _foldedName = GWFoldedName(shown);
    _foldedFor = shown;
  }
  return _foldedName;
}

- (NSComparisonResult)compareDisplayName:(GWItem *)other
{
  NSComparisonResult result =
      GWCompareFoldedNames([self foldedDisplayName], [other foldedDisplayName]);
  return result != NSOrderedSame ? result : [self.displayName compare:other.displayName];
}

- (void)copyModelDecorationTo:(GWItem *)other
{
  other.badge = _badge;
  other.cut = _cut;
}

@end
