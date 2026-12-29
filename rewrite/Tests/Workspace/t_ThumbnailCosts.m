/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-LOOK-406: what a thumbnail costs.  The store's file is made without
 * deflating, a JPEG is decoded at a reduced size, a picture that was shown is
 * drawn again from its square alone, the request asked for last is served
 * first, a request can be given up, and a burst of pictures is announced
 * once with its paths.  The checks count work; none measures time. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWThumbnails.h"
#import "Testing.h"

@interface GWThumbnails (Test)
+ (instancetype)shared;
- (NSImage *)imageForItem:(GWItem *)item size:(CGFloat)size;
- (NSString *)keyOfItem:(GWItem *)item;
- (NSImage *)imageWithRep:(NSBitmapImageRep *)rep;
- (void)deliver:(NSArray *)results;
- (void)refreshWindows:(NSTimer *)timer;
@end

@interface GWThumbnailQueue : NSObject
- (BOOL)want:(NSString *)key path:(NSString *)path;
- (NSArray *)takeNewestInFolder:(NSString *)folder;
- (void)cancel:(NSString *)key path:(NSString *)path;
- (NSArray *)dropOldestBeyond:(NSUInteger)limit;
- (NSUInteger)count;
@end

/* A picture of w by h pixels, smooth like a photograph, opaque or not. */
static NSBitmapImageRep *Picture(NSInteger w, NSInteger h, BOOL opaque)
{
  NSBitmapImageRep *rep =
      [[[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                               pixelsWide:w
                                               pixelsHigh:h
                                            bitsPerSample:8
                                          samplesPerPixel:4
                                                 hasAlpha:YES
                                                 isPlanar:NO
                                           colorSpaceName:NSCalibratedRGBColorSpace
                                             bitmapFormat:NSAlphaNonpremultipliedBitmapFormat
                                              bytesPerRow:w * 4
                                             bitsPerPixel:32] autorelease];
  unsigned char *p = [rep bitmapData];
  for (NSInteger y = 0; y < h; y++) {
    for (NSInteger x = 0; x < w; x++) {
      unsigned char *q = p + (y * w + x) * 4;
      q[0] = (unsigned char)(x * 255 / w);
      q[1] = (unsigned char)(y * 255 / h);
      q[2] = (unsigned char)((x + y) * 255 / (w + h));
      q[3] = opaque ? 255 : (unsigned char)(64 + (x + y) * 191 / (w + h));
    }
  }
  return rep;
}

static uint32_t BE32(const unsigned char *b)
{
  return ((uint32_t)b[0] << 24) | ((uint32_t)b[1] << 16) | ((uint32_t)b[2] << 8) | b[3];
}

/* The first byte of the named chunk's data in a PNG, NULL when it has none. */
static const unsigned char *Chunk(NSData *png, const char *type)
{
  const unsigned char *b = [png bytes];
  NSUInteger n = [png length], o = 8;
  while (o + 12 <= n) {
    if (memcmp(b + o + 4, type, 4) == 0) {
      return b + o + 8;
    }
    o += 12 + BE32(b + o);
  }
  return NULL;
}

static GWItem *EmptyPicture(NSString *root, NSString *name)
{
  NSString *path = [root stringByAppendingPathComponent:name];
  [[NSData data] writeToFile:path atomically:NO];
  return [GWItem itemAtPath:path];
}

static NSUInteger Announced;
static NSArray *AnnouncedPaths;

@interface ArrivalWatcher : NSObject
@end

@implementation ArrivalWatcher
- (void)arrived:(NSNotification *)note
{
  Announced++;
  ASSIGN(AnnouncedPaths, [[note userInfo] objectForKey:GWThumbnailPathsKey]);
}
@end

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("S-LOOK-406 what a thumbnail costs")
  if (!StartApplicationServer()) {
    return 1;
  }
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[@"gwthumbcosts-"
                                         stringByAppendingString:[[NSProcessInfo processInfo]
                                                                     globallyUniqueString]]];
  [[NSFileManager defaultManager] createDirectoryAtPath:root
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];

  /* The store's file. */
  NSBitmapImageRep *photo = Picture(512, 384, YES);
  NSData *png = GWThumbnailPNG(photo);
  const unsigned char *header = Chunk(png, "IHDR"), *data = Chunk(png, "IDAT");
  PASS(header != NULL && BE32(header) == 512 && BE32(header + 4) == 384 && header[9] == 2,
       "an opaque picture is stored without an alpha channel")
  /* The top two bits of a deflate stream's second byte name the effort
   * it was made with, 0 for the least; the first block's type, in the two
   * bits above the lowest of the third byte, is 0 for bytes stored as
   * they are. */
  PASS(data != NULL && (data[1] >> 6) == 0 && ((data[2] >> 1) & 3) == 0 &&
           [png length] > 512 * 384 * 3 && [png length] < 512 * 384 * 3 + 4096,
       "its pixels are stored as they are, not deflated (%lu bytes)", (unsigned long)[png length])
  NSBitmapImageRep *back = [NSBitmapImageRep imageRepWithData:png];
  BOOL same = back != nil && [back pixelsWide] == 512 && [back pixelsHigh] == 384;
  for (NSInteger y = 0; same && y < 384; y += 7) {
    for (NSInteger x = 0; x < 512; x += 5) {
      NSUInteger a[5] = { 0 }, b[5] = { 0 };
      [photo getPixel:a atX:x y:y];
      [back getPixel:b atX:x y:y];
      same = same && a[0] == b[0] && a[1] == b[1] && a[2] == b[2];
    }
  }
  PASS(same, "and reads back as the same picture")
  NSBitmapImageRep *glass = Picture(40, 30, NO);
  NSData *clear = GWThumbnailPNG(glass);
  header = Chunk(clear, "IHDR");
  back = clear != nil ? [NSBitmapImageRep imageRepWithData:clear] : nil;
  NSUInteger a[5] = { 0 }, b[5] = { 0 };
  [glass getPixel:a atX:13 y:11];
  [back getPixel:b atX:13 y:11];
  PASS(header != NULL && header[9] == 6 && [back hasAlpha] && a[3] == b[3] && a[3] < 255,
       "a picture with transparency keeps its alpha channel")
  PASS(GWPNGWithText(png, @{ @"GW::Path" : @"/a" }) != nil &&
           [[GWPNGText(GWPNGWithText(png, @{ @"GW::Path" : @"/a" })) objectForKey:@"GW::Path"]
               isEqual:@"/a"],
       "the store writes its facts into such a file (S-LOOK-402)")

  /* A JPEG is decoded at a reduced size. */
  NSString *jpegPath = [root stringByAppendingPathComponent:@"photo.jpg"];
  NSBitmapImageRep *large = Picture(1600, 1200, YES);
  [[large representationUsingType:NSJPEGFileType properties:@{
    NSImageCompressionFactor : @0.9
  }] writeToFile:jpegPath atomically:NO];
  GWThumbnailsDecodedRows = 0;
  NSBitmapImageRep *small = [GWThumbnails reducedImageOfPath:jpegPath pixels:512];
  PASS(small != nil && [small pixelsWide] == 512 && [small pixelsHigh] == 384,
       "a JPEG of 1600 by 1200 becomes a thumbnail of 512 by 384")
#if GW_HAVE_LIBJPEG
  PASS(GWThumbnailsDecodedRows > 0 && GWThumbnailsDecodedRows <= 600,
       "from half its rows, not all 1200 (%lu)", (unsigned long)GWThumbnailsDecodedRows)
#endif
  NSUInteger middle[5] = { 0 }, corner[5] = { 0 };
  [small getPixel:middle atX:256 y:192];
  [small getPixel:corner atX:500 y:10];
  PASS(small != nil && labs((long)middle[0] - 127) < 8 && labs((long)middle[1] - 127) < 8 &&
           corner[0] > 235 && corner[1] < 20 && middle[3] == 255,
       "with the picture's colors where they belong")
  GWThumbnailsDecodedRows = 0;
  NSBitmapImageRep *tiny = [GWThumbnails reducedImageOfPath:jpegPath pixels:100];
  PASS(tiny != nil && [tiny pixelsWide] == 100 && [tiny pixelsHigh] == 75,
       "and one of 100 by 75 for a small box")
#if GW_HAVE_LIBJPEG
  PASS(GWThumbnailsDecodedRows == 150, "from an eighth of its rows (%lu)",
       (unsigned long)GWThumbnailsDecodedRows)
#endif
  NSString *oddPath = [root stringByAppendingPathComponent:@"odd.jpg"];
  [[Picture(1601, 1201, YES) representationUsingType:NSJPEGFileType
                                          properties:@{}] writeToFile:oddPath atomically:NO];
  NSBitmapImageRep *odd = [GWThumbnails reducedImageOfPath:oddPath pixels:512];
  PASS(odd != nil && [odd pixelsWide] == 512 && [odd pixelsHigh] == 384,
       "the thumbnail's size is that of the whole picture's reduction")
  NSString *cutPath = [root stringByAppendingPathComponent:@"cut.jpg"];
  [[[NSData dataWithContentsOfFile:jpegPath] subdataWithRange:NSMakeRange(0, 300)]
      writeToFile:cutPath
       atomically:NO];
  PASS([GWThumbnails reducedImageOfPath:cutPath pixels:512] == nil,
       "a JPEG cut off in its head gives nothing")

  /* The requests that wait. */
  GWThumbnailQueue *queue = [[NSClassFromString(@"GWThumbnailQueue") new] autorelease];
  PASS([queue want:@"a" path:@"/f/a.png"] && [queue want:@"b" path:@"/f/b.png"] &&
           [queue want:@"c" path:@"/f/c.png"] && [queue want:@"x" path:@"/g/x.png"] &&
           [queue count] == 4,
       "requests wait by folder")
  PASS(![queue want:@"a" path:@"/f/a.png"] && [queue count] == 4,
       "asking again for one that waits adds none")
  PASS([[queue takeNewestInFolder:@"/f"] isEqual:(@[ @"a", @"/f/a.png" ])],
       "the one asked for last is taken first: what was drawn again goes ahead")
  PASS([[queue takeNewestInFolder:@"/f"] isEqual:(@[ @"c", @"/f/c.png" ])],
       "then the newest of the others")
  [queue cancel:@"b" path:@"/f/b.png"];
  PASS([queue takeNewestInFolder:@"/f"] == nil && [queue count] == 1,
       "a request given up is not served")
  for (int i = 0; i < 10; i++) {
    [queue want:[NSString stringWithFormat:@"k%d", i]
           path:[NSString stringWithFormat:@"/h/k%d.png", i]];
  }
  NSArray *dropped = [queue dropOldestBeyond:8];
  PASS([queue count] <= 8 && [dropped containsObject:@"x"] && [dropped containsObject:@"k0"] &&
           ![dropped containsObject:@"k9"] && [dropped count] + [queue count] == 11,
       "beyond a bound the requests asked for longest ago are given up (%lu left)",
       (unsigned long)[queue count])
  PASS([[queue dropOldestBeyond:8] count] == 0, "and none within it")

  /* A picture that was shown is drawn from its square. */
  GWThumbnails *thumbnails = [GWThumbnails shared];
  ArrivalWatcher *watcher = [[ArrivalWatcher new] autorelease];
  [[NSNotificationCenter defaultCenter] addObserver:watcher
                                           selector:@selector(arrived:)
                                               name:GWThumbnailsDidArriveNotification
                                             object:nil];
  GWItem *shown = EmptyPicture(root, @"shown.png");
  NSString *key = [thumbnails keyOfItem:shown];
  PASS([thumbnails imageForItem:shown size:48] == nil &&
           [[thumbnails valueForKey:@"_wanted"] objectForKey:key] != nil,
       "a picture not made yet is asked for")
  NSImage *picture = [thumbnails imageWithRep:Picture(64, 48, YES)];
  [thumbnails deliver:@[ @[ key, picture, shown.path ] ]];
  [[thumbnails valueForKey:@"_pictures"] removeAllObjects];
  NSImage *square = [thumbnails imageForItem:shown size:48];
  PASS(square != nil && NSEqualSizes([square size], NSMakeSize(48, 48)) &&
           [(NSDictionary *)[thumbnails valueForKey:@"_wanted"] count] == 0,
       "its square is made when it comes, and drawn with the full picture gone, asking nothing")
  PASS([thumbnails imageForItem:shown size:48] == square, "the same square each time")
  PASS([thumbnails imageForItem:shown size:16] == nil &&
           [[thumbnails valueForKey:@"_wanted"] objectForKey:key] != nil,
       "a square of another size asks for the picture again")
  [thumbnails deliver:@[ @[ key, picture, shown.path ] ]];
  PASS([thumbnails imageForItem:shown size:16] != nil &&
           [thumbnails imageForItem:shown size:48] == square &&
           [[(NSObject *)[thumbnails valueForKey:@"_squares"] valueForKey:@"count"] intValue] == 1,
       "and both sizes are kept as one entry of the picture")

  /* Giving up. */
  GWItem *left = EmptyPicture(root, @"left.png");
  [thumbnails imageForItem:left size:48];
  [GWThumbnails cancelRequestsForItems:@[ left ]];
  PASS([[thumbnails valueForKey:@"_wanted"] objectForKey:[thumbnails keyOfItem:left]] == nil,
       "a request given up is forgotten")
  [thumbnails imageForItem:left size:48];
  PASS([[thumbnails valueForKey:@"_wanted"] objectForKey:[thumbnails keyOfItem:left]] != nil,
       "and asked for again when the item is drawn again")

  /* One announcement for a burst. */
  Announced = 0;
  [thumbnails refreshWindows:nil];
  PASS(Announced == 1 && [AnnouncedPaths isEqual:(@[ shown.path ])],
       "the pictures that came are announced once, with their paths (%lu)",
       (unsigned long)Announced)
  [thumbnails refreshWindows:nil];
  PASS(Announced == 1, "and nothing is announced when none came")

  /* The last picture of a burst is not kept waiting. */
  GWItem *one = EmptyPicture(root, @"one.png"), *two = EmptyPicture(root, @"two.png");
  [GWThumbnails cancelRequestsForItems:@[ left ]];
  [thumbnails refreshWindows:nil];
  [thumbnails imageForItem:one size:48];
  [thumbnails imageForItem:two size:48];
  [thumbnails deliver:@[ @[ [thumbnails keyOfItem:one], picture, one.path ] ]];
  NSTimeInterval between =
      [[(NSTimer *)[thumbnails valueForKey:@"_refresh"] fireDate] timeIntervalSinceNow];
  [thumbnails deliver:@[ @[ [thumbnails keyOfItem:two], picture, two.path ] ]];
  NSTimeInterval last =
      [[(NSTimer *)[thumbnails valueForKey:@"_refresh"] fireDate] timeIntervalSinceNow];
  PASS(between > 0.05 && last < 0.05,
       "pictures that come while others wait are shown with the burst, the last one at once "
       "(%.3f, %.3f)",
       between, last)
  [thumbnails refreshWindows:nil];

  /* Who draws the arrived pictures. */
  NSWindow *plain = [[[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 80, 80)
                                                 styleMask:NSBorderlessWindowMask
                                                   backing:NSBackingStoreBuffered
                                                     defer:NO] autorelease];
  NSWindow *own = [[[NSWindow alloc] initWithContentRect:NSMakeRect(100, 0, 80, 80)
                                               styleMask:NSBorderlessWindowMask
                                                 backing:NSBackingStoreBuffered
                                                   defer:NO] autorelease];
  NSView *inside = [[[NSView alloc] initWithFrame:NSMakeRect(0, 0, 40, 40)] autorelease];
  [[own contentView] addSubview:inside];
  [plain orderFront:nil];
  [own orderFront:nil];
  [plain display];
  [own display];
  [GWThumbnails viewDrawsArrivedPicturesItself:inside];
  [thumbnails deliver:@[ @[ key, picture, shown.path ] ]];
  [thumbnails refreshWindows:nil];
  PASS([[plain contentView] needsDisplay] && ![[own contentView] needsDisplay],
       "a window is drawn again for arrived pictures unless a view in it does that itself")
  [plain orderOut:nil];
  [own orderOut:nil];
  [[NSNotificationCenter defaultCenter] removeObserver:watcher];
  [[NSFileManager defaultManager] removeItemAtPath:root error:NULL];
  END_SET("S-LOOK-406 what a thumbnail costs")
  [pool drain];
  return 0;
}
