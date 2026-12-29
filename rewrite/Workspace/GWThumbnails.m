/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWThumbnails.h"
#import "GWImageAtlas.h"
#import "GWImageDrawing.h"
#import "GWPreviewPlugIns.h"
#include <png.h>
#include <setjmp.h>
#if GW_HAVE_LIBJPEG
#include <jpeglib.h>
#endif

NSString *const GWThumbnailsDidArriveNotification = @"GWThumbnailsDidArriveNotification";
NSString *const GWThumbnailPathsKey = @"GWThumbnailPaths";
NSUInteger GWThumbnailsDecodedRows;

/* Pictures larger than this are not expanded (S-LOOK-404): 60000 by 60000
 * would need gigabytes. */
static const unsigned long long MaxPixels = 40ULL * 1000 * 1000;
static const NSUInteger MaxSide = 20000;
/* A picture whose head gives no size is read only up to this file size. */
static const unsigned long long MaxUnknownBytes = 32ULL * 1024 * 1024;
/* Finished pictures are shown together after this pause (S-LOOK-406). */
static const NSTimeInterval RefreshDelay = 0.1;
/* The pictures and squares kept, the ones used longest ago dropped first: a long session shows
 * pictures without end (S-PLAT-653).  A dropped picture is read again from the store when it is
 * needed. */
static const NSUInteger KeptPictures = 1024, KeptSquares = 1024;
static const NSUInteger KeptBytes = 64 * 1024 * 1024;
/* A full picture is only needed until its squares are made, and again for
 * a square of another size: few are kept. */
static const NSUInteger KeptPictureBytes = 8 * 1024 * 1024;
/* The requests kept waiting; beyond these the ones asked for longest ago
 * are given up, and asked for again when their icons are next drawn. */
static const NSUInteger MostPending = 4096;
static const NSUInteger MostVerdicts = 1024;
/* Pictures a worker has shown and not yet written to the store: showing
 * goes first, and these are a megabyte each at most. */
static const NSUInteger MostUnsaved = 8;
/* The first pictures after a quiet time are shown this soon. */
static const NSTimeInterval FirstRefreshDelay = 0.02;

/* Workers on one folder: all but one processor, which stays with the
 * drawing, and three at most. */
static NSUInteger WorkersPerFolder(void)
{
  static NSUInteger workers;
  if (workers == 0) {
    NSUInteger processors = [[NSProcessInfo processInfo] activeProcessorCount];
    workers = MAX(1, MIN(3, processors > 1 ? processors - 1 : 1));
  }
  return workers;
}

/* The requests that wait, by folder; the one asked for last is taken
 * first, and asking again renews a request.  The caller holds the lock. */
@interface GWThumbnailQueue : NSObject
/* YES when key was not waiting yet. */
- (BOOL)want:(NSString *)key path:(NSString *)path;
/* @[ key, path ] of the newest request below folder, nil for none. */
- (NSArray *)takeNewestInFolder:(NSString *)folder;
- (void)cancel:(NSString *)key path:(NSString *)path;
/* Gives up the oldest requests beyond limit and answers their keys. */
- (NSArray *)dropOldestBeyond:(NSUInteger)limit;
@property (nonatomic, readonly) NSUInteger count;
@end

@implementation GWThumbnailQueue {
  /* Folder -> key -> @[ path, order asked ]. */
  NSMutableDictionary *_folders;
  unsigned long long _asked;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _folders = [NSMutableDictionary dictionary];
  }
  return self;
}

- (BOOL)want:(NSString *)key path:(NSString *)path
{
  NSString *folder = [path stringByDeletingLastPathComponent];
  NSMutableDictionary *waiting = [_folders objectForKey:folder];
  if (waiting == nil) {
    waiting = [NSMutableDictionary dictionary];
    [_folders setObject:waiting forKey:folder];
  }
  BOOL fresh = [waiting objectForKey:key] == nil;
  [waiting setObject:@[ path, @(++_asked) ] forKey:key];
  _count += fresh ? 1 : 0;
  return fresh;
}

- (void)removeKey:(NSString *)key inFolder:(NSString *)folder
{
  NSMutableDictionary *waiting = [_folders objectForKey:folder];
  if ([waiting objectForKey:key] == nil) {
    return;
  }
  [waiting removeObjectForKey:key];
  _count--;
  if ([waiting count] == 0) {
    [_folders removeObjectForKey:folder];
  }
}

- (NSArray *)takeNewestInFolder:(NSString *)folder
{
  NSMutableDictionary *waiting = [_folders objectForKey:folder];
  NSString *newest = nil;
  unsigned long long order = 0;
  for (NSString *key in waiting) {
    unsigned long long asked = [[[waiting objectForKey:key] objectAtIndex:1] unsignedLongLongValue];
    if (asked > order) {
      order = asked;
      newest = key;
    }
  }
  if (newest == nil) {
    return nil;
  }
  NSArray *taken = @[ newest, [[waiting objectForKey:newest] objectAtIndex:0] ];
  [self removeKey:newest inFolder:folder];
  return taken;
}

- (void)cancel:(NSString *)key path:(NSString *)path
{
  [self removeKey:key inFolder:[path stringByDeletingLastPathComponent]];
}

- (NSArray *)dropOldestBeyond:(NSUInteger)limit
{
  if (_count <= limit) {
    return @[];
  }
  /* Rare, so the whole of it is put in order: oldest first. */
  NSMutableArray *all = [NSMutableArray array];
  for (NSString *folder in _folders) {
    NSDictionary *waiting = [_folders objectForKey:folder];
    for (NSString *key in waiting) {
      [all addObject:@[ [[waiting objectForKey:key] objectAtIndex:1], key, folder ]];
    }
  }
  [all sortUsingComparator:^NSComparisonResult(NSArray *a, NSArray *b) {
    return [[a objectAtIndex:0] compare:[b objectAtIndex:0]];
  }];
  /* A quarter more than needed goes, so a long run of asking does not put
   * everything in order for each request. */
  NSUInteger excess = MIN([all count], _count - limit + limit / 4);
  NSMutableArray *dropped = [NSMutableArray array];
  for (NSUInteger i = 0; i < excess; i++) {
    NSArray *entry = [all objectAtIndex:i];
    [self removeKey:[entry objectAtIndex:1] inFolder:[entry objectAtIndex:2]];
    [dropped addObject:[entry objectAtIndex:1]];
  }
  return dropped;
}

@end

@interface GWThumbnails ()
+ (instancetype)shared;
+ (NSBitmapImageRep *)reducedCoverArtOfPath:(NSString *)path pixels:(NSUInteger)box;
+ (NSBitmapImageRep *)reducedPlugInImageOfPath:(NSString *)path pixels:(NSUInteger)box;
- (NSImage *)imageForItem:(GWItem *)item size:(CGFloat)size;
- (void)cancelRequestsForItems:(NSArray *)items;
@end

/* The memory an image's pixels take, the cost of keeping it. */
static NSUInteger BytesOfImage(NSImage *image)
{
  NSImageRep *rep = [[image representations] firstObject];
  return (NSUInteger)MAX([rep pixelsWide], 0) * (NSUInteger)MAX([rep pixelsHigh], 0) * 4;
}

NSImage *GWThumbnailForItem(GWItem *item, CGFloat size)
{
  if (item.kind != GWItemKindFile || ![GWThumbnails enabled]) {
    return nil;
  }
  return [[GWThumbnails shared] imageForItem:item size:size];
}

@implementation GWThumbnails {
  NSSet *_extensions;
  /* Main thread only. */
  GWBoundedCache *_pictures;      /* stamp key -> NSImage, or NSNull for none */
  GWBoundedCache *_squares;       /* stamp key -> side -> NSImage */
  NSMutableDictionary *_wanted;   /* stamp keys being made -> the sides asked for */
  NSMutableDictionary *_verdicts; /* extension as written -> whether it has pictures */
  NSMutableSet *_arrived;         /* paths whose pictures came since the last refresh */
  NSHashTable *_selfRefreshing;   /* views that draw arrived pictures themselves, held weakly */
  NSTimer *_refresh;
  NSTimeInterval _refreshed; /* when the windows were last drawn again for pictures */
  /* Shared with the workers, under @synchronized(_queue). */
  GWThumbnailQueue *_queue;
  NSCountedSet *_workers; /* folder, once per worker on it */
}

+ (void)initialize
{
  if (self == [GWThumbnails class]) {
    /* A change of the setting, through the Preferences or by another
     * program, is read again on the next ask (+enabled). */
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(defaultsChanged:)
                                                 name:GWSettingsDidChangeNotification
                                               object:nil];
    [[NSNotificationCenter defaultCenter] addObserver:self
                                             selector:@selector(defaultsChanged:)
                                                 name:NSUserDefaultsDidChangeNotification
                                               object:nil];
    /* Only the application writes the store; tools and tests read it. */
    [[GWThumbnailStore sharedStore] setWritable:YES];
    /* (T-035) Pictures an earlier build left in the freedesktop layout
     * move in once, in the background (S-LOOK-410). */
    [NSThread detachNewThreadSelector:@selector(migrateEarlierLayout:)
                             toTarget:self
                           withObject:nil];
    /* (S-LOOK-408) The cleanup starts a minute after launch, then daily. */
    [[GWThumbnailStore sharedStore] startCleanupAfter:60 interval:24 * 3600];
  }
}

+ (void)migrateEarlierLayout:(id)unused
{
  @autoreleasepool {
    GWThumbnailStore *store = [GWThumbnailStore sharedStore];
    NSString *marker = [store.folder stringByAppendingPathComponent:@".freedesktop-migrated"];
    if ([[NSFileManager defaultManager] fileExistsAtPath:marker]) {
      return;
    }
    NSString *cache = [NSHomeDirectory() stringByAppendingPathComponent:@".cache/thumbnails"];
    [store migrateFreedesktopFolder:cache];
    [[NSFileManager defaultManager] createDirectoryAtPath:store.folder
                              withIntermediateDirectories:YES
                                               attributes:nil
                                                    error:NULL];
    [[NSData data] writeToFile:marker atomically:NO];
  }
}

+ (instancetype)shared
{
  static GWThumbnails *shared;
  if (shared == nil) {
    shared = [[GWThumbnails alloc] init];
  }
  return shared;
}

/* The setting as last read, or -1 when it must be read again: every icon
 * drawn asks, and the defaults are read only after they changed. */
static volatile int EnabledSetting = -1;

+ (void)defaultsChanged:(NSNotification *)note
{
  EnabledSetting = -1;
}

+ (BOOL)enabled
{
  int enabled = EnabledSetting;
  if (enabled < 0) {
    GWSettingDescription *setting = [GWPreferencesDescriptions descriptionForKey:@"use_thumbnails"];
    enabled = [[GWPreferencesDescriptions valueOf:setting
                                               in:[NSUserDefaults standardUserDefaults]] boolValue]
                  ? 1
                  : 0;
    EnabledSetting = enabled;
  }
  return enabled == 1;
}

- (instancetype)init
{
  self = [super init];
  if (self == nil) {
    return nil;
  }
  NSMutableSet *extensions = [NSMutableSet set];
  for (NSString *type in [NSImage imageFileTypes]) {
    NSString *lower = [type lowercaseString];
    /* Pictures only: a document type the image class also reads is a
     * preview, not a thumbnail (S-LOOK-303). */
    if ([GWSearchKindOfExtension(lower) isEqualToString:@"image"]) {
      [extensions addObject:lower];
    }
  }
  _extensions = extensions;
  _pictures = [[GWBoundedCache alloc] initWithCountLimit:KeptPictures
                                          totalCostLimit:KeptPictureBytes];
  _squares = [[GWBoundedCache alloc] initWithCountLimit:KeptSquares totalCostLimit:KeptBytes];
  _wanted = [NSMutableDictionary dictionary];
  _verdicts = [NSMutableDictionary dictionary];
  _arrived = [NSMutableSet set];
  _queue = [[GWThumbnailQueue alloc] init];
  _workers = [NSCountedSet set];
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(willTerminate:)
                                               name:NSApplicationWillTerminateNotification
                                             object:nil];
  [[NSNotificationCenter defaultCenter] addObserver:self
                                           selector:@selector(settingsChanged:)
                                               name:GWSettingsDidChangeNotification
                                             object:nil];
  return self;
}

- (void)willTerminate:(NSNotification *)note
{
  /* Index changes still waiting are written at quit (S-LOOK-407). */
  [[GWThumbnailStore sharedStore] flush];
}

- (void)settingsChanged:(NSNotification *)note
{
  /* Turning thumbnails on or off changes every window at once (S-LOOK-400). */
  if ([[[note userInfo] objectForKey:GWSettingsKeyKey] isEqual:@"use_thumbnails"]) {
    for (NSWindow *window in [NSApp windows]) {
      if ([window isVisible]) {
        [[window contentView] setNeedsDisplay:YES];
      }
    }
  }
}

#pragma mark - Requests (main thread)

/* Whether a file of this name can have a picture: pictures, audio for its
 * embedded cover art, and the types an outside previewer serves
 * (S-LOOK-303).  Asked for every icon drawn, so answered once per
 * extension as written. */
- (BOOL)makesPictureOfName:(NSString *)name
{
  NSString *written = [name pathExtension];
  NSNumber *verdict = [_verdicts objectForKey:written];
  if (verdict == nil) {
    NSString *extension = [written lowercaseString];
    verdict = @([_extensions containsObject:extension] ||
                GWPreviewKindOfExtension(extension) == GWPreviewKindAudio ||
                [GWPreviewPlugIns plugInForExtension:extension] != nil);
    if ([_verdicts count] >= MostVerdicts) {
      [_verdicts removeAllObjects];
    }
    [_verdicts setObject:verdict forKey:written];
  }
  return [verdict boolValue];
}

- (NSImage *)imageForItem:(GWItem *)item size:(CGFloat)size
{
  if (![self makesPictureOfName:item.name]) {
    return nil;
  }
  NSString *key = [self keyOfItem:item];
  NSNumber *side = @((int)size);
  /* The square first: a picture that was shown is drawn again from its
   * square alone, whether or not its full picture is still kept. */
  NSDictionary *squares = [_squares objectForKey:key];
  NSImage *square = [squares objectForKey:side];
  if (square != nil) {
    return square;
  }
  id picture = [_pictures objectForKey:key];
  if (picture == nil) {
    NSMutableSet *sides = [_wanted objectForKey:key];
    if (sides == nil) {
      sides = [NSMutableSet set];
      [_wanted setObject:sides forKey:key];
    }
    [sides addObject:side];
    /* Asked again while it waits, it moves ahead of the others: what is
     * drawn now is made first (S-LOOK-406). */
    [self want:key path:item.path];
    return nil;
  }
  if (picture == [NSNull null]) {
    return nil;
  }
  return [self keepSquareOf:picture side:side forKey:key];
}

- (NSImage *)keepSquareOf:(NSImage *)picture side:(NSNumber *)side forKey:(NSString *)key
{
  NSImage *square = [self squareOf:picture size:[side intValue]];
  NSMutableDictionary *squares =
      [NSMutableDictionary dictionaryWithDictionary:[_squares objectForKey:key] ?: @{}];
  [squares setObject:square forKey:side];
  NSUInteger cost = 0;
  for (NSImage *kept in [squares objectEnumerator]) {
    cost += BytesOfImage(kept);
  }
  [_squares setObject:squares forKey:key cost:cost];
  return square;
}

/* The item's own stamp: a changed file is a new key (S-LOOK-403). */
- (NSString *)keyOfItem:(GWItem *)item
{
  return [NSString stringWithFormat:@"%@|%.0f|%llu", item.path,
                                    [item.modificationDate timeIntervalSince1970], item.size];
}

/* The picture fitted into a square with its aspect kept, so every caller
 * can draw it where it draws a type icon. */
- (NSImage *)squareOf:(NSImage *)picture size:(CGFloat)size
{
  NSSize own = [picture size];
  CGFloat scale = MIN(size / MAX(own.width, 1), size / MAX(own.height, 1));
  NSSize fitted = NSMakeSize(own.width * scale, own.height * scale);
  /* On a shared page: drawn from there at the cost of a copy, where a
   * picture held as pixels would cost a new offscreen window each time it
   * is drawn (S-LOOK-406). */
  return [GWImageAtlas
      imageOfSize:NSMakeSize(size, size)
        byDrawing:^{
          GWDrawImageUpright(picture,
                             NSMakeRect((size - fitted.width) / 2, (size - fitted.height) / 2,
                                        fitted.width, fitted.height),
                             1.0);
        }];
}

- (void)want:(NSString *)key path:(NSString *)path
{
  NSString *folder = [path stringByDeletingLastPathComponent];
  BOOL start = NO;
  NSArray *dropped = nil;
  @synchronized(_queue) {
    BOOL fresh = [_queue want:key path:path];
    dropped = [_queue dropOldestBeyond:MostPending];
    /* A few workers per folder; a busy folder's workers take the new
     * request before the older ones they have (S-LOOK-406). */
    if (fresh && [_workers countForObject:folder] < WorkersPerFolder()) {
      [_workers addObject:folder];
      start = YES;
    }
  }
  /* Asked for again when it is next drawn. */
  [_wanted removeObjectsForKeys:dropped];
  if (start) {
    [NSThread detachNewThreadSelector:@selector(work:) toTarget:self withObject:folder];
  }
}

+ (void)cancelRequestsForItems:(NSArray *)items
{
  [[self shared] cancelRequestsForItems:items];
}

- (void)cancelRequestsForItems:(NSArray *)items
{
  for (GWItem *item in items) {
    if (item.kind != GWItemKindFile || ![self makesPictureOfName:item.name]) {
      continue;
    }
    NSString *key = [self keyOfItem:item];
    if ([_wanted objectForKey:key] != nil) {
      [_wanted removeObjectForKey:key];
      @synchronized(_queue) {
        [_queue cancel:key path:item.path];
      }
    }
  }
}

/* results: @[ key, picture or NSNull, path (optional) ] each. */
- (void)deliver:(NSArray *)results
{
  for (NSArray *result in results) {
    NSString *key = [result objectAtIndex:0];
    id picture = [result objectAtIndex:1];
    /* Kept a short while for a square of another size; the squares made
     * now are what the views draw from then on. */
    [_pictures setObject:picture
                  forKey:key
                    cost:picture == [NSNull null] ? 0 : BytesOfImage(picture)];
    if (picture != [NSNull null]) {
      for (NSNumber *side in [_wanted objectForKey:key]) {
        [self keepSquareOf:picture side:side forKey:key];
      }
    }
    /* Asked for again once it is dropped. */
    [_wanted removeObjectForKey:key];
    if ([result count] > 2) {
      [_arrived addObject:[result objectAtIndex:2]];
    }
  }
  /* The last of the pictures asked for is not kept waiting for the
   * burst's time. */
  if (_refresh != nil && [_wanted count] == 0) {
    [_refresh invalidate];
    _refresh = nil;
    _refreshed = 0;
  }
  if (_refresh == nil) {
    NSTimeInterval quiet = [NSDate timeIntervalSinceReferenceDate] - _refreshed;
    _refresh = [NSTimer
        scheduledTimerWithTimeInterval:quiet > RefreshDelay || quiet < 0 ? FirstRefreshDelay
                                                                         : RefreshDelay
                                target:self
                              selector:@selector(refreshWindows:)
                              userInfo:nil
                               repeats:NO];
  }
}

- (void)refreshWindows:(NSTimer *)timer
{
  _refresh = nil;
  _refreshed = [NSDate timeIntervalSinceReferenceDate];
  if ([_arrived count] > 0) {
    NSArray *paths = [_arrived allObjects];
    [_arrived removeAllObjects];
    [[NSNotificationCenter defaultCenter] postNotificationName:GWThumbnailsDidArriveNotification
                                                        object:nil
                                                      userInfo:@{ GWThumbnailPathsKey : paths }];
  }
  /* The windows of views that draw the arrived pictures themselves are
   * left to them. */
  NSMutableSet *served = [NSMutableSet set];
  for (NSView *view in _selfRefreshing) {
    if ([view window] != nil) {
      [served addObject:[view window]];
    }
  }
  for (NSWindow *window in [NSApp windows]) {
    if ([window isVisible] && ![served containsObject:window]) {
      [[window contentView] setNeedsDisplay:YES];
    }
  }
}

+ (void)viewDrawsArrivedPicturesItself:(NSView *)view
{
  GWThumbnails *shared = [self shared];
  if (shared->_selfRefreshing == nil) {
    shared->_selfRefreshing = [NSHashTable weakObjectsHashTable];
  }
  [shared->_selfRefreshing addObject:view];
}

#pragma mark - Workers

- (void)work:(NSString *)folder
{
  @autoreleasepool {
    /* Pictures made and shown whose files are still to be written:
     * @[ reduced picture, path ]. */
    NSMutableArray *unsaved = [NSMutableArray array];
    for (;;) {
      NSArray *wish = nil;
      @synchronized(_queue) {
        wish = [_queue takeNewestInFolder:folder];
        if (wish == nil && [unsaved count] == 0) {
          /* The worker always reports that it finished (S-LOOK-406). */
          [_workers removeObject:folder];
          break;
        }
      }
      @autoreleasepool {
        /* The store's files are written when nothing waits to be shown,
         * or when too many wait to be written. */
        if (wish == nil || [unsaved count] >= MostUnsaved) {
          NSArray *oldest = [unsaved objectAtIndex:0];
          [self save:[oldest objectAtIndex:0] ofPath:[oldest objectAtIndex:1]];
          [unsaved removeObjectAtIndex:0];
        }
        if (wish != nil) {
          NSString *key = [wish objectAtIndex:0], *path = [wish objectAtIndex:1];
          NSImage *picture = nil;
          NSBitmapImageRep *made = nil;
          @try {
            picture = [self pictureOfPath:path made:&made];
          }
          @catch (NSException *e) {
            /* A broken picture never breaks the application (S-LOOK-111). */
            NSLog(@"thumbnail of %@ failed: %@", path, [e reason]);
          }
          [self performSelectorOnMainThread:@selector(deliver:)
                                 withObject:@[ @[ key, picture ?: [NSNull null], path ] ]
                              waitUntilDone:NO];
          if (made != nil) {
            [unsaved addObject:@[ made, path ]];
          }
        }
      }
    }
  }
}

- (void)save:(NSBitmapImageRep *)made ofPath:(NSString *)path
{
  @try {
    NSData *png = GWThumbnailPNG(made);
    if (png != nil) {
      [[GWThumbnailStore sharedStore] storePNG:png forSource:path kind:GWThumbnailKindThumbnail];
    }
  }
  @catch (NSException *e) {
    NSLog(@"thumbnail of %@ not stored: %@", path, [e reason]);
  }
}

/* The picture of path from the store, or made now; one made now comes back
 * in made as well, still to be stored. */
- (NSImage *)pictureOfPath:(NSString *)path made:(NSBitmapImageRep **)made
{
  GWThumbnailStore *store = [GWThumbnailStore sharedStore];
  if ([GWThumbnailStore stampOfPath:path] == nil) {
    /* Unreadable: not looked up, stored, or recorded (S-LOOK-403). */
    return nil;
  }
  NSString *stored = [store imagePathForSource:path];
  if (stored != nil) {
    NSBitmapImageRep *rep = [NSBitmapImageRep imageRepWithContentsOfFile:stored];
    return rep != nil ? [self imageWithRep:rep] : nil;
  }
  if ([store hasFailureForSource:path]) {
    return nil;
  }
  NSString *extension = [[path pathExtension] lowercaseString];
  NSBitmapImageRep *reduced;
  if ([_extensions containsObject:extension]) {
    reduced = [GWThumbnails reducedImageOfPath:path pixels:GWThumbnailPixelSize];
  }
  else if (GWPreviewKindOfExtension(extension) == GWPreviewKindAudio) {
    reduced = [GWThumbnails reducedCoverArtOfPath:path pixels:GWThumbnailPixelSize];
  }
  else {
    reduced = [GWThumbnails reducedPlugInImageOfPath:path pixels:GWThumbnailPixelSize];
  }
  if (reduced == nil) {
    /* Not retried on every folder open (S-LOOK-405). */
    [store recordFailureForSource:path];
    return nil;
  }
  *made = reduced;
  return [self imageWithRep:reduced];
}

- (NSImage *)imageWithRep:(NSBitmapImageRep *)rep
{
  NSImage *image = [[NSImage alloc] initWithSize:NSMakeSize([rep pixelsWide], [rep pixelsHigh])];
  [image addRepresentation:rep];
  /* Drawn from its pixels, without an X window of its own (S-PLAT-653). */
  [image setCacheMode:NSImageCacheNever];
  return image;
}

#pragma mark - The store's file

static void PNGAppend(png_structp png, png_bytep bytes, png_size_t length)
{
  [(__bridge NSMutableData *)png_get_io_ptr(png) appendBytes:bytes length:length];
}

static void PNGFlush(png_structp png) {}

/* The PNG of a reduced picture (8-bit RGBA as the reducer makes it) for
 * the store.  Making it, and reading it again, must cost little next to
 * making the picture, so the pixels are stored as they are, not deflated,
 * and without an alpha channel for a picture that has none.  Measured on
 * a photograph of 512 by 384: 1.4 ms to write and 1.1 ms to read 590 KB,
 * where the least effort of deflate took 15 ms and 6 ms for 310 KB and
 * the default effort 56 ms and 6 ms for 320 KB, four fifths of the whole
 * cost of a thumbnail.  nil when rep is not such a bitmap. */
NSData *GWThumbnailPNG(NSBitmapImageRep *rep)
{
  NSInteger w = [rep pixelsWide], h = [rep pixelsHigh], stride = [rep bytesPerRow];
  const unsigned char *pixels = [rep bitmapData];
  if (pixels == NULL || w <= 0 || h <= 0 || [rep bitsPerSample] != 8 ||
      [rep samplesPerPixel] != 4 || [rep isPlanar] || stride < w * 4 ||
      ([rep bitmapFormat] & (NSAlphaFirstBitmapFormat | NSAlphaNonpremultipliedBitmapFormat)) !=
          NSAlphaNonpremultipliedBitmapFormat) {
    return nil;
  }
  BOOL opaque = YES;
  for (NSInteger y = 0; y < h && opaque; y++) {
    const unsigned char *row = pixels + y * stride;
    for (NSInteger x = 0; x < w; x++) {
      if (row[x * 4 + 3] != 0xFF) {
        opaque = NO;
        break;
      }
    }
  }
  NSMutableData *out = [NSMutableData dataWithCapacity:(NSUInteger)(w * h)];
  png_structp png = png_create_write_struct(PNG_LIBPNG_VER_STRING, NULL, NULL, NULL);
  png_infop info = png != NULL ? png_create_info_struct(png) : NULL;
  if (info == NULL || setjmp(png_jmpbuf(png))) {
    png_destroy_write_struct(&png, &info);
    return nil;
  }
  png_set_write_fn(png, (__bridge void *)out, PNGAppend, PNGFlush);
  png_set_compression_level(png, 0);
  png_set_filter(png, PNG_FILTER_TYPE_BASE, PNG_FILTER_NONE);
  png_set_IHDR(png, info, (png_uint_32)w, (png_uint_32)h, 8,
               opaque ? PNG_COLOR_TYPE_RGB : PNG_COLOR_TYPE_RGB_ALPHA, PNG_INTERLACE_NONE,
               PNG_COMPRESSION_TYPE_BASE, PNG_FILTER_TYPE_BASE);
  png_write_info(png, info);
  if (opaque) {
    /* The fourth byte of each pixel is left out. */
    png_set_filler(png, 0, PNG_FILLER_AFTER);
  }
  for (NSInteger y = 0; y < h; y++) {
    png_write_row(png, (png_bytep)(pixels + y * stride));
  }
  png_write_end(png, info);
  png_destroy_write_struct(&png, &info);
  return out;
}

#pragma mark - Reduction

+ (NSBitmapImageRep *)reducedImageOfPath:(NSString *)path pixels:(NSUInteger)box
{
  NSFileHandle *file = GWRegularFileHandle(path);
  if (file == nil) {
    return nil;
  }
  NSData *head = [file readDataOfLength:64 * 1024];
  NSUInteger width = 0, height = 0;
  BOOL sized = GWImageHeadSize(head, &width, &height);
  /* Byte 28 of a PNG is the interlace method of its header. */
  const unsigned char *h = [head bytes];
  if (sized && [head length] > 28 && memcmp(h, "\x89PNG\r\n\x1a\n", 8) == 0 && h[28] == 0) {
    /* Decoded and reduced in pieces, so no size bound is needed. */
    FILE *fp = fdopen(dup([file fileDescriptor]), "rb");
    if (fp == NULL) {
      return nil;
    }
    rewind(fp);
    NSBitmapImageRep *reduced = ReducedPNG(fp, box);
    fclose(fp);
    return reduced;
  }
  if (sized) {
    /* Decided from the head, before anything is expanded (S-LOOK-404). */
    if (width == 0 || height == 0 || width > MaxSide || height > MaxSide ||
        (unsigned long long)width * height > MaxPixels) {
      return nil;
    }
  }
#if GW_HAVE_LIBJPEG
  if (sized && [head length] > 2 && h[0] == 0xFF && h[1] == 0xD8) {
    FILE *fp = fdopen(dup([file fileDescriptor]), "rb");
    if (fp == NULL) {
      return nil;
    }
    rewind(fp);
    BOOL read = NO;
    NSBitmapImageRep *reduced = ReducedJPEG(fp, box, &read);
    fclose(fp);
    if (read) {
      return reduced;
    }
  }
#endif
  else if ([file seekToEndOfFile] > MaxUnknownBytes) {
    return nil;
  }
  [file seekToFileOffset:0];
  NSData *data = [file readDataToEndOfFile];
  NSBitmapImageRep *source = data != nil ? [NSBitmapImageRep imageRepWithData:data] : nil;
  if (source == nil) {
    return nil;
  }
  return [self reduce:source box:box];
}

/* The embedded cover art of an audio file, reduced like a picture
 * (S-LOOK-303); nil when it has none. */
+ (NSBitmapImageRep *)reducedCoverArtOfPath:(NSString *)path pixels:(NSUInteger)box
{
  NSFileHandle *file = GWRegularFileHandle(path);
  NSData *art =
      file != nil ? GWEmbeddedCoverArt([file readDataOfLength:GWCoverArtHeadLength]) : nil;
  NSBitmapImageRep *source = art != nil ? [NSBitmapImageRep imageRepWithData:art] : nil;
  return source != nil ? [self reduce:source box:box] : nil;
}

/* The picture an outside previewer makes of path, reduced like a
 * picture (S-LOOK-303); nil when none serves the type or it fails. */
+ (NSBitmapImageRep *)reducedPlugInImageOfPath:(NSString *)path pixels:(NSUInteger)box
{
  NSImage *image = [GWPreviewPlugIns imageOfPath:path maximumSize:NSMakeSize(box, box)];
  NSData *tiff = [image TIFFRepresentation];
  NSBitmapImageRep *source = tiff != nil ? [NSBitmapImageRep imageRepWithData:tiff] : nil;
  return source != nil ? [self reduce:source box:box] : nil;
}

/* The running area average: one row at a time, so a reader that decodes in
 * pieces never needs the whole bitmap (S-LOOK-404). */
typedef struct {
  NSInteger sw, sh, tw, th;
  /* The target row being summed, -1 before the first. */
  NSInteger row;
  /* One block: the sums of that row (per pixel r, g, b, alpha, count),
   * the same as whole numbers for a source without alpha (r, g, b,
   * count), the target column of every source column, then the finished
   * pixels.  Source rows come top to bottom, so one row of sums is all
   * that is open at a time. */
  double *sums;
  uint64_t *whole;
  int32_t *column;
  unsigned char *pixels;
  /* The open row was summed in whole numbers. */
  BOOL opaque;
} Reducer;

/* A source of sw by sh reduced to tw by th, which is no larger. */
static BOOL ReducerStartTo(Reducer *r, NSInteger sw, NSInteger sh, NSInteger tw, NSInteger th)
{
  r->sw = sw;
  r->sh = sh;
  r->tw = tw;
  r->th = th;
  r->row = -1;
  r->opaque = NO;
  r->sums = calloc(1, (size_t)tw * 5 * sizeof(double) + (size_t)tw * 4 * sizeof(uint64_t) +
                          (size_t)sw * sizeof(int32_t) + (size_t)tw * th * 4);
  if (r->sums == NULL) {
    return NO;
  }
  r->whole = (uint64_t *)(r->sums + tw * 5);
  r->column = (int32_t *)(r->whole + tw * 4);
  r->pixels = (unsigned char *)(r->column + sw);
  for (NSInteger x = 0; x < sw; x++) {
    r->column[x] = (int32_t)(x * tw / sw);
  }
  return YES;
}

/* The open row's sums become its pixels. */
static void ReducerCloseRow(Reducer *r)
{
  unsigned char *o = r->pixels + r->row * r->tw * 4;
  if (r->opaque) {
    for (NSInteger i = 0; i < r->tw; i++) {
      uint64_t *t = r->whole + i * 4;
      unsigned char *q = o + i * 4;
      uint64_t count = t[3];
      if (count == 0) {
        q[0] = q[1] = q[2] = q[3] = 0;
        continue;
      }
      /* The mean, rounded to the nearest. */
      q[0] = (unsigned char)((2 * t[0] + count) / (2 * count));
      q[1] = (unsigned char)((2 * t[1] + count) / (2 * count));
      q[2] = (unsigned char)((2 * t[2] + count) / (2 * count));
      q[3] = 255;
    }
    memset(r->whole, 0, (size_t)r->tw * 4 * sizeof(uint64_t));
    r->opaque = NO;
    return;
  }
  for (NSInteger i = 0; i < r->tw; i++) {
    double *t = r->sums + i * 5;
    double weight = t[3];
    unsigned char *q = o + i * 4;
    if (weight <= 0 || t[4] <= 0) {
      q[0] = q[1] = q[2] = q[3] = 0;
      continue;
    }
    q[0] = (unsigned char)MIN(255.0, t[0] / weight + 0.5);
    q[1] = (unsigned char)MIN(255.0, t[1] / weight + 0.5);
    q[2] = (unsigned char)MIN(255.0, t[2] / weight + 0.5);
    q[3] = (unsigned char)MIN(255.0, 255.0 * weight / t[4] + 0.5);
  }
  memset(r->sums, 0, (size_t)r->tw * 5 * sizeof(double));
}

static BOOL ReducerStart(Reducer *r, NSInteger sw, NSInteger sh, NSUInteger box)
{
  /* Never scales up. */
  double scale = MIN(1.0, MIN((double)box / sw, (double)box / sh));
  return ReducerStartTo(r, sw, sh, MAX(1, (NSInteger)floor(sw * scale + 0.5)),
                        MAX(1, (NSInteger)floor(sh * scale + 0.5)));
}

/* An area average weighted by alpha, so transparent pixels do not darken
 * the edges. */
static void ReducerAddRow(Reducer *r, NSInteger y, const unsigned char *row, NSInteger spp,
                          BOOL alpha, BOOL alphaFirst, BOOL premultiplied)
{
  NSInteger colors = alpha ? spp - 1 : spp;
  GWThumbnailsDecodedRows++;
  NSInteger target = y * r->th / r->sh;
  if (target != r->row) {
    if (r->row >= 0) {
      ReducerCloseRow(r);
    }
    r->row = target;
  }
  const int32_t *column = r->column;
  if (!alpha) {
    /* Most pictures: no weighing, whole numbers. */
    uint64_t *sums = r->whole;
    r->opaque = YES;
    if (colors >= 3) {
      for (NSInteger x = 0; x < r->sw; x++) {
        const unsigned char *p = row + x * spp;
        uint64_t *t = sums + column[x] * 4;
        t[0] += p[0];
        t[1] += p[1];
        t[2] += p[2];
        t[3] += 1;
      }
    }
    else {
      for (NSInteger x = 0; x < r->sw; x++) {
        unsigned char gray = row[x * spp];
        uint64_t *t = sums + column[x] * 4;
        t[0] += gray;
        t[1] += gray;
        t[2] += gray;
        t[3] += 1;
      }
    }
    return;
  }
  double *line = r->sums;
  for (NSInteger x = 0; x < r->sw; x++) {
    const unsigned char *p = row + x * spp;
    const unsigned char *c = alphaFirst && alpha ? p + 1 : p;
    double a = alpha ? (alphaFirst ? p[0] : p[spp - 1]) / 255.0 : 1.0;
    double cr = c[0], cg = colors >= 3 ? c[1] : c[0], cb = colors >= 3 ? c[2] : c[0];
    if (!premultiplied) {
      /* A premultiplied pixel is already weighted by alpha. */
      cr *= a;
      cg *= a;
      cb *= a;
    }
    double *t = line + column[x] * 5;
    t[0] += cr;
    t[1] += cg;
    t[2] += cb;
    t[3] += a;
    t[4] += 1;
  }
}

static NSBitmapImageRep *ReducerFinish(Reducer *r)
{
  NSInteger tw = r->tw, th = r->th;
  NSBitmapImageRep *out =
      [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                              pixelsWide:tw
                                              pixelsHigh:th
                                           bitsPerSample:8
                                         samplesPerPixel:4
                                                hasAlpha:YES
                                                isPlanar:NO
                                          colorSpaceName:NSCalibratedRGBColorSpace
                                            bitmapFormat:NSAlphaNonpremultipliedBitmapFormat
                                             bytesPerRow:tw * 4
                                            bitsPerPixel:32];
  if (r->row >= 0) {
    ReducerCloseRow(r);
  }
  unsigned char *o = [out bitmapData];
  if (o != NULL) {
    memcpy(o, r->pixels, (size_t)tw * th * 4);
  }
  free(r->sums);
  return out;
}

/* A PNG that is not interlaced, read one row at a time with libpng (which
 * the GNUstep image reader itself needs) and reduced as it comes, so a
 * picture of any size needs memory for one row and the result only.  nil
 * when the data is not a readable PNG. */
static NSBitmapImageRep *ReducedPNG(FILE *fp, NSUInteger box)
{
  Reducer r = { 0 };
  png_bytep row = NULL;
  png_structp png = png_create_read_struct(PNG_LIBPNG_VER_STRING, NULL, NULL, NULL);
  png_infop info = png != NULL ? png_create_info_struct(png) : NULL;
  if (info == NULL || setjmp(png_jmpbuf(png))) {
    /* A damaged file stops here; what was gathered is dropped. */
    png_destroy_read_struct(&png, &info, NULL);
    free(row);
    free(r.sums);
    return nil;
  }
  png_init_io(png, fp);
  png_read_info(png, info);
  png_uint_32 w = png_get_image_width(png, info), h = png_get_image_height(png, info);
  /* A picture without transparency is summed in whole numbers. */
  BOOL translucent = (png_get_color_type(png, info) & PNG_COLOR_MASK_ALPHA) != 0 ||
                     png_get_valid(png, info, PNG_INFO_tRNS) != 0;
  /* One layout whatever the file holds: 8-bit RGBA. */
  png_set_expand(png);
  png_set_strip_16(png);
  png_set_gray_to_rgb(png);
  png_set_filler(png, 0xFF, PNG_FILLER_AFTER);
  png_read_update_info(png, info);
  if (w == 0 || h == 0 || w > INT32_MAX / 4 || h > INT32_MAX ||
      png_get_rowbytes(png, info) != (size_t)w * 4 || !ReducerStart(&r, w, h, box)) {
    png_longjmp(png, 1);
  }
  row = malloc((size_t)w * 4);
  if (row == NULL) {
    png_longjmp(png, 1);
  }
  for (png_uint_32 y = 0; y < h; y++) {
    png_read_row(png, row, NULL);
    ReducerAddRow(&r, y, row, 4, translucent, NO, NO);
  }
  png_destroy_read_struct(&png, &info, NULL);
  free(row);
  return ReducerFinish(&r);
}

#if GW_HAVE_LIBJPEG
struct JPEGFailure {
  struct jpeg_error_mgr base;
  jmp_buf jump;
};

static void JPEGFail(j_common_ptr jpeg)
{
  longjmp(((struct JPEGFailure *)jpeg->err)->jump, 1);
}

static void JPEGSayNothing(j_common_ptr jpeg) {}

/* A JPEG decoded by libjpeg (which the GNUstep image reader itself uses)
 * at the smallest of a half, a quarter or an eighth of its size that is
 * still no smaller than the box, row by row, and reduced as it comes: the
 * decoder leaves out the work for detail the thumbnail cannot show, so a
 * photograph of 1600 by 1200 costs a quarter of its full decoding and
 * memory for one row.  The thumbnail's size is that of the whole picture's
 * reduction.  *read is NO when the file's colors are not ones the decoder
 * turns into RGB, and the caller reads it whole instead; nil with *read
 * YES when the data is not a readable JPEG. */
static NSBitmapImageRep *ReducedJPEG(FILE *fp, NSUInteger box, BOOL *read)
{
  struct jpeg_decompress_struct jpeg;
  struct JPEGFailure failure;
  Reducer r = { 0 };
  unsigned char *volatile row = NULL;
  double *volatile sums = NULL;
  *read = YES;
  jpeg.err = jpeg_std_error(&failure.base);
  failure.base.error_exit = JPEGFail;
  failure.base.output_message = JPEGSayNothing;
  if (setjmp(failure.jump)) {
    /* A damaged file stops here; what was gathered is dropped. */
    jpeg_destroy_decompress(&jpeg);
    free(row);
    free(sums);
    return nil;
  }
  jpeg_create_decompress(&jpeg);
  jpeg_stdio_src(&jpeg, fp);
  jpeg_read_header(&jpeg, TRUE);
  if (jpeg.jpeg_color_space == JCS_CMYK || jpeg.jpeg_color_space == JCS_YCCK) {
    *read = NO;
    jpeg_destroy_decompress(&jpeg);
    return nil;
  }
  NSInteger w = jpeg.image_width, h = jpeg.image_height;
  if (w <= 0 || h <= 0) {
    longjmp(failure.jump, 1);
  }
  /* Never scales up, and the size is decided by the whole picture. */
  double scale = MIN(1.0, MIN((double)box / w, (double)box / h));
  NSInteger tw = MAX(1, (NSInteger)floor(w * scale + 0.5));
  NSInteger th = MAX(1, (NSInteger)floor(h * scale + 0.5));
  unsigned int part = 1;
  while (part < 8 && (NSUInteger)MAX(w, h) / (part * 2) >= box) {
    part *= 2;
  }
  jpeg.scale_num = 1;
  jpeg.scale_denom = part;
  jpeg.out_color_space = JCS_RGB;
  if (part > 1) {
    /* Detail that the reduction averages away again. */
    jpeg.do_fancy_upsampling = FALSE;
    jpeg.do_block_smoothing = FALSE;
  }
  jpeg_start_decompress(&jpeg);
  NSInteger sw = jpeg.output_width, sh = jpeg.output_height;
  if (jpeg.output_components != 3 || sw < tw || sh < th || !ReducerStartTo(&r, sw, sh, tw, th)) {
    longjmp(failure.jump, 1);
  }
  sums = r.sums;
  row = malloc((size_t)sw * 3);
  if (row == NULL) {
    longjmp(failure.jump, 1);
  }
  while (jpeg.output_scanline < jpeg.output_height) {
    NSInteger y = jpeg.output_scanline;
    JSAMPROW rows[1] = { row };
    if (jpeg_read_scanlines(&jpeg, rows, 1) == 1) {
      ReducerAddRow(&r, y, row, 3, NO, NO, NO);
    }
  }
  jpeg_finish_decompress(&jpeg);
  jpeg_destroy_decompress(&jpeg);
  free(row);
  return ReducerFinish(&r);
}
#endif

/* An area average weighted by alpha of a decoded bitmap; never scales up
 * (S-LOOK-404). */
+ (NSBitmapImageRep *)reduce:(NSBitmapImageRep *)source box:(NSUInteger)box
{
  NSInteger sw = [source pixelsWide], sh = [source pixelsHigh];
  NSInteger spp = [source samplesPerPixel];
  if (sw <= 0 || sh <= 0 || [source bitsPerSample] != 8 || [source isPlanar] || spp < 1 ||
      spp > 4 || (unsigned long long)sw * sh > MaxPixels) {
    return nil;
  }
  BOOL alpha = [source hasAlpha];
  BOOL alphaFirst = ([source bitmapFormat] & NSAlphaFirstBitmapFormat) != 0;
  BOOL premultiplied = alpha && ([source bitmapFormat] & NSAlphaNonpremultipliedBitmapFormat) == 0;
  const unsigned char *in = [source bitmapData];
  Reducer r;
  if (in == NULL || !ReducerStart(&r, sw, sh, box)) {
    return nil;
  }
  for (NSInteger y = 0; y < sh; y++) {
    ReducerAddRow(&r, y, in + y * [source bytesPerRow], spp, alpha, alphaFirst, premultiplied);
  }
  return ReducerFinish(&r);
}

@end
