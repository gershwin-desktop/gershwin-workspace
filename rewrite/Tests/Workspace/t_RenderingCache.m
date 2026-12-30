/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Renderings kept between starts (S-SHELL-361): what is kept comes back
 * pixel for pixel, and never for a file that has changed, another key or
 * a damaged file. */

#import "GWRenderingCache.h"
#import "Testing.h"

static NSBitmapImageRep *Pixels(unsigned char value)
{
  NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
                                                                  pixelsWide:8
                                                                  pixelsHigh:6
                                                               bitsPerSample:8
                                                             samplesPerPixel:4
                                                                    hasAlpha:YES
                                                                    isPlanar:NO
                                                              colorSpaceName:NSDeviceRGBColorSpace
                                                                 bytesPerRow:0
                                                                bitsPerPixel:0];
  unsigned char *bytes = [rep bitmapData];
  for (NSInteger i = 0; i < [rep bytesPerRow] * 6; i++) {
    bytes[i] = (unsigned char)(value + i);
  }
  [rep setSize:NSMakeSize(4, 3)];
  return rep;
}

static NSArray *KeptFiles(NSString *folder)
{
  return [[NSFileManager defaultManager] contentsOfDirectoryAtPath:folder error:NULL];
}

int main(void)
{
  @autoreleasepool {
    NSFileManager *files = [NSFileManager defaultManager];
    NSString *root = [NSTemporaryDirectory()
        stringByAppendingPathComponent:[[NSProcessInfo processInfo] globallyUniqueString]];
    NSString *folder = [root stringByAppendingPathComponent:@"kept"];
    NSString *source = [root stringByAppendingPathComponent:@"picture"];
    [files createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:NULL];
    [@"first" writeToFile:source atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    GWSetRenderingFolder(folder);

    START_SET("S-SHELL-361 a kept rendering comes back as it was")
    NSBitmapImageRep *made = Pixels(3);
    PASS(GWKeptRendering(@"a", @[ source ]) == nil, "nothing is kept at first");
    GWKeepRendering(made, @"a", @[ source ]);
    GWWaitForKeptRenderings();
    NSBitmapImageRep *kept = GWKeptRendering(@"a", @[ source ]);
    PASS(kept != nil, "what was kept is found");
    PASS([kept pixelsWide] == 8 && [kept pixelsHigh] == 6 && [kept hasAlpha] &&
             [kept samplesPerPixel] == 4,
         "with its layout");
    PASS(NSEqualSizes([kept size], NSMakeSize(4, 3)), "its size in points");
    PASS([kept bytesPerRow] == [made bytesPerRow] &&
             memcmp([kept bitmapData], [made bitmapData], (size_t)[made bytesPerRow] * 6) == 0,
         "and every pixel");
    PASS(GWKeptRendering(@"b", @[ source ]) == nil, "another key finds nothing");
    END_SET("S-SHELL-361 a kept rendering comes back as it was")

    START_SET("S-SHELL-361 a rendering is not taken for a changed file")
    [@"second, longer" writeToFile:source atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    PASS(GWKeptRendering(@"a", @[ source ]) == nil, "a file of another size");
    GWKeepRendering(Pixels(5), @"a", @[ source ]);
    GWWaitForKeptRenderings();
    PASS(GWKeptRendering(@"a", @[ source ]) != nil, "kept again for the file as it is");
    [files setAttributes:@{ NSFileModificationDate : [NSDate dateWithTimeIntervalSinceNow:-5000] }
            ofItemAtPath:source
                   error:NULL];
    PASS(GWKeptRendering(@"a", @[ source ]) == nil, "a file written at another time");
    GWKeepRendering(Pixels(5), @"a", @[ source ]);
    GWWaitForKeptRenderings();
    [files removeItemAtPath:source error:NULL];
    PASS(GWKeptRendering(@"a", @[ source ]) == nil, "a file that is gone");
    GWKeepRendering(Pixels(5), @"gone", @[ source ]);
    GWWaitForKeptRenderings();
    PASS([KeptFiles(folder) count] == 1, "and nothing is kept for one");
    END_SET("S-SHELL-361 a rendering is not taken for a changed file")

    START_SET("S-SHELL-361 a damaged file is no rendering")
    [@"first" writeToFile:source atomically:YES encoding:NSUTF8StringEncoding error:NULL];
    GWKeepRendering(Pixels(7), @"a", @[ source ]);
    GWWaitForKeptRenderings();
    NSString *file = [folder stringByAppendingPathComponent:[KeptFiles(folder) firstObject]];
    NSData *whole = [NSData dataWithContentsOfFile:file];
    PASS(GWKeptRendering(@"a", @[ source ]) != nil, "whole it is taken");
    [[whole subdataWithRange:NSMakeRange(0, [whole length] - 9)] writeToFile:file atomically:YES];
    PASS(GWKeptRendering(@"a", @[ source ]) == nil, "cut short it is not");
    NSMutableData *other = [whole mutableCopy];
    ((char *)[other mutableBytes])[0] = 'X';
    [other writeToFile:file atomically:YES];
    PASS(GWKeptRendering(@"a", @[ source ]) == nil, "nor a file of another kind");
    [[NSData data] writeToFile:file atomically:YES];
    PASS(GWKeptRendering(@"a", @[ source ]) == nil, "nor an empty one");
    END_SET("S-SHELL-361 a damaged file is no rendering")

    START_SET("S-SHELL-361 only a few renderings are kept")
    for (int i = 0; i < 20; i++) {
      GWKeepRendering(Pixels(1), [NSString stringWithFormat:@"k%d", i], @[ source ]);
      GWWaitForKeptRenderings();
    }
    PASS([KeptFiles(folder) count] == 12, "the oldest have gone");
    PASS(GWKeptRendering(@"k19", @[ source ]) != nil, "the newest is there");
    END_SET("S-SHELL-361 only a few renderings are kept")

    [files removeItemAtPath:root error:NULL];
  }
  return 0;
}
