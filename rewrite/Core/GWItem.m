/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWItem.h"
#import "GWExtendedAttributes.h"
#import "GWItemInfo.h"
#import "GWItemPrivate.h"
#import "GWLocalization.h"
#import "GWSettings.h"
#import "GWSort.h"
#import "GWStallGuard.h"

#include <errno.h>
#include <limits.h>
#include <pwd.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/types.h>
#include <unistd.h>

#if defined(__linux__)
#define GW_MTIME(st) ((st).st_mtim)
#define GW_CTIME(st) ((st).st_ctim)
#else
#define GW_MTIME(st) ((st).st_mtimespec)
#define GW_CTIME(st) ((st).st_ctimespec)
#endif

/* The attribute name; GWReadExtendedAttribute adds the namespace each
 * system wants, GWXattrGet takes it with the namespace (InfoAttribute, made
 * from this one at first use of the class). */
static NSString *const GWFinderInfoName = @"com.apple.FinderInfo";
static const char *InfoAttribute;
enum { FinderInfoSize = 32, LinkInfoSize = 10 };

GWItemReadCounts GWItemReads;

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
#pragma mark - The folder of a listing

@implementation GWItemFolder {
@public
  NSString *_path;
  /* The folder with the separator a name is appended to, as a string and
   * as the system writes it: a listed item makes its path, when asked, by
   * one concatenation, and reads its flags without making a path at all. */
  NSString *_prefix;
  char *_systemPrefix;
  size_t _systemPrefixLength;
  unsigned long long _device;
  int _stalls; /* 0 not asked, 1 no, 2 yes */
  /* 1: the folder's file system keeps no extended attributes, as an entry
   * and then the folder itself said, so the other entries are not asked
   * (S-CORE-130); 2: it keeps them, and an entry that says otherwise is on
   * another file system mounted there. */
  int _attributeSupport;
}

/* Whether reading a file of this folder may stall (a share), asked once
 * per listing and not once per file: the files a listing names are on the
 * folder's volume. */
- (BOOL)mayStall
{
  int stalls = __atomic_load_n(&_stalls, __ATOMIC_SEQ_CST);
  if (stalls == 0) {
    stalls = [GWStallGuard mayStallAtPath:_path] ? 2 : 1;
    __atomic_store_n(&_stalls, stalls, __ATOMIC_SEQ_CST);
  }
  return stalls == 2;
}

- (instancetype)initWithPath:(NSString *)path device:(unsigned long long)device
{
  self = [super init];
  if (self != nil) {
    _path = [path copy];
    _device = device;
    /* The toolkit's own joining once, so every path is what it would give. */
    NSString *probe = [_path stringByAppendingPathComponent:@"x"];
    _prefix = [probe substringToIndex:[probe length] - 1];
    const char *system = [_prefix fileSystemRepresentation];
    _systemPrefixLength = strlen(system);
    _systemPrefix = malloc(_systemPrefixLength + 1);
    memcpy(_systemPrefix, system, _systemPrefixLength + 1);
  }
  return self;
}

- (void)dealloc
{
  free(_systemPrefix);
}

@end

#pragma mark - What only a looked-at item keeps

/* Everything an item reads or is given after the listing.  An item nobody
 * looked at has none of it, so a listed entry costs its name and a few
 * words (S-CORE-130). */
@interface GWItemLazy : NSObject {
@public
  long long size;
  long long blocks;
  long long modified;
  long long changed;
  int modifiedNanos;
  int changedNanos;
  unsigned owner;
  unsigned mode;
  NSString *shown; /* the name without a hidden extension */
  NSString *folded;
  NSString *foldedFor;
  NSString *badge;
  NSString *launcherName;
  NSString *launcherIcon;
}
@end

@implementation GWItemLazy
@end

#pragma mark - Kinds by name

/* What a file's name says it is.  The table holds name patterns, so a kind
 * can belong to a run of extensions ("*.tar.gz"); the longest pattern that
 * fits wins, so "a.tar.gz" is not taken for a plain gzip file (Q-A-0220).
 * Every pattern is "*" and a suffix that starts with a period, so the name
 * is looked up once per period in its tail, longest tail first, in a table
 * sorted once: no string is made and nothing is tried in turn (S-CORE-131). */
enum { MaxKindSuffix = 15 };

typedef struct {
  char suffix[MaxKindSuffix + 1]; /* without the period */
  unsigned char code;
} KindPattern;

static KindPattern *Patterns;
static size_t PatternCount;
static NSUInteger LongestSuffix; /* with the period */
/* The English key of each kind code; code 0 is no kind. */
static NSMutableArray *KindKeys;
static unsigned char KindApplication, KindPackage, KindFolder, KindLink, KindClassicApplication,
    KindClassicDocument, KindExecutable, KindDocument, KindOther;
static unsigned char KindOfRole[GWExecutableRoleCoreDump + 1];

/* The translated kinds and their place in name order, made at first use:
 * the translation needs the bundle, which a class's first message may be
 * too early for. */
static NSLock *KindLock;
static NSArray *KindTexts;
static unsigned char KindRanks[256];
static int KindsReady;

static NSRecursiveLock *Stripes[61];

static unsigned char KindCode(NSString *key)
{
  NSUInteger code = [KindKeys indexOfObject:key];
  if (code == NSNotFound) {
    code = [KindKeys count];
    [KindKeys addObject:key];
  }
  return (unsigned char)code;
}

static int ComparePatterns(const void *a, const void *b)
{
  return strcmp(((const KindPattern *)a)->suffix, ((const KindPattern *)b)->suffix);
}

static void BuildKinds(void)
{
  NSDictionary *kinds = @{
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
  KindKeys = [NSMutableArray arrayWithObject:@""];
  Patterns = calloc([kinds count], sizeof(KindPattern));
  for (NSString *pattern in kinds) {
    /* "*." and the suffix. */
    const char *suffix = [[pattern substringFromIndex:2] UTF8String];
    NSCAssert(strlen(suffix) <= MaxKindSuffix, @"kind pattern too long");
    memcpy(Patterns[PatternCount].suffix, suffix, strlen(suffix) + 1);
    Patterns[PatternCount].code = KindCode([kinds objectForKey:pattern]);
    PatternCount++;
    LongestSuffix = MAX(LongestSuffix, strlen(suffix) + 1);
  }
  qsort(Patterns, PatternCount, sizeof(KindPattern), ComparePatterns);
  KindApplication = KindCode(GWLocalizedNoop(@"Application", @"kind of a file"));
  KindPackage = KindCode(GWLocalizedNoop(@"Package", @"kind of a file"));
  KindFolder = KindCode(GWLocalizedNoop(@"Folder", @"kind of a file"));
  KindLink = KindCode(GWLocalizedNoop(@"symbolic link", @"kind of a file"));
  KindClassicApplication = KindCode(GWLocalizedNoop(@"Classic Application", @"kind of a file"));
  KindClassicDocument = KindCode(GWLocalizedNoop(@"Classic Document", @"kind of a file"));
  KindExecutable = KindCode(GWLocalizedNoop(@"Executable", @"kind of a file"));
  KindDocument = KindCode(GWLocalizedNoop(@"Document", @"kind of a file"));
  KindOther = KindCode(GWLocalizedNoop(@"Other", @"kind of a file"));
  for (NSInteger role = GWExecutableRoleProgram; role <= GWExecutableRoleCoreDump; role++) {
    KindOfRole[role] = KindCode(GWExecutableRoleKind((GWExecutableRole)role));
  }
  NSCAssert([KindKeys count] < 256, @"too many kinds for one byte");
}

/* Translates every kind and ranks the texts in name order; kinds with the
 * same text share a rank. */
static void PrepareKinds(void)
{
  if (__atomic_load_n(&KindsReady, __ATOMIC_SEQ_CST)) {
    return;
  }
  [KindLock lock];
  if (!KindsReady) {
    NSMutableArray *texts = [NSMutableArray array];
    NSMutableArray *order = [NSMutableArray array];
    for (NSUInteger code = 0; code < [KindKeys count]; code++) {
      [texts addObject:GWLocalizedKey([KindKeys objectAtIndex:code])];
      [order addObject:@(code)];
    }
    [order sortUsingComparator:^NSComparisonResult(NSNumber *a, NSNumber *b) {
      return GWCompareNames([texts objectAtIndex:[a unsignedIntegerValue]],
                            [texts objectAtIndex:[b unsignedIntegerValue]]);
    }];
    unsigned char rank = 0;
    NSString *previous = nil;
    for (NSNumber *code in order) {
      NSString *text = [texts objectAtIndex:[code unsignedIntegerValue]];
      if (previous != nil && ![text isEqualToString:previous]) {
        rank++;
      }
      KindRanks[[code unsignedIntegerValue]] = rank;
      previous = text;
    }
    KindTexts = [texts copy];
    __atomic_store_n(&KindsReady, 1, __ATOMIC_SEQ_CST);
  }
  [KindLock unlock];
}

NSString *GWKindText(unsigned char code)
{
  PrepareKinds();
  return code < [KindTexts count] ? [KindTexts objectAtIndex:code] : nil;
}

unsigned char GWKindRank(unsigned char code)
{
  PrepareKinds();
  return KindRanks[code];
}

/* The kind code of the pattern that fits characters, which are the last
 * `window` characters of a name of `length`; 0 for none.  Anything outside
 * ASCII fits no pattern. */
static unsigned char KindOfTail(const unichar *characters, NSUInteger window, NSUInteger length)
{
  char tail[MaxKindSuffix + 2];
  for (NSUInteger i = 0; i < window; i++) {
    unichar c = characters[i];
    tail[i] = c >= 0x80 ? (char)0xff : (char)((c >= 'A' && c <= 'Z') ? c + 32 : c);
  }
  tail[window] = '\0';
  for (NSUInteger i = 0; i + 1 < window; i++) {
    /* The star stands for at least one character, so a file named ".txt"
     * has no kind by its name. */
    if (tail[i] != '.' || length - window + i < 1) {
      continue;
    }
    KindPattern key;
    memcpy(key.suffix, tail + i + 1, strlen(tail + i + 1) + 1);
    KindPattern *found =
        bsearch(&key, Patterns, PatternCount, sizeof(KindPattern), ComparePatterns);
    if (found != NULL) {
      return found->code;
    }
  }
  return 0;
}

static unsigned char KindOfName(NSString *name)
{
  unichar characters[MaxKindSuffix + 1];
  NSUInteger length = [name length];
  NSUInteger window = MIN(length, LongestSuffix);
  [name getCharacters:characters range:NSMakeRange(length - window, window)];
  for (NSUInteger i = 0; i < window; i++) {
    if (characters[i] >= 0x80) {
      /* A letter outside ASCII may still lower to one inside. */
      name = [name lowercaseString];
      length = [name length];
      window = MIN(length, LongestSuffix);
      [name getCharacters:characters range:NSMakeRange(length - window, window)];
      break;
    }
  }
  return KindOfTail(characters, window, length);
}

static NSString *OwnerName(unsigned owner)
{
  struct passwd entry, *found = NULL;
  char buffer[2048];
  if (getpwuid_r((uid_t)owner, &entry, buffer, sizeof(buffer), &found) == 0 && found != NULL &&
      found->pw_name != NULL) {
    NSString *name = [NSString stringWithUTF8String:found->pw_name];
    if (name != nil) {
      return name;
    }
  }
  return [NSString stringWithFormat:@"%u", owner];
}

NSString *GWOwnerName(unsigned owner)
{
  return OwnerName(owner);
}

#pragma mark - The item

/* What is loaded, in one word that is read without a lock; a tier is
 * loaded under the item's lock and its bit set last, so whoever sees the
 * bit sees all of the tier, on any thread. */
enum {
  StateFlags = 1 << 0,
  StateAttributes = 1 << 1,
  StateRole = 1 << 2,
  StateClassic = 1 << 3,
  StateKind = 1 << 4,
  StateDecoration = 1 << 5,
  StateLazy = 1 << 6,
  StatePath = 1 << 7,
  StateIdentity = 1 << 8,
  /* The launcher gave a name or a picture: only then are they looked up. */
  StateLauncher = 1 << 9,
  /* The kind is what the listing knows, not yet what the file says. */
  StateKindGuessed = 1 << 10,
  /* The file says another kind than the one kept for the orders. */
  StateKindOutdated = 1 << 11
};

/* What the listing saw of the entry. */
enum {
  HintListed = 1 << 0,  /* made by a listing: the other hints hold */
  HintSidecar = 1 << 1, /* a "._name" file was listed beside it */
  HintDotName = 1 << 2
};

/* The flags tier in one word; the label is the three low bits. */
enum {
  BitLabelMask = 7,
  BitNameLocked = 1 << 3,
  BitExtensionHidden = 1 << 4,
  BitInvisible = 1 << 5,
  BitAlias = 1 << 6,
  BitCustomIcon = 1 << 7,
  BitBundle = 1 << 8,
  /* The attribute itself held the information (not a sidecar, not nothing). */
  BitAttributeFound = 1 << 9,
  /* The information names a place for the icon (S-VIEW-031). */
  BitOwnPosition = 1 << 10
};

enum { ModelCut = 1 << 0, ModelBusy = 1 << 1 };

static void (^LauncherDecorator)(GWItem *);

@implementation GWItem {
  NSString *_name;
  GWItemFolder *_folder;
  unsigned long long _inode;
  GWItemLazy *_lazy;
  NSString *_path;
  GWItemIdentity *_identity;
  unsigned short _state;
  unsigned short _finderBits;
  unsigned char _kindOfEntry;
  unsigned char _hints;
  signed char _linkTarget; /* 0 unread, 1 folder, -1 not */
  unsigned char _kindCode;
  unsigned char _executableRole;
  unsigned char _classicRole;
  unsigned char _modelBits; /* main thread only */
}

+ (void)initialize
{
  if (self == [GWItem class]) {
    BuildKinds();
    InfoAttribute = strdup([[@"user." stringByAppendingString:GWFinderInfoName] UTF8String]);
    KindLock = [[NSLock alloc] init];
    for (size_t i = 0; i < sizeof(Stripes) / sizeof(*Stripes); i++) {
      Stripes[i] = [[NSRecursiveLock alloc] init];
    }
  }
}

/* One lock per item would cost every item its memory; items share a few,
 * taken only while something is read for the first time. */
static inline NSRecursiveLock *LockOf(GWItem *item)
{
  return Stripes[((uintptr_t)item >> 4) % (sizeof(Stripes) / sizeof(*Stripes))];
}

static inline unsigned StateOf(GWItem *item)
{
  return __atomic_load_n(&item->_state, __ATOMIC_SEQ_CST);
}

static inline void Mark(GWItem *item, unsigned bits)
{
  __atomic_fetch_or(&item->_state, (unsigned short)bits, __ATOMIC_SEQ_CST);
}

- (instancetype)initInFolder:(GWItemFolder *)folder
                        name:(NSString *)name
                        kind:(GWItemKind)kind
                       inode:(unsigned long long)inode
                     dotName:(BOOL)dotName
{
  self = [super init];
  if (self != nil) {
    _folder = folder;
    _name = name;
    _kindOfEntry = (unsigned char)kind;
    _inode = inode;
    _hints = (unsigned char)(HintListed | (dotName ? HintDotName : 0));
  }
  return self;
}

- (instancetype)initWithFolder:(NSString *)folder
                          name:(NSString *)name
                          kind:(GWItemKind)kind
                      identity:(GWItemIdentity *)identity
{
  self = [super init];
  if (self != nil) {
    _folder = [[GWItemFolder alloc] initWithPath:folder device:0];
    _name = [name copy];
    _kindOfEntry = (unsigned char)kind;
    _identity = identity;
    _path = [_folder->_path stringByAppendingPathComponent:_name];
    _hints = [_name hasPrefix:@"."] ? HintDotName : 0;
    _state = StatePath | StateIdentity;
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

- (void)noteSidecarListed
{
  _hints |= HintSidecar;
}

- (BOOL)wasListed
{
  return (_hints & HintListed) != 0;
}

- (BOOL)hasDotName
{
  return (_hints & HintDotName) != 0;
}

- (NSString *)name
{
  return _name;
}

- (GWItemKind)kind
{
  return (GWItemKind)_kindOfEntry;
}

/* Made when first asked for: most items of a big folder are never asked. */
- (NSString *)path
{
  if ((StateOf(self) & StatePath) == 0) {
    NSRecursiveLock *lock = LockOf(self);
    [lock lock];
    if ((StateOf(self) & StatePath) == 0) {
      _path = [_folder->_prefix stringByAppendingString:_name];
      GWItemReads.paths++;
      Mark(self, StatePath);
    }
    [lock unlock];
  }
  return _path;
}

- (GWItemIdentity *)identity
{
  if ((StateOf(self) & StateIdentity) == 0) {
    NSRecursiveLock *lock = LockOf(self);
    [lock lock];
    if ((StateOf(self) & StateIdentity) == 0) {
      _identity = [GWItemIdentity identityWithDevice:_folder->_device inode:_inode];
      Mark(self, StateIdentity);
    }
    [lock unlock];
  }
  return _identity;
}

/* nil until something made it. */
static inline GWItemLazy *LazyOf(GWItem *item)
{
  return (StateOf(item) & StateLazy) != 0 ? item->_lazy : nil;
}

- (GWItemLazy *)lazy
{
  if ((StateOf(self) & StateLazy) == 0) {
    NSRecursiveLock *lock = LockOf(self);
    [lock lock];
    if ((StateOf(self) & StateLazy) == 0) {
      _lazy = [[GWItemLazy alloc] init];
      Mark(self, StateLazy);
    }
    [lock unlock];
  }
  return _lazy;
}

/* The path as the system takes it, without making the path string of an
 * item that has none yet. */
- (const char *)systemPathInBuffer:(char *)buffer
{
  if ((StateOf(self) & StatePath) == 0 && (_hints & HintListed) != 0) {
    size_t prefix = _folder->_systemPrefixLength;
    if (prefix < PATH_MAX) {
      memcpy(buffer, _folder->_systemPrefix, prefix);
      if ([_name getCString:buffer + prefix
                  maxLength:PATH_MAX - prefix
                   encoding:NSUTF8StringEncoding]) {
        return buffer;
      }
    }
  }
  return [self.path fileSystemRepresentation];
}

#pragma mark - Lazy attributes

- (BOOL)leadsToFolder
{
  if (_kindOfEntry != GWItemKindSymbolicLink) {
    return _kindOfEntry == GWItemKindFolder;
  }
  if (_linkTarget == 0) {
    struct stat st;
    BOOL folder = stat([self.path fileSystemRepresentation], &st) == 0 && S_ISDIR(st.st_mode);
    _linkTarget = folder ? 1 : -1;
  }
  return _linkTarget > 0;
}

/* One lstat for everything the file system gives, taken on first use. */
- (GWItemLazy *)loadAttributes
{
  GWItemLazy *lazy = [self lazy];
  if ((StateOf(self) & StateAttributes) != 0) {
    return lazy;
  }
  NSRecursiveLock *lock = LockOf(self);
  [lock lock];
  if ((StateOf(self) & StateAttributes) == 0) {
    char buffer[PATH_MAX];
    struct stat st;
    GWItemReads.attributes++;
    if (lstat([self systemPathInBuffer:buffer], &st) == 0) {
      lazy->size = (long long)st.st_size;
      lazy->blocks = (long long)st.st_blocks;
      lazy->modified = (long long)GW_MTIME(st).tv_sec;
      lazy->modifiedNanos = (int)GW_MTIME(st).tv_nsec;
      lazy->changed = (long long)GW_CTIME(st).tv_sec;
      lazy->changedNanos = (int)GW_CTIME(st).tv_nsec;
      lazy->owner = (unsigned)st.st_uid;
      lazy->mode = (unsigned)st.st_mode;
    }
    Mark(self, StateAttributes);
  }
  [lock unlock];
  return lazy;
}

- (unsigned long long)size
{
  return (unsigned long long)[self loadAttributes]->size;
}

- (unsigned long long)spaceTaken
{
  return (unsigned long long)[self loadAttributes]->blocks * 512;
}

- (NSDate *)modificationDate
{
  return [NSDate dateWithTimeIntervalSince1970:(NSTimeInterval)[self loadAttributes]->modified];
}

- (NSDate *)creationDate
{
  /* No portable birth time: where the file system keeps none, the change
   * time is the closest stable stand-in. */
  return [NSDate dateWithTimeIntervalSince1970:(NSTimeInterval)[self loadAttributes]->changed];
}

- (NSString *)owner
{
  return OwnerName([self loadAttributes]->owner);
}

- (long long)modificationSeconds
{
  return [self loadAttributes]->modified;
}

- (long long)creationSeconds
{
  return [self loadAttributes]->changed;
}

- (unsigned)ownerNumber
{
  return [self loadAttributes]->owner;
}

#pragma mark - Kind

/* How far the kind of an item may go to learn it. */
typedef enum { KindReadsNothing, KindReadsAttributes, KindReadsFile } KindReads;

/* The kind of a file whose name gives none, by what is in memory: its
 * roles where they were read, else what the listing knows of it (S-CORE-132).
 * A versioned library and a core file are named as such by convention;
 * every other file is taken for what its permissions say, which is what
 * it is unless its header says otherwise. */
- (unsigned char)kindOfFileReading:(KindReads)depth guessed:(BOOL *)guessed
{
  unsigned state = StateOf(self);
  BOOL reads = depth == KindReadsFile;
  *guessed = NO;
  if (reads || (state & StateRole) != 0) {
    /* An ELF file is what its header says, whatever its permissions
     * (S-SHELL-116). */
    unsigned char code = KindOfRole[self.executableRole];
    if (code != 0) {
      return code;
    }
  }
  else {
    *guessed = YES;
    GWExecutableRole role = GWExecutableRoleLikelyOfName(_name);
    if (role != GWExecutableRoleNone) {
      return KindOfRole[role];
    }
  }
  if (reads || (state & StateClassic) != 0) {
    if (self.classicRole != GWClassicRoleNone) {
      return _classicRole == GWClassicRoleApplication ? KindClassicApplication
                                                      : KindClassicDocument;
    }
  }
  else {
    *guessed = YES;
  }
  if (depth == KindReadsNothing && (state & StateAttributes) == 0) {
    *guessed = YES;
    return KindDocument;
  }
  /* Any other program is what its permissions say, not what its name
   * says. */
  return ([self loadAttributes]->mode & (S_IXUSR | S_IXGRP | S_IXOTH)) != 0 ? KindExecutable
                                                                            : KindDocument;
}

/* The kind as far as reads allows; *guessed says that a read may still
 * tell another. */
- (unsigned char)kindReading:(KindReads)reads guessed:(BOOL *)guessed
{
  unsigned char code = KindOther;
  *guessed = NO;
  switch (_kindOfEntry) {
    case GWItemKindFolder:
      /* A document package is the document it holds (Doc.rtfd). */
      code = KindOfName(_name);
      if (code == 0) {
        code = [self hasApplicationExtension] ? KindApplication
                                              : (self.isPackage ? KindPackage : KindFolder);
      }
      break;
    case GWItemKindSymbolicLink:
      code = KindLink;
      break;
    case GWItemKindFile:
      code = KindOfName(_name);
      if (code == 0) {
        code = [self kindOfFileReading:reads guessed:guessed];
      }
      break;
    default:
      break;
  }
  return code;
}

static void (^OutdatedKindHandler)(GWItem *);

+ (void)setOutdatedKindHandler:(void (^)(GWItem *))handler
{
  OutdatedKindHandler = [handler copy];
}

/* The kind the orders go by: kept for the item's life, so that an order
 * made with it stays searchable.  An order asks it of every item of a
 * folder, so no file is opened for it: a listed file that nothing read
 * yet goes by what the listing knows (S-CORE-132). */
- (unsigned char)kindCode
{
  if ((StateOf(self) & StateKind) != 0) {
    return _kindCode;
  }
  NSRecursiveLock *lock = LockOf(self);
  [lock lock];
  if ((StateOf(self) & StateKind) == 0) {
    BOOL guessed = NO;
    _kindCode = [self kindReading:(_hints & HintListed) == 0 ? KindReadsFile : KindReadsAttributes
                          guessed:&guessed];
    Mark(self, guessed ? (StateKind | StateKindGuessed) : StateKind);
  }
  [lock unlock];
  return _kindCode;
}

/* The kind as the file itself tells it, read where it has to be.  Where
 * an order already went by another one, the item is reported: whoever
 * keeps it in an order replaces it by -copyWithSettledKind. */
- (unsigned char)settledKindCode
{
  unsigned state = StateOf(self);
  if ((state & StateKind) != 0 && (state & StateKindGuessed) == 0) {
    return _kindCode;
  }
  BOOL guessed = NO, report = NO;
  NSRecursiveLock *lock = LockOf(self);
  [lock lock];
  unsigned char code = [self kindReading:KindReadsFile guessed:&guessed];
  state = StateOf(self);
  if ((state & StateKind) == 0) {
    _kindCode = code;
    Mark(self, StateKind);
  }
  else if ((state & StateKindGuessed) != 0 && code == _kindCode) {
    __atomic_fetch_and(&_state, (unsigned short)~StateKindGuessed, __ATOMIC_SEQ_CST);
  }
  else if ((state & (StateKindGuessed | StateKindOutdated)) == StateKindGuessed) {
    Mark(self, StateKindOutdated);
    report = YES;
  }
  [lock unlock];
  if (report && OutdatedKindHandler != nil) {
    OutdatedKindHandler(self);
  }
  return code;
}

- (BOOL)kindIsOutdated
{
  return (StateOf(self) & StateKindOutdated) != 0;
}

- (GWItem *)copyWithSettledKind
{
  NSRecursiveLock *lock = LockOf(self);
  [lock lock];
  unsigned char code = [self settledKindCode];
  GWItem *copy = [[GWItem alloc] init];
  copy->_name = _name;
  copy->_folder = _folder;
  copy->_inode = _inode;
  copy->_path = _path;
  copy->_identity = _identity;
  copy->_finderBits = _finderBits;
  copy->_kindOfEntry = _kindOfEntry;
  copy->_hints = _hints;
  copy->_linkTarget = _linkTarget;
  copy->_executableRole = _executableRole;
  copy->_classicRole = _classicRole;
  copy->_kindCode = code;
  unsigned state =
      (StateOf(self) & ~(StateKindGuessed | StateKindOutdated | StateLazy)) | StateKind;
  GWItemLazy *lazy = LazyOf(self);
  if (lazy != nil) {
    /* A record of its own: each item changes its record under its own lock. */
    GWItemLazy *other = [[GWItemLazy alloc] init];
    other->size = lazy->size;
    other->blocks = lazy->blocks;
    other->modified = lazy->modified;
    other->changed = lazy->changed;
    other->modifiedNanos = lazy->modifiedNanos;
    other->changedNanos = lazy->changedNanos;
    other->owner = lazy->owner;
    other->mode = lazy->mode;
    other->shown = lazy->shown;
    other->folded = lazy->folded;
    other->foldedFor = lazy->foldedFor;
    other->badge = lazy->badge;
    other->launcherName = lazy->launcherName;
    other->launcherIcon = lazy->launcherIcon;
    copy->_lazy = other;
    state |= StateLazy;
  }
  copy->_modelBits = _modelBits;
  copy->_state = (unsigned short)state;
  [lock unlock];
  return copy;
}

- (NSString *)kindDescription
{
  return GWKindText([self settledKindCode]);
}

- (NSString *)listedKindDescription
{
  unsigned state = StateOf(self);
  if ((state & StateKind) != 0 && (state & StateKindGuessed) == 0) {
    return GWKindText(_kindCode);
  }
  BOOL guessed = NO;
  return GWKindText([self kindReading:KindReadsNothing guessed:&guessed]);
}

#pragma mark - Display name

/* Where the extension of name starts (the index of its period), 0 for a
 * name without one: the last period, when it is neither the first nor the
 * last character, as the toolkit's -pathExtension has it for a name
 * without separators.  Scanned in place, as every sort asks it of every
 * item. */
NSUInteger GWExtensionStart(NSString *name)
{
  unichar stack[256];
  NSUInteger length = [name length];
  if (length < 3 || length > sizeof(stack) / sizeof(*stack)) {
    NSString *extension = [name pathExtension];
    return [extension length] > 0 ? length - [extension length] - 1 : 0;
  }
  [name getCharacters:stack range:NSMakeRange(0, length)];
  if (stack[0] == '~') {
    /* A home folder to the toolkit, which finds no extension in it. */
    return [[name pathExtension] length] > 0 ? length - [[name pathExtension] length] - 1 : 0;
  }
  for (NSUInteger i = length - 1; i > 0; i--) {
    if (stack[i] == '.') {
      return i < length - 1 ? i : 0;
    }
    if (stack[i] == '/') {
      break;
    }
  }
  return 0;
}

- (BOOL)hasApplicationExtension
{
  NSUInteger start = _kindOfEntry == GWItemKindFolder ? GWExtensionStart(_name) : 0;
  return start > 0 && start + 4 == [_name length] && [_name hasSuffix:@".app"];
}

/* Where the shown name ends in the name: its length, or the start of an
 * extension that mode hides. */
- (NSUInteger)shownLengthInMode:(GWExtensionDisplayMode)mode
{
  NSUInteger length = [_name length];
  if (mode == GWExtensionsShowAll) {
    return length;
  }
  NSUInteger start = GWExtensionStart(_name);
  if (start == 0) {
    return length;
  }
  BOOL hide = mode == GWExtensionsHideAll || [self hasApplicationExtension] || self.extensionHidden;
  return hide ? start : length;
}

- (NSString *)displayName
{
  NSUInteger length;
  NSString *name = [self sortNameLength:&length];
  if (length == [name length]) {
    /* The plain case keeps nothing: the name is what is shown. */
    return name;
  }
  GWItemLazy *lazy = [self lazy];
  NSRecursiveLock *lock = LockOf(self);
  [lock lock];
  if (lazy->shown == nil || [lazy->shown length] != length) {
    lazy->shown = [_name substringToIndex:length];
  }
  NSString *shown = lazy->shown;
  [lock unlock];
  return shown;
}

- (NSString *)sortNameLength:(NSUInteger *)length
{
  NSString *launcher = self.launcherName;
  if ([launcher length] > 0) {
    *length = [launcher length];
    return launcher;
  }
  *length = [self shownLengthInMode:[[GWSettings sharedSettings] extensionDisplayMode]];
  return _name;
}

#pragma mark - Decoration

/* The flags tier: the flag word of the information attribute, read once; a value set by the model
 * first wins.  The attribute is read into the stack, and the "._" sidecar
 * (S-ALIAS-002) only when the listing saw one, so an item with neither,
 * as most are, costs one system call and no memory (S-CORE-130). */
- (void)loadFlags
{
  if ((StateOf(self) & StateFlags) != 0) {
    return;
  }
  NSRecursiveLock *lock = LockOf(self);
  [lock lock];
  if ((StateOf(self) & StateFlags) == 0) {
    char buffer[PATH_MAX];
    unsigned char info[FinderInfoSize];
    BOOL link = _kindOfEntry == GWItemKindSymbolicLink;
    NSData *data = nil;
    unsigned bits = 0;
    GWItemReads.flags++;
    ssize_t got = -1;
    BOOL listed = (_hints & HintListed) != 0;
    if (listed && __atomic_load_n(&_folder->_attributeSupport, __ATOMIC_RELAXED) == 1) {
      errno = ENOTSUP;
    }
    else {
      GWItemReads.attributeCalls++;
      got = GWXattrGet([self systemPathInBuffer:buffer], InfoAttribute, info, sizeof(info));
      if (got < 0 && (errno == ENOTSUP || errno == EOPNOTSUPP) && listed && !link &&
          __atomic_load_n(&_folder->_attributeSupport, __ATOMIC_RELAXED) == 0) {
        unsigned char probe[FinderInfoSize];
        ssize_t own = GWXattrGet([_folder->_path fileSystemRepresentation], InfoAttribute, probe,
                                 sizeof(probe));
        int support = own < 0 && (errno == ENOTSUP || errno == EOPNOTSUPP) ? 1 : 2;
        __atomic_store_n(&_folder->_attributeSupport, support, __ATOMIC_RELAXED);
        errno = ENOTSUP;
      }
    }
    if (got < 0 && errno == ERANGE) {
      /* Longer than it should be; its start still counts. */
      data = GWReadExtendedAttribute(self.path, GWFinderInfoName);
    }
    else if (got >= (link ? LinkInfoSize : FinderInfoSize)) {
      data = [NSData dataWithBytes:info length:(NSUInteger)got];
    }
    if (data != nil && !link && [data length] >= FinderInfoSize) {
      bits |= BitAttributeFound;
    }
    /* A link has no sidecar of its own. */
    if (!link && (bits & BitAttributeFound) == 0) {
      data = nil;
      if ((_hints & (HintListed | HintSidecar)) != HintListed) {
        GWItemReads.sidecars++;
        data = GWReadFinderInfo(self.path);
      }
    }
    if ([data length] >= LinkInfoSize) {
      unsigned flags = GWFinderFlagsOf(data);
      bits |= (flags & GWFinderFlagLabelMask) >> 1;
      bits |= (flags & GWFinderFlagNameLocked) != 0 ? BitNameLocked : 0;
      bits |= (flags & GWFinderFlagExtensionHidden) != 0 ? BitExtensionHidden : 0;
      bits |= (flags & GWFinderFlagInvisible) != 0 ? BitInvisible : 0;
      bits |= (_kindOfEntry == GWItemKindFile && (flags & GWFinderFlagIsAlias) != 0) ? BitAlias : 0;
      bits |= (flags & GWFinderFlagHasCustomIcon) != 0 ? BitCustomIcon : 0;
      bits |= (flags & GWFinderFlagHasBundle) != 0 ? BitBundle : 0;
      NSPoint place;
      bits |= GWFinderInfoLocation(data, &place) ? BitOwnPosition : 0;
    }
    _finderBits = (unsigned short)bits;
    Mark(self, StateFlags);
  }
  [lock unlock];
}

/* Whether reading the file may stall. */
- (BOOL)mayStall
{
  return (_hints & HintListed) != 0 ? [_folder mayStall] : [GWStallGuard mayStallAtPath:self.path];
}

- (GWClassicRole)classicRole
{
  if ((StateOf(self) & StateClassic) != 0) {
    return (GWClassicRole)_classicRole;
  }
  GWClassicRole role = GWClassicRoleNone;
  if (_kindOfEntry == GWItemKindFile && KindOfName(_name) == 0) {
    /* A classic file says so in its information record, which is in the
     * attribute, a sidecar or the folder's helper folder.  The listing saw
     * whether the last two are there and the flags tier read the first, so
     * a file with none of them, as most are, is settled without a read. */
    [self loadFlags];
    BOOL none = (_hints & (HintListed | HintSidecar)) == HintListed && !_folder.hasClassicHelpers &&
                (_finderBits & BitAttributeFound) == 0;
    if (!none && ![self mayStall]) {
      GWItemReads.classic++;
      role = GWClassicRoleOfFile(self.path);
    }
  }
  NSRecursiveLock *lock = LockOf(self);
  [lock lock];
  _classicRole = (unsigned char)role;
  Mark(self, StateClassic);
  [lock unlock];
  return role;
}

- (GWExecutableRole)executableRole
{
  if ((StateOf(self) & StateRole) != 0) {
    return (GWExecutableRole)_executableRole;
  }
  NSRecursiveLock *lock = LockOf(self);
  [lock lock];
  if ((StateOf(self) & StateRole) == 0) {
    GWExecutableRole role = GWExecutableRoleNone;
    /* Only files that no name explains are read: a picture or a text file
     * named so is never an ELF file worth telling apart.  A share that can
     * stall is not read at all. */
    if (_kindOfEntry == GWItemKindFile && KindOfName(_name) == 0) {
      GWItemLazy *lazy = [self loadAttributes];
      if (S_ISREG(lazy->mode) && lazy->size >= 52 && ![self mayStall]) {
        GWItemReads.headers++;
        role = GWExecutableRoleOfFile(self.path);
      }
    }
    _executableRole = (unsigned char)role;
    Mark(self, StateRole);
  }
  [lock unlock];
  return (GWExecutableRole)_executableRole;
}

+ (void)setLauncherDecorator:(void (^)(GWItem *))decorator
{
  LauncherDecorator = [decorator copy];
}

- (BOOL)decorationLoaded
{
  return (StateOf(self) & StateDecoration) != 0;
}

/* The full tier, on any thread (S-CORE-027): after it every getter answers
 * from memory, so views draw without reading. */
- (void)loadDecoration
{
  if ((StateOf(self) & StateDecoration) != 0) {
    return;
  }
  NSRecursiveLock *lock = LockOf(self);
  [lock lock];
  if ((StateOf(self) & StateDecoration) == 0) {
    [self loadFlags];
    /* Reading metadata makes the item one the model compares on reload. */
    [self loadAttributes];
    if (LauncherDecorator != nil && _kindOfEntry == GWItemKindFile &&
        [[_name pathExtension] isEqualToString:@"desktop"]) {
      LauncherDecorator(self);
    }
    /* The roles and the kind text too (S-SHELL-116). */
    [self executableRole];
    [self classicRole];
    [self settledKindCode];
    (void)self.path;
    Mark(self, StateDecoration);
  }
  [lock unlock];
}

- (BOOL)hasCustomIcon
{
  [self loadFlags];
  return (_finderBits & BitCustomIcon) != 0;
}

- (BOOL)isPackage
{
  if (_kindOfEntry != GWItemKindFolder) {
    return NO;
  }
  [self loadFlags];
  return (_finderBits & BitBundle) != 0 || GWNameIsPackage(_name);
}

- (BOOL)isAlias
{
  if (_kindOfEntry == GWItemKindSymbolicLink) {
    return YES;
  }
  [self loadFlags];
  return (_finderBits & BitAlias) != 0;
}

- (void)setFinderBits:(unsigned)bits on:(BOOL)on
{
  [self loadFlags];
  _finderBits = (unsigned short)(on ? (_finderBits | bits) : (_finderBits & ~bits));
}

- (GWLabel)label
{
  [self loadFlags];
  return (GWLabel)(_finderBits & BitLabelMask);
}

- (void)setLabel:(GWLabel)label
{
  [self loadFlags];
  _finderBits = (unsigned short)((_finderBits & ~BitLabelMask) | ((unsigned)label & BitLabelMask));
}

- (BOOL)nameLocked
{
  [self loadFlags];
  return (_finderBits & BitNameLocked) != 0;
}

- (void)setNameLocked:(BOOL)nameLocked
{
  [self setFinderBits:BitNameLocked on:nameLocked];
}

- (BOOL)extensionHidden
{
  [self loadFlags];
  return (_finderBits & BitExtensionHidden) != 0;
}

- (void)setExtensionHidden:(BOOL)extensionHidden
{
  [self setFinderBits:BitExtensionHidden on:extensionHidden];
}

- (BOOL)invisible
{
  [self loadFlags];
  return (_finderBits & BitInvisible) != 0;
}

- (void)setInvisible:(BOOL)invisible
{
  [self setFinderBits:BitInvisible on:invisible];
}

#pragma mark - What the model and the launcher give

- (BOOL)cut
{
  return (_modelBits & ModelCut) != 0;
}

- (void)setCut:(BOOL)cut
{
  _modelBits = (unsigned char)(cut ? (_modelBits | ModelCut) : (_modelBits & ~ModelCut));
}

- (BOOL)busy
{
  return (_modelBits & ModelBusy) != 0;
}

- (void)setBusy:(BOOL)busy
{
  _modelBits = (unsigned char)(busy ? (_modelBits | ModelBusy) : (_modelBits & ~ModelBusy));
}

- (BOOL)dimmed
{
  return _modelBits != 0;
}

/* The strings below live in the part only a looked-at item has; they are
 * read and set under the item's lock, as the launcher's are set by the
 * worker that decorates. */
- (NSString *)lazyString:(NSString *__strong *)field
{
  NSRecursiveLock *lock = LockOf(self);
  [lock lock];
  NSString *value = *field;
  [lock unlock];
  return value;
}

- (void)setLazyString:(NSString *__strong *)field to:(NSString *)value
{
  NSRecursiveLock *lock = LockOf(self);
  [lock lock];
  *field = [value copy];
  [lock unlock];
}

- (NSString *)badge
{
  GWItemLazy *lazy = LazyOf(self);
  return lazy != nil ? [self lazyString:&lazy->badge] : nil;
}

- (void)setBadge:(NSString *)badge
{
  if (badge != nil || LazyOf(self) != nil) {
    [self setLazyString:&[self lazy]->badge to:badge];
  }
}

- (NSString *)launcherName
{
  return (StateOf(self) & StateLauncher) != 0 ? [self lazyString:&_lazy->launcherName] : nil;
}

- (void)setLauncherName:(NSString *)launcherName
{
  if (launcherName != nil || (StateOf(self) & StateLauncher) != 0) {
    [self setLazyString:&[self lazy]->launcherName to:launcherName];
    Mark(self, StateLauncher);
  }
}

- (NSString *)launcherIcon
{
  return (StateOf(self) & StateLauncher) != 0 ? [self lazyString:&_lazy->launcherIcon] : nil;
}

- (void)setLauncherIcon:(NSString *)launcherIcon
{
  if (launcherIcon != nil || (StateOf(self) & StateLauncher) != 0) {
    [self setLazyString:&[self lazy]->launcherIcon to:launcherIcon];
    Mark(self, StateLauncher);
  }
}

#pragma mark - Model support

- (BOOL)isStaleComparedTo:(GWItem *)fresh
{
  unsigned state = StateOf(self);
  /* A sidecar or the classic helpers came or went: what was read without
   * them, or will be, no longer holds. */
  if ((_hints & HintListed) != 0 && (fresh->_hints & HintListed) != 0 &&
      (((_hints ^ fresh->_hints) & HintSidecar) != 0 ||
       _folder.hasClassicHelpers != fresh->_folder.hasClassicHelpers)) {
    return YES;
  }
  /* The flags are compared as read: an item nobody took the attributes of
   * still shows a label another program gave it. */
  if ((state & StateFlags) != 0) {
    [fresh loadFlags];
    if (_finderBits != fresh->_finderBits) {
      return YES;
    }
  }
  if ((state & StateAttributes) == 0) {
    return NO;
  }
  GWItemLazy *mine = _lazy, *theirs = [fresh loadAttributes];
  /* The change time moves with extended attributes too (S-CORE-036). */
  return mine->modified != theirs->modified || mine->modifiedNanos != theirs->modifiedNanos ||
         mine->changed != theirs->changed || mine->changedNanos != theirs->changedNanos ||
         mine->size != theirs->size;
}

- (BOOL)wasModifiedAfter:(NSDate *)date
{
  GWItemLazy *lazy = [self loadAttributes];
  return (NSTimeInterval)lazy->modified + (NSTimeInterval)lazy->modifiedNanos / 1e9 >
         [date timeIntervalSince1970];
}

- (BOOL)flagsLoaded
{
  return (StateOf(self) & StateFlags) != 0;
}

- (BOOL)hasOwnPosition
{
  [self loadFlags];
  return (_finderBits & BitOwnPosition) != 0;
}

- (BOOL)attributesLoaded
{
  return (StateOf(self) & StateAttributes) != 0;
}

- (NSString *)folderPath
{
  return _folder->_path;
}

- (NSString *)foldedDisplayName
{
  NSString *shown = self.displayName;
  if (GWNameIsFolded(shown)) {
    /* Most names are their own folded form: nothing is kept for those. */
    return shown;
  }
  GWItemLazy *lazy = [self lazy];
  NSRecursiveLock *lock = LockOf(self);
  [lock lock];
  if (lazy->folded == nil || lazy->foldedFor != shown) {
    lazy->folded = GWFoldedName(shown);
    lazy->foldedFor = shown;
  }
  NSString *folded = lazy->folded;
  [lock unlock];
  return folded;
}

- (NSComparisonResult)compareDisplayName:(GWItem *)other
{
  return GWCompareNames(self.displayName, other.displayName);
}

- (void)copyModelDecorationTo:(GWItem *)other
{
  other.badge = self.badge;
  other->_modelBits = _modelBits;
}

@end
