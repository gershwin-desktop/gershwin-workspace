/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Making the state of a folder reads no icon position (S-VIEW-420): the
 * positions are read when first asked for, the stores ahead on another
 * thread, and the ones the entries carry themselves from what the folder's
 * listing found, so no entry is asked twice.  The counts, not the time, are
 * what the tests hold to. */

#import "CoreTestSupport.h"
#import "GWDSStore.h"
#import "GWFolderModel.h"
#import "GWFolderViewState.h"
#import "GWItemPrivate.h"
#import "GWSettings.h"
#import "Testing.h"

static BOOL WriteOwnPlace(NSString *path, int x, int y)
{
#if defined(__linux__)
  /* The place of an icon lies in bytes 10 to 13 of the information
   * attribute, vertical first. */
  unsigned char info[32] = { 0 };
  info[10] = (unsigned char)(y >> 8);
  info[11] = (unsigned char)(y & 0xff);
  info[12] = (unsigned char)(x >> 8);
  info[13] = (unsigned char)(x & 0xff);
  return setxattr([path fileSystemRepresentation], "user.com.apple.FinderInfo", info, sizeof(info),
                  0) == 0;
#else
  return NO;
#endif
}

static void Settle(void)
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:20.0];
  SpinRunLoop(0.05);
  while ([GWFolderModel isLoading] && [limit timeIntervalSinceNow] > 0) {
    SpinRunLoop(0.02);
  }
}

int main(void)
{
  @autoreleasepool {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    FakeChangeSource *source = [[[FakeChangeSource alloc] init] autorelease];
    [GWFolderModel setChangeSource:source];
    [[GWSettings sharedSettings] setHideDotFiles:YES];
    NSString *root = MakeTempFolder();
    enum { Files = 300 };
    NSString *big = [root stringByAppendingPathComponent:@"big"];
    GWFolderViewState *state = nil;
    NSDictionary *positions = nil;

    START_SET("S-VIEW-420 making a state reads no position on the thread that makes it")
    MakeFolder(root, @"big");
    for (int i = 0; i < Files; i++) {
      WriteFile(big, [NSString stringWithFormat:@"file%03d.txt", i], 1);
    }
    GWDSStore *own = [[[GWDSStore alloc] init] autorelease];
    [own setIconLocation:NSMakePoint(10, 11) forName:@"file007.txt"];
    [own setIconLocation:NSMakePoint(20, 21) forName:@"file008.txt"];
    [own setIconLocation:NSMakePoint(30, 31) forName:@"gone.txt"];
    [own writeToPath:[big stringByAppendingPathComponent:@".DS_Store"]];
    GWPositionReads = (GWPositionReadCounts){ 0, 0, 0 };
    state = [[[GWFolderViewState alloc] initWithFolder:big spatial:NO
                                              defaults:defaults] autorelease];
    positions = state.iconPositions;
    PASS(GWPositionReads.waited == 0, "making it and taking the positions waits for no entry");
    PASS([positions countInStores] == 2,
         "how many the stores hold is known without the entries, less a name that is gone");
    PASS(GWPositionReads.scans == 0 && GWPositionReads.entries == 0,
         "what is read ahead is the stores: no entry is asked for a position of its own");
    PASS([[positions copy] autorelease] == positions, "a copy is the same unread object");
    END_SET("S-VIEW-420 making a state reads no position on the thread that makes it")

    START_SET("S-VIEW-420 the positions entries carry come from the listing")
    NSString *carrier = [big stringByAppendingPathComponent:@"file100.txt"];
    BOOL carried = WriteOwnPlace(carrier, 70, 80) &&
                   WriteOwnPlace([big stringByAppendingPathComponent:@"file008.txt"], 90, 95);
    if (!carried) {
      SKIP("no extended attributes here")
    }
    PASS([GWFolderModel namesWithOwnPositionInFolder:big] == nil,
         "a folder nobody listed does not know them");
    GWFolderModel *model = [[GWFolderModel modelForPath:big] retain];
    Settle();
    GWItemReads = (GWItemReadCounts){ 0 };
    NSArray *names = [GWFolderModel namesWithOwnPositionInFolder:big];
    PASS([names count] == 2 && [names containsObject:@"file100.txt"] &&
             [names containsObject:@"file008.txt"],
         "a listed folder names the entries that carry a place");
    PASS(GWItemReads.flags == 0 && GWItemReads.attributes == 0,
         "from the flags its hidden test read: nothing is read for the answer");
    GWPositionReads = (GWPositionReadCounts){ 0, 0, 0 };
    state = [[[GWFolderViewState alloc] initWithFolder:big spatial:NO
                                              defaults:defaults] autorelease];
    positions = state.iconPositions;
    PASS([positions count] == 3 && [[positions objectForKey:@"file007.txt"] pointValue].x == 10 &&
             [[positions objectForKey:@"file100.txt"] pointValue].x == 70 &&
             [[positions objectForKey:@"file100.txt"] pointValue].y == 80,
         "asked, they are the stored ones and the carried ones");
    PASS([[positions objectForKey:@"file008.txt"] pointValue].x == 90,
         "the place a file carries comes before the stored one");
    PASS(GWPositionReads.scans == 0 && GWPositionReads.entries == 0 && GWPositionReads.waited == 0,
         "and the folder's entries were not gone through for them");
    [model release];
    /* The rest of the tests is about the stores alone. */
#if defined(__linux__)
    removexattr([carrier fileSystemRepresentation], "user.com.apple.FinderInfo");
    removexattr([[big stringByAppendingPathComponent:@"file008.txt"] fileSystemRepresentation],
                "user.com.apple.FinderInfo");
#endif
    END_SET("S-VIEW-420 the positions entries carry come from the listing")

    START_SET("S-VIEW-420 a folder nobody listed is gone through once, when asked")
    GWPositionReads = (GWPositionReadCounts){ 0, 0, 0 };
    state = [[[GWFolderViewState alloc] initWithFolder:big spatial:NO
                                              defaults:defaults] autorelease];
    positions = state.iconPositions;
    [NSThread sleepForTimeInterval:0.2];
    PASS(GWPositionReads.scans == 0, "nothing goes through it while nobody asks");
    PASS([positions count] == 2 && [[positions objectForKey:@"file007.txt"] pointValue].x == 10 &&
             [[positions objectForKey:@"file008.txt"] pointValue].y == 21,
         "asked, they are the stored ones, without the entry of a name that is gone");
    PASS(GWPositionReads.scans == 1, "after one pass over the entries");
    (void)[positions count];
    PASS(GWPositionReads.scans == 1, "and asking reads nothing again");
    END_SET("S-VIEW-420 making a state reads no position on the thread that makes it")

    START_SET("S-VIEW-420 a folder where dot files show is read ahead whole")
    /* Its listing tests no entry, so it has no flags to tell from. */
    [[GWSettings sharedSettings] setHideDotFiles:NO];
    GWPositionReads = (GWPositionReadCounts){ 0, 0, 0 };
    state = [[[GWFolderViewState alloc] initWithFolder:big spatial:NO
                                              defaults:defaults] autorelease];
    positions = state.iconPositions;
    NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:5];
    while (GWPositionReads.scans < 1 && [limit timeIntervalSinceNow] > 0) {
      [NSThread sleepForTimeInterval:0.01];
    }
    PASS(GWPositionReads.scans == 1 && GWPositionReads.waited == 0,
         "once, on another thread, before anybody asks");
    PASS([positions count] == 2 && GWPositionReads.scans == 1 && GWPositionReads.waited == 0,
         "and asking reads nothing again");
    [[GWSettings sharedSettings] setHideDotFiles:YES];
    END_SET("S-VIEW-420 a folder where dot files show is read ahead whole")

    START_SET("S-VIEW-420 a folder kept arranged reads its positions only when asked")
    state = [[[GWFolderViewState alloc] initWithFolder:big spatial:NO
                                              defaults:defaults] autorelease];
    /* Its read ahead ends before the counts start again. */
    (void)[state.iconPositions count];
    [state setOption:@"name" forKey:@"arrangeBy" ofRecord:GWViewRecordIcons];
    [state saveWithBarSnapshot:nil];
    GWPositionReads = (GWPositionReadCounts){ 0, 0, 0 };
    GWFolderViewState *arranged = [[[GWFolderViewState alloc] initWithFolder:big
                                                                     spatial:NO
                                                                    defaults:defaults] autorelease];
    NSDictionary *unread = arranged.iconPositions;
    [NSThread sleepForTimeInterval:0.2];
    PASS(GWPositionReads.scans == 0 && GWPositionReads.entries == 0,
         "nothing is read while nobody asks");
    PASS([unread objectForKey:@"file007.txt"] != nil && GWPositionReads.scans == 1,
         "the first question reads them, in one pass");
    PASS(GWPositionReads.entries >= Files && GWPositionReads.entries <= Files + 2,
         "that looks at each entry once");
    (void)[unread count];
    (void)[unread objectForKey:@"file008.txt"];
    PASS(GWPositionReads.scans == 1, "and is not repeated");
    END_SET("S-VIEW-420 a folder kept arranged reads its positions only when asked")

    START_SET("S-VIEW-420 positions set over the stored ones answer at once")
    GWFolderViewState *changed = [[[GWFolderViewState alloc] initWithFolder:big
                                                                    spatial:NO
                                                                   defaults:defaults] autorelease];
    NSDictionary *before = changed.iconPositions;
    [changed setIconPositions:@{ @"file001.txt" : [NSValue valueWithPoint:NSMakePoint(5, 6)] }];
    PASS([changed.iconPositions count] == 1 && [before count] == 2 && changed.dirty,
         "the new ones replace them, and the dictionary handed out before keeps the old");
    END_SET("S-VIEW-420 positions set over the stored ones answer at once")

    RemoveFolder(root);
    [GWFolderModel setChangeSource:nil];
  }
  return 0;
}
