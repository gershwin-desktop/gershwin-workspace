/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Which stored position an icon is restored to (S-VIEW-031) and how a
 * fractional one is written (S-VIEW-064). */

#import "CoreTestSupport.h"
#import "GWDSStore.h"
#import "GWFolderViewState.h"
#import "GWItemInfo.h"
#import "Testing.h"

/* A FinderInfo with fdLocation: v at bytes 10-11, h at bytes 12-13. */
static void SetFdLocation(NSString *path, int h, int v)
{
  NSMutableData *info = [NSMutableData dataWithLength:32];
  unsigned char *b = [info mutableBytes];
  b[10] = (unsigned char)(v >> 8);
  b[11] = (unsigned char)v;
  b[12] = (unsigned char)(h >> 8);
  b[13] = (unsigned char)h;
  GWWriteFinderInfo(path, info);
}

int main(void)
{
  @autoreleasepool {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    NSString *root = MakeTempFolder();

    START_SET("S-VIEW-031 fdLocation, then the folder store, then the cache")
    MakeFolder(root, @"p");
    NSString *p = [root stringByAppendingPathComponent:@"p"];
    NSArray *names = @[ @"a.txt", @"b.txt", @"c.txt", @"d.txt" ];
    for (NSString *name in names) {
      WriteFile(p, name, 1);
    }
    GWDSStore *own = [[[GWDSStore alloc] init] autorelease];
    [own setIconLocation:NSMakePoint(10, 11) forName:@"a.txt"];
    [own setIconLocation:NSMakePoint(20, 21) forName:@"b.txt"];
    [own setIconLocation:NSMakePoint(30, 31) forName:@"c.txt"];
    [own writeToPath:[p stringByAppendingPathComponent:@".DS_Store"]];
    SetFdLocation([p stringByAppendingPathComponent:@"a.txt"], 100, 110);
    SetFdLocation([p stringByAppendingPathComponent:@"b.txt"], 0, 0);
    NSString *cachePath = [GWFolderViewState cacheFileForPath:p];
    GWDSStore *cache = [GWDSStore storeAtPath:cachePath] ?: [[[GWDSStore alloc] init] autorelease];
    [cache setIconLocation:NSMakePoint(40, 41) forName:[p stringByAppendingPathComponent:@"d.txt"]];
    [cache setIconLocation:NSMakePoint(50, 51) forName:[p stringByAppendingPathComponent:@"c.txt"]];
    [[NSFileManager defaultManager]
              createDirectoryAtPath:[cachePath stringByDeletingLastPathComponent]
        withIntermediateDirectories:YES
                         attributes:nil
                              error:NULL];
    [cache writeToPath:cachePath];
    GWFolderViewState *s = [[[GWFolderViewState alloc] initWithFolder:p
                                                              spatial:YES
                                                             defaults:defaults] autorelease];
    NSDictionary *pos = s.iconPositions;
    PASS([[pos objectForKey:@"a.txt"] pointValue].x == 100 &&
             [[pos objectForKey:@"a.txt"] pointValue].y == 110,
         "the position in the file's FinderInfo wins over the folder store")
    PASS([[pos objectForKey:@"b.txt"] pointValue].x == 20,
         "a (0, 0) fdLocation means none, so the folder store answers")
    PASS([[pos objectForKey:@"c.txt"] pointValue].x == 30,
         "the folder store wins over the per-volume cache")
    PASS([[pos objectForKey:@"d.txt"] pointValue].x == 40 &&
             [[pos objectForKey:@"d.txt"] pointValue].y == 41,
         "the per-volume cache answers when nothing else does")
    [cache removeRecordsForName:[p stringByAppendingPathComponent:@"d.txt"] codes:nil];
    [cache removeRecordsForName:[p stringByAppendingPathComponent:@"c.txt"] codes:nil];
    [cache writeToPath:cachePath];
    END_SET("S-VIEW-031 fdLocation, then the folder store, then the cache")

    START_SET("S-VIEW-035 a a moved icon is written to the store, then to its FinderInfo")
    MakeFolder(root, @"m");
    NSString *m = [root stringByAppendingPathComponent:@"m"];
    WriteFile(m, @"a.txt", 1);
    WriteFile(m, @"b.txt", 1);
    SetFdLocation([m stringByAppendingPathComponent:@"a.txt"], 100, 110);
    GWFolderViewState *mover = [[[GWFolderViewState alloc] initWithFolder:m
                                                                  spatial:YES
                                                                 defaults:defaults] autorelease];
    [mover setIconPositions:@{
      @"a.txt" : [NSValue valueWithPoint:NSMakePoint(60.8, 70.2)],
      @"b.txt" : [NSValue valueWithPoint:NSMakePoint(5, 6)]
    }];
    [mover saveWithBarSnapshot:nil];
    GWFolderViewState *reopened = [[[GWFolderViewState alloc] initWithFolder:m
                                                                     spatial:YES
                                                                    defaults:defaults] autorelease];
    NSPoint moved = [[reopened.iconPositions objectForKey:@"a.txt"] pointValue];
    PASS(moved.x == 60 && moved.y == 70, "the new position wins over the old fdLocation")
    NSData *info = GWReadFinderInfo([m stringByAppendingPathComponent:@"a.txt"]);
    const unsigned char *ib = [info bytes];
    PASS([info length] == 32 && ib[10] == 0 && ib[11] == 70 && ib[13] == 60,
         "the FinderInfo holds the truncated position")
    END_SET("S-VIEW-035 a a moved icon is written to the store, then to its FinderInfo")

    START_SET("S-VIEW-064 fractional coordinates are truncated toward zero when written")
    GWDSStore *t = [[[GWDSStore alloc] init] autorelease];
    [t setIconLocation:NSMakePoint(10.9, -3.7) forName:@"x"];
    NSPoint q = NSZeroPoint;
    PASS([t getIconLocation:&q forName:@"x"] && q.x == 10 && q.y == -3,
         "10.9 and -3.7 are stored as 10 and -3")
    END_SET("S-VIEW-064 fractional coordinates are truncated toward zero when written")
  }
  return 0;
}
