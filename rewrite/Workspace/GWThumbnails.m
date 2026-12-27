/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWThumbnails.h"
#import "GWImageDrawing.h"
#import "GWPreviewPlugIns.h"
#include <png.h>
#include <setjmp.h>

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

@interface GWThumbnails ()
+ (instancetype)shared;
+ (NSBitmapImageRep *)reducedCoverArtOfPath:(NSString *)path pixels:(NSUInteger)box;
+ (NSBitmapImageRep *)reducedPlugInImageOfPath:(NSString *)path pixels:(NSUInteger)box;
- (NSImage *)imageForItem:(GWItem *)item size:(CGFloat)size;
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
  GWBoundedCache *_pictures; /* stamp key -> NSImage, or NSNull for none */
  GWBoundedCache *_squares;  /* stamp key + size -> NSImage */
  NSMutableSet *_requested;  /* stamp keys being made */
  NSTimer *_refresh;
  /* Shared with the workers, under @synchronized(self). */
  NSMutableDictionary *_queues; /* folder -> NSMutableArray of @[key, path] */
  NSMutableSet *_busyFolders;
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
  _pictures = [[GWBoundedCache alloc] initWithCountLimit:KeptPictures totalCostLimit:KeptBytes];
  _squares = [[GWBoundedCache alloc] initWithCountLimit:KeptSquares totalCostLimit:KeptBytes];
  _requested = [NSMutableSet set];
  _queues = [NSMutableDictionary dictionary];
  _busyFolders = [NSMutableSet set];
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
    [self refreshWindows:nil];
  }
}

#pragma mark - Requests (main thread)

- (NSImage *)imageForItem:(GWItem *)item size:(CGFloat)size
{
  NSString *extension = [[item.name pathExtension] lowercaseString];
  /* Pictures, audio for its embedded cover art, and the types an outside
   * previewer serves (S-LOOK-303). */
  if (![_extensions containsObject:extension] &&
      GWPreviewKindOfExtension(extension) != GWPreviewKindAudio &&
      [GWPreviewPlugIns plugInForExtension:extension] == nil) {
    return nil;
  }
  NSString *key = [self keyOfItem:item];
  id picture = [_pictures objectForKey:key];
  if (picture == nil) {
    if (![_requested containsObject:key]) {
      [_requested addObject:key];
      [self enqueue:item.path key:key];
    }
    return nil;
  }
  if (picture == [NSNull null]) {
    return nil;
  }
  NSString *squareKey = [NSString stringWithFormat:@"%@|%d", key, (int)size];
  NSImage *square = [_squares objectForKey:squareKey];
  if (square == nil) {
    square = [self squareOf:picture size:size];
    [_squares setObject:square forKey:squareKey cost:BytesOfImage(square)];
  }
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
  return GWImageByDrawing(NSMakeSize(size, size), ^{
    GWDrawImageUpright(picture,
                       NSMakeRect((size - fitted.width) / 2, (size - fitted.height) / 2,
                                  fitted.width, fitted.height),
                       1.0);
  });
}

- (void)enqueue:(NSString *)path key:(NSString *)key
{
  NSString *folder = [path stringByDeletingLastPathComponent];
  BOOL start = NO;
  @synchronized(self) {
    NSMutableArray *queue = [_queues objectForKey:folder];
    if (queue == nil) {
      queue = [NSMutableArray array];
      [_queues setObject:queue forKey:folder];
    }
    [queue addObject:@[ key, path ]];
    /* One worker per folder; a busy folder's worker takes the new request
     * after the ones it has (S-LOOK-406). */
    if (![_busyFolders containsObject:folder]) {
      [_busyFolders addObject:folder];
      start = YES;
    }
  }
  if (start) {
    [NSThread detachNewThreadSelector:@selector(work:) toTarget:self withObject:folder];
  }
}

- (void)deliver:(NSArray *)results
{
  for (NSArray *result in results) {
    id picture = [result objectAtIndex:1];
    [_pictures setObject:picture
                  forKey:[result objectAtIndex:0]
                    cost:picture == [NSNull null] ? 0 : BytesOfImage(picture)];
    /* Asked for again once it is dropped. */
    [_requested removeObject:[result objectAtIndex:0]];
  }
  if (_refresh == nil) {
    _refresh = [NSTimer scheduledTimerWithTimeInterval:RefreshDelay
                                                target:self
                                              selector:@selector(refreshWindows:)
                                              userInfo:nil
                                               repeats:NO];
  }
}

- (void)refreshWindows:(NSTimer *)timer
{
  _refresh = nil;
  for (NSWindow *window in [NSApp windows]) {
    if ([window isVisible]) {
      [[window contentView] setNeedsDisplay:YES];
    }
  }
}

#pragma mark - Workers

- (void)work:(NSString *)folder
{
  @autoreleasepool {
    NSMutableArray *results = [NSMutableArray array];
    for (;;) {
      NSArray *request = nil;
      @synchronized(self) {
        NSMutableArray *queue = [_queues objectForKey:folder];
        if ([queue count] > 0) {
          request = [queue firstObject];
          [queue removeObjectAtIndex:0];
        }
        else {
          /* The worker always reports that it finished (S-LOOK-406). */
          [_queues removeObjectForKey:folder];
          [_busyFolders removeObject:folder];
        }
      }
      if (request == nil) {
        break;
      }
      @autoreleasepool {
        NSImage *picture = nil;
        @try {
          picture = [self pictureOfPath:[request objectAtIndex:1]];
        }
        @catch (NSException *e) {
          /* A broken picture never breaks the application (S-LOOK-111). */
          NSLog(@"thumbnail of %@ failed: %@", [request objectAtIndex:1], [e reason]);
        }
        [results addObject:@[ [request objectAtIndex:0], picture ?: [NSNull null] ]];
      }
      if ([results count] >= 32) {
        [self performSelectorOnMainThread:@selector(deliver:)
                               withObject:[results copy]
                            waitUntilDone:NO];
        [results removeAllObjects];
      }
    }
    if ([results count] > 0) {
      [self performSelectorOnMainThread:@selector(deliver:) withObject:results waitUntilDone:NO];
    }
  }
}

- (NSImage *)pictureOfPath:(NSString *)path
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
  NSData *png = [reduced representationUsingType:NSPNGFileType properties:@{}];
  if (png == nil) {
    /* Not retried on every folder open (S-LOOK-405). */
    [store recordFailureForSource:path];
    return nil;
  }
  [store storePNG:png forSource:path kind:GWThumbnailKindThumbnail];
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
  double *sums; /* per target pixel: r, g, b, alpha, count */
} Reducer;

static BOOL ReducerStart(Reducer *r, NSInteger sw, NSInteger sh, NSUInteger box)
{
  /* Never scales up. */
  double scale = MIN(1.0, MIN((double)box / sw, (double)box / sh));
  r->sw = sw;
  r->sh = sh;
  r->tw = MAX(1, (NSInteger)floor(sw * scale + 0.5));
  r->th = MAX(1, (NSInteger)floor(sh * scale + 0.5));
  r->sums = calloc((size_t)(r->tw * r->th * 5), sizeof(double));
  return r->sums != NULL;
}

/* An area average weighted by alpha, so transparent pixels do not darken
 * the edges. */
static void ReducerAddRow(Reducer *r, NSInteger y, const unsigned char *row, NSInteger spp,
                          BOOL alpha, BOOL alphaFirst, BOOL premultiplied)
{
  NSInteger colors = alpha ? spp - 1 : spp;
  double *line = r->sums + (y * r->th / r->sh) * r->tw * 5;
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
    double *t = line + (x * r->tw / r->sw) * 5;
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
  unsigned char *o = [out bitmapData];
  for (NSInteger i = 0; i < tw * th; i++) {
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
    ReducerAddRow(&r, y, row, 4, YES, NO, NO);
  }
  png_destroy_read_struct(&png, &info, NULL);
  free(row);
  return ReducerFinish(&r);
}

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
