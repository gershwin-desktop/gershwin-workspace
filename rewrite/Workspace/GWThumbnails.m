/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWThumbnails.h"

/* Pictures larger than this are not expanded (S-LOOK-404): 60000 by 60000
 * would need gigabytes. */
static const unsigned long long MaxPixels = 40ULL * 1000 * 1000;
static const NSUInteger MaxSide = 20000;
/* A picture whose head gives no size is read only up to this file size. */
static const unsigned long long MaxUnknownBytes = 32ULL * 1024 * 1024;
/* Finished pictures are shown together after this pause (S-LOOK-406). */
static const NSTimeInterval RefreshDelay = 0.1;

@interface GWThumbnails ()
+ (instancetype)shared;
+ (NSBitmapImageRep *)reducedCoverArtOfPath:(NSString *)path pixels:(NSUInteger)box;
- (NSImage *)imageForItem:(GWItem *)item size:(CGFloat)size;
@end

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
  NSMutableDictionary *_pictures; /* stamp key -> NSImage, or NSNull for none */
  NSMutableDictionary *_squares;  /* stamp key + size -> NSImage */
  NSMutableSet *_requested;
  NSTimer *_refresh;
  /* Shared with the workers, under @synchronized(self). */
  NSMutableDictionary *_queues; /* folder -> NSMutableArray of @[key, path] */
  NSMutableSet *_busyFolders;
}

+ (void)initialize
{
  if (self == [GWThumbnails class]) {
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

+ (BOOL)enabled
{
  GWSettingDescription *setting = [GWPreferencesDescriptions descriptionForKey:@"use_thumbnails"];
  return [[GWPreferencesDescriptions valueOf:setting
                                          in:[NSUserDefaults standardUserDefaults]] boolValue];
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
  _pictures = [NSMutableDictionary dictionary];
  _squares = [NSMutableDictionary dictionary];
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
  /* Pictures, and audio for its embedded cover art (S-LOOK-303). */
  if (![_extensions containsObject:extension] &&
      GWPreviewKindOfExtension(extension) != GWPreviewKindAudio) {
    return nil;
  }
  /* The item's own stamp: a changed file is a new key (S-LOOK-403). */
  NSString *key =
      [NSString stringWithFormat:@"%@|%.0f|%llu", item.path,
                                 [item.modificationDate timeIntervalSince1970], item.size];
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
    [_squares setObject:square forKey:squareKey];
  }
  return square;
}

/* The picture fitted into a square with its aspect kept, so every caller
 * can draw it where it draws a type icon. */
- (NSImage *)squareOf:(NSImage *)picture size:(CGFloat)size
{
  NSSize own = [picture size];
  CGFloat scale = MIN(size / MAX(own.width, 1), size / MAX(own.height, 1));
  NSSize fitted = NSMakeSize(own.width * scale, own.height * scale);
  NSImage *square = [[NSImage alloc] initWithSize:NSMakeSize(size, size)];
  [square lockFocus];
  [picture drawInRect:NSMakeRect((size - fitted.width) / 2, (size - fitted.height) / 2,
                                 fitted.width, fitted.height)
             fromRect:NSZeroRect
            operation:NSCompositeSourceOver
             fraction:1.0];
  [square unlockFocus];
  return square;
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
    [_pictures setObject:[result objectAtIndex:1] forKey:[result objectAtIndex:0]];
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
  NSBitmapImageRep *reduced =
      GWPreviewKindOfExtension([[path pathExtension] lowercaseString]) == GWPreviewKindAudio
          ? [GWThumbnails reducedCoverArtOfPath:path pixels:GWThumbnailPixelSize]
          : [GWThumbnails reducedImageOfPath:path pixels:GWThumbnailPixelSize];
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
  if (GWImageHeadSize(head, &width, &height)) {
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

/* An area average weighted by alpha, so transparent pixels do not darken
 * the edges; never scales up (S-LOOK-404). */
+ (NSBitmapImageRep *)reduce:(NSBitmapImageRep *)source box:(NSUInteger)box
{
  NSInteger sw = [source pixelsWide], sh = [source pixelsHigh];
  NSInteger spp = [source samplesPerPixel];
  if (sw <= 0 || sh <= 0 || [source bitsPerSample] != 8 || [source isPlanar] || spp < 1 ||
      spp > 4 || (unsigned long long)sw * sh > MaxPixels) {
    return nil;
  }
  double scale = MIN(1.0, MIN((double)box / sw, (double)box / sh));
  NSInteger tw = MAX(1, (NSInteger)floor(sw * scale + 0.5));
  NSInteger th = MAX(1, (NSInteger)floor(sh * scale + 0.5));
  BOOL alpha = [source hasAlpha];
  BOOL alphaFirst = ([source bitmapFormat] & NSAlphaFirstBitmapFormat) != 0;
  BOOL premultiplied = alpha && ([source bitmapFormat] & NSAlphaNonpremultipliedBitmapFormat) == 0;
  NSInteger colors = alpha ? spp - 1 : spp;
  NSInteger bpr = [source bytesPerRow];
  const unsigned char *in = [source bitmapData];
  double *sums = calloc((size_t)(tw * th * 5), sizeof(double));
  if (sums == NULL || in == NULL) {
    free(sums);
    return nil;
  }
  for (NSInteger y = 0; y < sh; y++) {
    const unsigned char *row = in + y * bpr;
    double *line = sums + (y * th / sh) * tw * 5;
    for (NSInteger x = 0; x < sw; x++) {
      const unsigned char *p = row + x * spp;
      const unsigned char *c = alphaFirst && alpha ? p + 1 : p;
      double a = alpha ? (alphaFirst ? p[0] : p[spp - 1]) / 255.0 : 1.0;
      double r = c[0], g = colors >= 3 ? c[1] : c[0], b = colors >= 3 ? c[2] : c[0];
      if (premultiplied) {
        /* Already weighted by alpha. */
        a = MAX(a, 0.0);
      }
      else {
        r *= a;
        g *= a;
        b *= a;
      }
      double *t = line + (x * tw / sw) * 5;
      t[0] += r;
      t[1] += g;
      t[2] += b;
      t[3] += a;
      t[4] += 1;
    }
  }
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
    double *t = sums + i * 5;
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
  free(sums);
  return out;
}

@end
