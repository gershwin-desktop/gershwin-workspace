/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* S-EXT-025: badges are asked for while icons are drawn, so the Git
 * extension looks for working trees off the main thread.  S-EXT-029: its
 * emblem is the shipping application's, a translucent black disc with a
 * branch cut out, no color of its own, measured in its pixels. */

#import "GWGitExtension.h"
#import "Testing.h"

@interface Host : NSObject <GWExtensionHost> {
@public
  int changes;
}
@end

@implementation Host
- (void)extensionOpenFolder:(NSString *)path
{
}
- (void)extensionCopyPaths:(NSArray *)paths toFolder:(NSString *)folder
{
}
- (void)extensionShowError:(NSString *)message title:(NSString *)title
{
}
- (BOOL)extensionOpenURL:(NSURL *)url
{
  return NO;
}
- (void)extensionOpenTerminalAtFolder:(NSString *)path
{
}
- (void)extensionBadgesDidChange
{
  changes++;
}
@end

/* The alpha of a pixel of rep, rows from the top. */
static CGFloat Alpha(NSBitmapImageRep *rep, NSInteger x, NSInteger y)
{
  NSUInteger pixel[4] = { 0 };
  [rep getPixel:pixel atX:x y:y];
  return pixel[3] / 255.0;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *repo = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_GitBadge-%d", getpid()]];
  [[NSFileManager defaultManager]
            createDirectoryAtPath:[repo stringByAppendingPathComponent:@".git"]
      withIntermediateDirectories:YES
                       attributes:nil
                            error:NULL];
  Host *host = [[Host alloc] init];
  GWGitExtension *git = [[GWGitExtension alloc] init];
  [git extensionDidLoadWithHost:host];

  START_SET("S-EXT-025 a badge never waits for the disk")
  PASS([git extensionEmblemForPath:repo side:23] == nil, "nothing is known at the first asking");
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:10];
  while (host->changes == 0 && [limit timeIntervalSinceNow] > 0) {
    [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.02]];
  }
  PASS(host->changes == 1, "the icons are drawn again once the tree is found");
  NSImage *emblem = [git extensionEmblemForPath:repo side:23];
  PASS(emblem != nil && NSEqualSizes([emblem size], NSMakeSize(23, 23)),
       "then the tree's top wears an emblem of the side asked for");
  PASS(![git respondsToSelector:@selector(extensionBadgeImageForPath:)] ||
           [git extensionBadgeImageForPath:repo] == nil,
       "and no picture in the lower right corner, which the old application never drew");

  /* What was learned of paths is not kept without end. */
  NSMutableDictionary *tops = [git valueForKey:@"_tops"];
  for (int i = 0; i < 5000; i++) {
    [tops setObject:@[ @NO, [NSDate distantPast] ]
             forKey:[NSString stringWithFormat:@"/nowhere/file%d", i]];
  }
  [git performSelector:@selector(lookedAt:) withObject:@{@"/nowhere/last" : @NO}];
  PASS([tops count] < 100 && [tops objectForKey:repo] != nil &&
           [tops objectForKey:@"/nowhere/last"] != nil,
       "beyond 4096 paths the answers too old to use are forgotten, a tree's never (%lu kept)",
       (unsigned long)[tops count]);
  END_SET("S-EXT-025 a badge never waits for the disk")

  START_SET("S-EXT-029 the emblem's pixels")
  /* At 44 points, the side of the emblem on a 92 point icon. */
  NSImage *image = GWGitEmblemImage(44);
  NSBitmapImageRep *rep = (NSBitmapImageRep *)[[image representations] firstObject];
  PASS([rep isKindOfClass:[NSBitmapImageRep class]] && [rep pixelsWide] == 44,
       "it is drawn pixel for pixel at its side");
  NSUInteger colored = 0;
  for (NSInteger y = 0; y < 44; y++) {
    for (NSInteger x = 0; x < 44; x++) {
      NSUInteger pixel[4] = { 0 };
      [rep getPixel:pixel atX:x y:y];
      colored += pixel[0] + pixel[1] + pixel[2] > 0 ? 1 : 0;
    }
  }
  PASS(colored == 0, "it is black throughout, a shade of the folder under it");
  CGFloat top = Alpha(rep, 30, 10);
  CGFloat bottom = Alpha(rep, 30, 36);
  NSLog(@"alpha near the top %.3f, near the bottom %.3f", top, bottom);
  PASS(top > 0.12 && top < 0.17 && bottom > 0.16 && bottom < 0.2 && bottom > top,
       "the disc darkens by about a seventh at the top and a sixth at the bottom");
  PASS(Alpha(rep, 1, 1) == 0 && Alpha(rep, 42, 42) == 0 && Alpha(rep, 0, 2) == 0,
       "outside the disc nothing is drawn");
  /* The measured branch: the trunk 3 points left of the center from a
   * quarter above it to the lower dot a quarter below, the right dot 8
   * points right of the center, the diagonal through both up to the left. */
  PASS(Alpha(rep, 19, 26) == 0 && Alpha(rep, 19, 32) == 0,
       "the trunk and the lower dot are cut out");
  PASS(Alpha(rep, 30, 22) == 0, "the right dot is cut out");
  PASS(Alpha(rep, 13, 5) == 0 && Alpha(rep, 22, 14) == 0, "the line up to the left is cut out");
  PASS(Alpha(rep, 12, 26) > 0.1 && Alpha(rep, 26, 30) > 0.1 && Alpha(rep, 30, 14) > 0.1,
       "around the branch the disc is shaded");
  END_SET("S-EXT-029 the emblem's pixels")

  [[NSFileManager defaultManager] removeItemAtPath:repo error:NULL];
  [git release];
  [host release];
  [pool release];
  return 0;
}
