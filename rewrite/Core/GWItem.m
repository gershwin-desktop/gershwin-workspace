/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWItem.h"
#import "GWItemInfo.h"
#import "GWItemPrivate.h"
#import "GWLocalization.h"
#import "GWSettings.h"
#import "GWStallGuard.h"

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

static void (^LauncherDecorator)(GWItem *);

@implementation GWItem {
  NSString *_folder;
  BOOL _attributesLoaded;
  signed char _linkTarget; /* 0 unread, 1 folder, -1 not */
  struct stat _stat;
  NSDate *_creationDate;
  BOOL _finderInfoLoaded;
  BOOL _isAlias;
  BOOL _classicLoaded;
  GWClassicRole _classicRole;
  BOOL _hasCustomIcon;
  BOOL _hasBundle;
  GWLabel _label;
  BOOL _nameLocked;
  BOOL _extensionHidden;
  BOOL _invisible;
  BOOL _roleLoaded;
  GWExecutableRole _executableRole;
  NSString *_displayName;
  GWExtensionDisplayMode _displayNameMode;
  NSString *_foldedName;
  NSString *_foldedFor;
}

@synthesize badge = _badge;
@synthesize cut = _cut;
@synthesize busy = _busy;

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

- (BOOL)leadsToFolder
{
  if (_kind != GWItemKindSymbolicLink) {
    return _kind == GWItemKindFolder;
  }
  if (_linkTarget == 0) {
    struct stat st;
    BOOL folder = stat([_path fileSystemRepresentation], &st) == 0 && S_ISDIR(st.st_mode);
    _linkTarget = folder ? 1 : -1;
  }
  return _linkTarget > 0;
}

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

- (unsigned long long)spaceTaken
{
  [self loadAttributes];
  return (unsigned long long)_stat.st_blocks * 512;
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

/* What a file's name says it is.  The table holds name patterns, so a kind
 * can belong to a run of extensions ("*.tar.gz"); the patterns are tried
 * longest first, so the first match is the most specific and "a.tar.gz" is
 * not taken for a plain gzip file (Q-A-0220).  Sorted once, not per item. */
static NSString *KindOfName(NSString *name)
{
  static NSDictionary *kinds;
  static NSArray *patterns;
  if (kinds == nil) {
    kinds = @{
      @"*.txt" : GWLocalizedNoop(@"Plain Text Document", @"kind of a file"),
      @"*.log" : GWLocalizedNoop(@"Plain Text Document", @"kind of a file"),
      @"*.rtf" : GWLocalizedNoop(@"Rich Text Document", @"kind of a file"),
      @"*.rtfd" : GWLocalizedNoop(@"Rich Text Document", @"kind of a file"),
      @"*.png" : GWLocalizedNoop(@"PNG Image", @"kind of a file"),
      @"*.jpg" : GWLocalizedNoop(@"JPEG Image", @"kind of a file"),
      @"*.jpeg" : GWLocalizedNoop(@"JPEG Image", @"kind of a file"),
      @"*.gif" : GWLocalizedNoop(@"GIF Image", @"kind of a file"),
      @"*.bmp" : GWLocalizedNoop(@"BMP Image", @"kind of a file"),
      @"*.tiff" : GWLocalizedNoop(@"TIFF Image", @"kind of a file"),
      @"*.tif" : GWLocalizedNoop(@"TIFF Image", @"kind of a file"),
      @"*.svg" : GWLocalizedNoop(@"SVG Image", @"kind of a file"),
      @"*.webp" : GWLocalizedNoop(@"WebP Image", @"kind of a file"),
      @"*.ico" : GWLocalizedNoop(@"Icon Image", @"kind of a file"),
      @"*.pdf" : GWLocalizedNoop(@"PDF Document", @"kind of a file"),
      @"*.ps" : GWLocalizedNoop(@"PostScript Document", @"kind of a file"),
      @"*.eps" : GWLocalizedNoop(@"PostScript Document", @"kind of a file"),
      @"*.iso" : GWLocalizedNoop(@"Disk Image", @"kind of a file"),
      @"*.dmg" : GWLocalizedNoop(@"Disk Image", @"kind of a file"),
      @"*.dsk" : GWLocalizedNoop(@"Disk Image", @"kind of a file"),
      @"*.toast" : GWLocalizedNoop(@"Disk Image", @"kind of a file"),
      @"*.appimage" : GWLocalizedNoop(@"AppImage Application", @"kind of a file"),
      @"*.avi" : GWLocalizedNoop(@"AVI Movie", @"kind of a file"),
      @"*.mkv" : GWLocalizedNoop(@"Matroska Movie", @"kind of a file"),
      @"*.mov" : GWLocalizedNoop(@"MOV Movie", @"kind of a file"),
      @"*.mp4" : GWLocalizedNoop(@"MPEG-4 Movie", @"kind of a file"),
      @"*.mp3" : GWLocalizedNoop(@"MP3 Audio", @"kind of a file"),
      @"*.wav" : GWLocalizedNoop(@"WAV Audio", @"kind of a file"),
      @"*.ogg" : GWLocalizedNoop(@"Ogg Audio", @"kind of a file"),
      @"*.flac" : GWLocalizedNoop(@"FLAC Audio", @"kind of a file"),
      @"*.c" : GWLocalizedNoop(@"C Source", @"kind of a file"),
      @"*.h" : GWLocalizedNoop(@"C Header", @"kind of a file"),
      @"*.m" : GWLocalizedNoop(@"Objective-C Source", @"kind of a file"),
      @"*.cc" : GWLocalizedNoop(@"C++ Source", @"kind of a file"),
      @"*.cpp" : GWLocalizedNoop(@"C++ Source", @"kind of a file"),
      @"*.js" : GWLocalizedNoop(@"JavaScript Source", @"kind of a file"),
      @"*.py" : GWLocalizedNoop(@"Python Script", @"kind of a file"),
      @"*.sh" : GWLocalizedNoop(@"Shell Script", @"kind of a file"),
      @"*.json" : GWLocalizedNoop(@"JSON Document", @"kind of a file"),
      @"*.xml" : GWLocalizedNoop(@"XML Document", @"kind of a file"),
      @"*.css" : GWLocalizedNoop(@"CSS Stylesheet", @"kind of a file"),
      @"*.html" : GWLocalizedNoop(@"HTML Document", @"kind of a file"),
      @"*.htm" : GWLocalizedNoop(@"HTML Document", @"kind of a file"),
      @"*.md" : GWLocalizedNoop(@"Markdown Document", @"kind of a file"),
      @"*.csv" : GWLocalizedNoop(@"Spreadsheet", @"kind of a file"),
      @"*.plist" : GWLocalizedNoop(@"Property List", @"kind of a file"),
      @"*.doc" : GWLocalizedNoop(@"Microsoft Word Document", @"kind of a file"),
      @"*.docx" : GWLocalizedNoop(@"Microsoft Word Document", @"kind of a file"),
      @"*.xls" : GWLocalizedNoop(@"Microsoft Excel Spreadsheet", @"kind of a file"),
      @"*.odt" : GWLocalizedNoop(@"OpenDocument Text", @"kind of a file"),
      @"*.sit" : GWLocalizedNoop(@"StuffIt Archive", @"kind of a file"),
      @"*.sitx" : GWLocalizedNoop(@"StuffIt Archive", @"kind of a file"),
      @"*.cpt" : GWLocalizedNoop(@"Compact Pro Archive", @"kind of a file"),
      @"*.hqx" : GWLocalizedNoop(@"BinHex File", @"kind of a file"),
      @"*.sea" : GWLocalizedNoop(@"Self-Extracting Archive", @"kind of a file"),
      @"*.rsrc" : GWLocalizedNoop(@"Resource Fork", @"kind of a file"),
      @"*.zip" : GWLocalizedNoop(@"ZIP Archive", @"kind of a file"),
      @"*.tar" : GWLocalizedNoop(@"Tar Archive", @"kind of a file"),
      @"*.gz" : GWLocalizedNoop(@"Compressed Archive", @"kind of a file"),
      @"*.bz2" : GWLocalizedNoop(@"Compressed Archive", @"kind of a file"),
      @"*.xz" : GWLocalizedNoop(@"Compressed Archive", @"kind of a file"),
      @"*.7z" : GWLocalizedNoop(@"Compressed Archive", @"kind of a file"),
      @"*.tar.gz" : GWLocalizedNoop(@"Compressed Archive", @"kind of a file"),
      @"*.tar.bz2" : GWLocalizedNoop(@"Compressed Archive", @"kind of a file"),
      @"*.tar.xz" : GWLocalizedNoop(@"Compressed Archive", @"kind of a file"),
      @"*.tgz" : GWLocalizedNoop(@"Compressed Archive", @"kind of a file"),
      @"*.tbz2" : GWLocalizedNoop(@"Compressed Archive", @"kind of a file"),
      @"*.txz" : GWLocalizedNoop(@"Compressed Archive", @"kind of a file")
    };
    patterns =
        [[kinds allKeys] sortedArrayUsingComparator:^NSComparisonResult(NSString *a, NSString *b) {
          if ([a length] != [b length]) {
            return [a length] > [b length] ? NSOrderedAscending : NSOrderedDescending;
          }
          return [a compare:b];
        }];
  }
  NSString *lower = [name lowercaseString];
  for (NSString *pattern in patterns) {
    /* Every pattern is "*" and a suffix; the star matches at least one
     * character, so a file named ".txt" has no kind by its name. */
    NSString *suffix = [pattern substringFromIndex:1];
    if ([lower length] > [suffix length] && [lower hasSuffix:suffix]) {
      return [kinds objectForKey:pattern];
    }
  }
  return nil;
}

- (NSString *)kindDescription
{
  switch (_kind) {
    case GWItemKindFolder: {
      /* A document package is the document it holds (Doc.rtfd). */
      NSString *known = KindOfName(_name);
      if (known != nil) {
        return GWLocalizedKey(known);
      }
      if ([[_name pathExtension] isEqualToString:@"app"]) {
        return GWLocalized(@"Application", @"kind of a file");
      }
      return self.isPackage ? GWLocalized(@"Package", @"kind of a file")
                            : GWLocalized(@"Folder", @"kind of a file");
    }
    case GWItemKindSymbolicLink:
      return GWLocalized(@"symbolic link", @"kind of a file");
    case GWItemKindFile: {
      NSString *known = KindOfName(_name);
      if (known != nil) {
        return GWLocalizedKey(known);
      }
      /* An ELF file is what its header says, whatever its permissions
       * (S-SHELL-116). */
      NSString *role = GWExecutableRoleKind(self.executableRole);
      if (role != nil) {
        return GWLocalizedKey(role);
      }
      if (self.classicRole != GWClassicRoleNone) {
        return _classicRole == GWClassicRoleApplication
                   ? GWLocalized(@"Classic Application", @"kind of a file")
                   : GWLocalized(@"Classic Document", @"kind of a file");
      }
      /* Any other program is what its permissions say, not what its name
       * says. */
      [self loadAttributes];
      BOOL executable = (_stat.st_mode & (S_IXUSR | S_IXGRP | S_IXOTH)) != 0;
      return executable ? GWLocalized(@"Executable", @"kind of a file")
                        : GWLocalized(@"Document", @"kind of a file");
    }
    case GWItemKindOther:
      break;
  }
  return GWLocalized(@"Other", @"kind of a file");
}

#pragma mark - Display name

- (NSString *)displayName
{
  if ([_launcherName length] > 0) {
    return _launcherName;
  }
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
  /* The attribute, or where attributes are refused the "._" sidecar
   * (S-ALIAS-002), so labels and alias badges show everywhere; read once,
   * as most items have neither.  A link has no sidecar of its own. */
  NSData *data = _kind == GWItemKindSymbolicLink ? GWReadExtendedAttribute(_path, GWFinderInfoName)
                                                 : GWReadFinderInfo(_path);
  if ([data length] >= 10) {
    unsigned flags = GWFinderFlagsOf(data);
    _label = (GWLabel)((flags & GWFinderFlagLabelMask) >> 1);
    _nameLocked = (flags & GWFinderFlagNameLocked) != 0;
    _extensionHidden = (flags & GWFinderFlagExtensionHidden) != 0;
    _invisible = (flags & GWFinderFlagInvisible) != 0;
    _isAlias = _kind == GWItemKindFile && (flags & GWFinderFlagIsAlias) != 0;
    _hasCustomIcon = (flags & GWFinderFlagHasCustomIcon) != 0;
    _hasBundle = (flags & GWFinderFlagHasBundle) != 0;
  }
  if (LauncherDecorator != nil && _kind == GWItemKindFile &&
      [[_name pathExtension] isEqualToString:@"desktop"]) {
    LauncherDecorator(self);
  }
  /* Read with the decoration, so views draw the program picture without
   * reading while they draw (S-SHELL-116). */
  [self executableRole];
  [self classicRole];
}

- (GWClassicRole)classicRole
{
  if (_classicLoaded) {
    return _classicRole;
  }
  _classicLoaded = YES;
  _classicRole = GWClassicRoleNone;
  if (_kind == GWItemKindFile && KindOfName(_name) == nil && ![GWStallGuard mayStallAtPath:_path]) {
    _classicRole = GWClassicRoleOfFile(_path);
  }
  return _classicRole;
}

- (GWExecutableRole)executableRole
{
  if (_roleLoaded) {
    return _executableRole;
  }
  _roleLoaded = YES;
  _executableRole = GWExecutableRoleNone;
  /* Only files that no name explains are read: a picture or a text file
   * named so is never an ELF file worth telling apart, and every read is
   * one more open on the main thread.  A share that can stall is not
   * read at all. */
  if (_kind != GWItemKindFile || KindOfName(_name) != nil) {
    return _executableRole;
  }
  [self loadAttributes];
  if (S_ISREG(_stat.st_mode) && _stat.st_size >= 52 && ![GWStallGuard mayStallAtPath:_path]) {
    _executableRole = GWExecutableRoleOfFile(_path);
  }
  return _executableRole;
}

+ (void)setLauncherDecorator:(void (^)(GWItem *))decorator
{
  LauncherDecorator = [decorator copy];
}

- (BOOL)decorationLoaded
{
  return _finderInfoLoaded;
}

- (void)loadDecoration
{
  [self loadFinderInfo];
}

- (BOOL)hasCustomIcon
{
  [self loadFinderInfo];
  return _hasCustomIcon;
}

- (BOOL)isPackage
{
  if (_kind != GWItemKindFolder) {
    return NO;
  }
  [self loadFinderInfo];
  return GWNameIsPackage(_name) || _hasBundle;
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

- (BOOL)wasModifiedAfter:(NSDate *)date
{
  [self loadAttributes];
  struct timespec m = GW_MTIME(_stat);
  return (NSTimeInterval)m.tv_sec + (NSTimeInterval)m.tv_nsec / 1e9 > [date timeIntervalSince1970];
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
  other.busy = _busy;
}

- (BOOL)dimmed
{
  return _cut || _busy;
}

@end
