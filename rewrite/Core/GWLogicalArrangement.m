/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWLogicalArrangement.h"
#import "GWStallGuard.h"

/* Lengths of S-VIEW-059 to S-VIEW-062. */
static const CGFloat DefaultIconSize = 48;
static const CGFloat ColumnExtra = 44;
static const CGFloat RowExtra = 28;
static const CGFloat Inset = 14;

/* The name terms of S-VIEW-052: a leading dot starts a hidden name, not an
 * extension, so ".profile" has none. */
static NSString *Extension(NSString *lower)
{
  NSRange dot = [lower rangeOfString:@"." options:NSBackwardsSearch];
  if (dot.location == NSNotFound || dot.location == 0) {
    return nil;
  }
  return [lower substringFromIndex:dot.location + 1];
}

static NSString *Stem(NSString *lower)
{
  NSString *extension = Extension(lower);
  return extension == nil ? lower
                          : [lower substringToIndex:[lower length] - [extension length] - 1];
}

static BOOL In(NSString *word, NSString *list)
{
  return word != nil && [[list componentsSeparatedByString:@" "] containsObject:word];
}

static GWLogicalRole FolderRole(NSString *lower)
{
  if ([Extension(lower) isEqualToString:@"app"]) {
    return GWLogicalRoleMainArtifact;
  }
  /* Every dot folder, not only the well-known ones, is tooling the user
   * rarely opens (S-VIEW-053, a fix over the old app). */
  if ([lower hasPrefix:@"."]) {
    return GWLogicalRoleInfrastructure;
  }
  if (In(lower, @"src source sources lib libs include includes library libraries code impl "
                @"implementation")) {
    return GWLogicalRoleSource;
  }
  if (In(lower, @"docs doc documentation manual manuals guide guides reference ref help "
                @"documents")) {
    return GWLogicalRoleDocumentation;
  }
  if (In(lower, @"example examples sample samples demo demos tutorial tutorials")) {
    return GWLogicalRoleExample;
  }
  if (In(lower, @"test tests spec specs fixtures snapshots testing")) {
    return GWLogicalRoleTest;
  }
  if (In(lower, @"asset assets resources images img icons icon fonts sounds audio music themes "
                @"theme templates artwork media")) {
    return GWLogicalRoleAsset;
  }
  if (In(lower, @"util utils utilities tools bin helpers scripts tool")) {
    return GWLogicalRoleUtility;
  }
  return GWLogicalRoleContainer;
}

static GWLogicalRole FileRole(NSString *lower)
{
  NSString *extension = Extension(lower);
  NSString *stem = Stem(lower);
  if (In(extension, @"app exe dmg pkg installer")) {
    return GWLogicalRoleMainArtifact;
  }
  if ([stem isEqualToString:@"readme"] || [stem hasPrefix:@"readme."] ||
      In(stem, @"welcome start start-here getting-started install index about") ||
      [stem hasPrefix:@"install-"]) {
    return GWLogicalRoleEntryPoint;
  }
  if (In(stem, @"license licence copying authors contributors contributing history notice "
               @"copyright")) {
    return GWLogicalRoleProjectMetadata;
  }
  if (In(stem, @"todo changelog changes news release-notes faq credits thanks roadmap "
               @"known-issues")) {
    return GWLogicalRoleEntryNote;
  }
  if ([lower isEqualToString:@"gnumakefile"]) {
    return GWLogicalRoleMainArtifact;
  }
  if (In(lower, @"makefile cmakelists.txt package.json cargo.toml setup.py configure "
                @"configure.ac setup install.sh build.sh build cmake") ||
      In(extension, @"mk cmake") ||
      ([extension isEqualToString:@"sh"] &&
       ([stem hasPrefix:@"build"] || [stem hasPrefix:@"setup"]))) {
    return GWLogicalRoleBuild;
  }
  if ([lower hasPrefix:@"."]) {
    return In(lower, @".env.example .editorconfig .envrc .gitmessage")
               ? GWLogicalRoleProjectMetadata
               : GWLogicalRoleInfrastructure;
  }
  if (In(extension, @"c h m mm cpp cc cxx hpp swift py rb js ts tsx jsx go rs java kt kts scala "
                    @"php pl sh s asm cs m4 y yy l ll xib nib")) {
    return GWLogicalRoleSource;
  }
  if (In(extension, @"md markdown txt rtf pdf html htm tex rst adoc asciidoc info man")) {
    return GWLogicalRoleDocumentation;
  }
  if ([lower hasSuffix:@"_test"] || [lower hasSuffix:@"-test"] || [lower hasSuffix:@".test"] ||
      [extension isEqualToString:@"spec"]) {
    return GWLogicalRoleTest;
  }
  if (In(extension, @"png jpg jpeg gif svg ico tiff bmp webp heic wav mp3 ogg flac aiff otf ttf "
                    @"woff woff2 css scss less json xml yaml yml plist")) {
    return GWLogicalRoleAsset;
  }
  return GWLogicalRoleUnknown;
}

GWLogicalRole GWLogicalRoleOfName(NSString *name, BOOL folder)
{
  NSString *lower = [name lowercaseString];
  return folder ? FolderRole(lower) : FileRole(lower);
}

double GWLogicalImportance(GWLogicalRole role)
{
  static const double weights[] = { 1.0, 1.0, 0.8,  0.8, 0.75, 0.6, 0.55,
                                    0.5, 0.5, 0.45, 0.4, 0.4,  0.3, 0.15 };
  return weights[role];
}

/* How strongly an entry point claims to be the one (S-VIEW-056). */
static double EntryRank(NSString *name)
{
  NSString *lower = [name lowercaseString];
  NSString *stem = Stem(lower);
  NSString *extension = Extension(lower);
  if ([stem isEqualToString:@"readme"]) {
    if (In(extension, @"md markdown")) {
      return 1.0;
    }
    if (extension == nil) {
      return 0.9;
    }
    return [extension isEqualToString:@"txt"] ? 0.8 : 0.6;
  }
  if (In(stem, @"welcome start start-here getting-started index")) {
    return 0.7;
  }
  if ([stem isEqualToString:@"about"] || [stem hasPrefix:@"install"]) {
    return 0.5;
  }
  return 0.0;
}

@interface GWLogicalEntry : NSObject {
@public
  NSString *_name;
  BOOL _folder;
  GWLogicalRole _role;
  double _importance;
  NSInteger _span;
}
@end

@implementation GWLogicalEntry
@end

@implementation GWLogicalArrangement {
  NSMutableDictionary *_places;
  CGFloat _pitch;
  CGFloat _rowPitch;
  NSInteger _columns;
  CGFloat _gridStart;
  NSInteger _row;
}

- (instancetype)initWithNames:(NSArray *)names
                      folders:(NSSet *)folders
                inFolderNamed:(NSString *)folderName
                     iconSize:(CGFloat)iconSize
                        width:(CGFloat)width
                    nameWidth:(GWLogicalNameWidth)nameWidth
{
  self = [super init];
  if (self == nil) {
    return nil;
  }
  _places = [NSMutableDictionary dictionary];
  [self makeGridForIconSize:iconSize > 0 ? iconSize : DefaultIconSize width:width];

  NSMutableArray *entries = [NSMutableArray array];
  NSMutableArray *makefiles = [NSMutableArray array];
  for (NSString *name in names) {
    GWLogicalEntry *entry = [[GWLogicalEntry alloc] init];
    entry->_name = name;
    entry->_folder = [folders containsObject:name];
    entry->_role = GWLogicalRoleOfName(name, entry->_folder);
    entry->_importance = GWLogicalImportance(entry->_role);
    entry->_span = [self spanOfName:name measuredBy:nameWidth];
    [entries addObject:entry];
    if ([[name lowercaseString] isEqualToString:@"gnumakefile"]) {
      [makefiles addObject:name];
    }
  }
  _buildMains = [makefiles copy];

  GWLogicalEntry *entryPoint = [self chooseEntryPointAmong:entries];
  NSString *folderStem = Stem([folderName lowercaseString]);
  NSMutableArray *main = [NSMutableArray array];
  for (GWLogicalEntry *entry in entries) {
    if ([Stem([entry->_name lowercaseString]) isEqualToString:folderStem]) {
      entry->_role = GWLogicalRoleMainArtifact;
      entry->_importance = 1.0;
    }
    if (entry->_role == GWLogicalRoleMainArtifact) {
      [main addObject:entry];
    }
  }
  if ([main count] == 0) {
    for (GWLogicalEntry *entry in entries) {
      if (entry->_role == GWLogicalRoleSource) {
        [main addObject:entry];
        break;
      }
    }
  }
  /* The folder's own name may have made the chosen entry point the main
   * artifact; then it leads the main row instead. */
  if (entryPoint != nil && entryPoint->_role == GWLogicalRoleEntryPoint) {
    _entryPoint = entryPoint->_name;
  }
  else {
    entryPoint = nil;
  }

  NSMutableArray *notes = [NSMutableArray array];
  NSMutableArray *examples = [NSMutableArray array];
  NSMutableArray *rest = [NSMutableArray array];
  for (GWLogicalEntry *entry in entries) {
    if (entry == entryPoint || [main containsObject:entry]) {
      continue;
    }
    if (entry->_role == GWLogicalRoleEntryNote) {
      [notes addObject:entry];
    }
    else if (entry->_role == GWLogicalRoleExample) {
      [examples addObject:entry];
    }
    else {
      [rest addObject:entry];
    }
  }
  [self placeGroup:entryPoint != nil ? @[ entryPoint ] : @[]];
  [self placeGroup:notes];
  [self placeGroup:examples];
  if (_row > 0) {
    _row++;
  }
  [self placeGroup:main];
  [self placeGroup:rest];
  return self;
}

- (NSDictionary *)places
{
  return [_places copy];
}

/* S-VIEW-059: an odd number of columns, so one column is centered on the
 * visible width and a lone item sits in the middle. */
- (void)makeGridForIconSize:(CGFloat)iconSize width:(CGFloat)width
{
  _pitch = iconSize + ColumnExtra;
  _rowPitch = iconSize + RowExtra;
  CGFloat usable = width - 2 * Inset;
  _columns = MAX(1, (NSInteger)floor(usable / _pitch));
  if (_columns % 2 == 0) {
    _columns--;
  }
  _gridStart = Inset + (usable - _columns * _pitch) / 2;
}

/* S-VIEW-060: a long name reserves whole empty columns, an odd number so
 * its icon stays on a column line, instead of widening every column. */
- (NSInteger)spanOfName:(NSString *)name measuredBy:(GWLogicalNameWidth)nameWidth
{
  CGFloat text = nameWidth != nil ? nameWidth(name) : -1;
  text = text >= 0 ? text + 16 : 8 * (CGFloat)[name length] + 24;
  CGFloat gridWidth = _columns * _pitch;
  CGFloat itemWidth = MIN(MAX(_pitch, text + 8), gridWidth);
  NSInteger span = MAX(1, (NSInteger)ceil(itemWidth / _pitch));
  if (span % 2 == 0) {
    span++;
  }
  return MIN(span, _columns);
}

- (GWLogicalEntry *)chooseEntryPointAmong:(NSArray *)entries
{
  GWLogicalEntry *best = nil;
  double bestRank = 0;
  for (GWLogicalEntry *entry in entries) {
    if (entry->_role != GWLogicalRoleEntryPoint) {
      continue;
    }
    double rank = EntryRank(entry->_name);
    if (best == nil || rank > bestRank ||
        (rank == bestRank && [entry->_name compare:best->_name
                                           options:NSLiteralSearch] == NSOrderedAscending)) {
      best = entry;
      bestRank = rank;
    }
  }
  for (GWLogicalEntry *entry in entries) {
    if (entry != best && entry->_role == GWLogicalRoleEntryPoint) {
      entry->_role = GWLogicalRoleDocumentation;
      entry->_importance = GWLogicalImportance(GWLogicalRoleDocumentation);
    }
  }
  return best;
}

/* S-VIEW-061: rows of one kind each, every item of a row as wide as its
 * widest, so the spacing within a row is even. */
- (void)placeGroup:(NSArray *)group
{
  NSArray *ordered =
      [group sortedArrayUsingComparator:^NSComparisonResult(GWLogicalEntry *a, GWLogicalEntry *b) {
        if (a->_folder != b->_folder) {
          return a->_folder ? NSOrderedDescending : NSOrderedAscending;
        }
        if (a->_span != b->_span) {
          return a->_span > b->_span ? NSOrderedAscending : NSOrderedDescending;
        }
        if (a->_importance != b->_importance) {
          return a->_importance > b->_importance ? NSOrderedAscending : NSOrderedDescending;
        }
        return [a->_name compare:b->_name options:NSLiteralSearch];
      }];
  NSUInteger next = 0;
  while (next < [ordered count]) {
    GWLogicalEntry *first = [ordered objectAtIndex:next];
    NSMutableArray *row = [NSMutableArray arrayWithObject:first];
    NSInteger span = first->_span;
    next++;
    while (next < [ordered count]) {
      GWLogicalEntry *candidate = [ordered objectAtIndex:next];
      NSInteger widest = MAX(span, candidate->_span);
      if (candidate->_folder != first->_folder ||
          (NSInteger)([row count] + 1) * widest > _columns) {
        break;
      }
      [row addObject:candidate];
      span = widest;
      next++;
    }
    [self placeRow:row span:span];
  }
}

/* S-VIEW-062: a row is centered; an even one leaves the center column
 * empty so the halves mirror each other. */
- (void)placeRow:(NSArray *)row span:(NSInteger)span
{
  NSInteger count = (NSInteger)[row count];
  NSInteger rowSpan = count * span;
  NSInteger center = (_columns - 1) / 2;
  NSInteger column = rowSpan % 2 == 1 ? center - (rowSpan - 1) / 2 : center - rowSpan / 2;
  CGFloat y = Inset + (_row + 0.5) * _rowPitch;
  for (NSInteger i = 0; i < count; i++) {
    if (rowSpan % 2 == 0 && i == count / 2) {
      column = center + 1;
    }
    CGFloat x = _gridStart + (column + (span - 1) / 2 + 0.5) * _pitch;
    GWLogicalEntry *entry = [row objectAtIndex:i];
    /* Stored as whole points truncated toward zero (S-VIEW-064); shown the
     * same, so a reopened folder looks exactly as arranged. */
    [_places setObject:[NSValue valueWithPoint:NSMakePoint(trunc(x), trunc(y))]
                forKey:entry->_name];
    column += span;
  }
  _row++;
}

+ (BOOL)isSourceCheckout:(NSString *)folder
{
  /* Asked as a window opens; a share that does not answer is no checkout
   * rather than a window that does not open. */
  BOOL directory = NO;
  return GWGuardedFileExists([folder stringByAppendingPathComponent:@".git"], &directory, NULL) &&
         directory;
}

@end
