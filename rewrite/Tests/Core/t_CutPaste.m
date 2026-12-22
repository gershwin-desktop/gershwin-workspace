/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* Cut and paste (S-CORE-100): starting a paste hands out the cut items and
 * clears the dimming; items cut from the Trash are handed out like any other. */

#import "GWFolderModel.h"
#import "Testing.h"

@interface CutWatcher : NSObject
@property (nonatomic) NSUInteger posts;
@property (nonatomic, copy) NSSet *last;
@end

@implementation CutWatcher
- (void)cutChanged:(NSNotification *)note
{
  self.posts++;
  self.last = [note.userInfo objectForKey:GWCutSetPathsKey];
}
@end

int main(void)
{
  @autoreleasepool {
    START_SET("S-CORE-100 starting a paste clears the dimming")
    GWCutSet *cut = [GWCutSet sharedCutSet];
    CutWatcher *watcher = [[[CutWatcher alloc] init] autorelease];
    [[NSNotificationCenter defaultCenter] addObserver:watcher
                                             selector:@selector(cutChanged:)
                                                 name:GWCutSetDidChangeNotification
                                               object:cut];
    NSSet *trashed = [NSSet setWithObjects:@"/home/u/.Trash/a.txt", @"/home/u/.Trash/b.txt", nil];
    cut.paths = trashed;
    NSUInteger before = watcher.posts;
    NSArray *taken = [cut takePathsForPasteInto:@"/home/u/Documents"];
    PASS([[NSSet setWithArray:taken] isEqual:trashed],
         "the items cut from the Trash are handed out as they are, to be moved")
    PASS([cut.paths count] == 0 && watcher.posts == before + 1 && [watcher.last isEqual:trashed],
         "the cut set is empty and the dimming of exactly those items is reported")
    PASS([[cut takePathsForPasteInto:@"/home/u/Documents"] count] == 0 &&
             watcher.posts == before + 1,
         "a second paste finds nothing cut and reports nothing")
    [[NSNotificationCenter defaultCenter] removeObserver:watcher];
    END_SET("S-CORE-100 starting a paste clears the dimming")

    START_SET("S-CORE-115 pasting cut items into the folder they are in does nothing")
    GWCutSet *here = [GWCutSet sharedCutSet];
    NSSet *items =
        [NSSet setWithObjects:@"/home/u/Documents/a.txt", @"/home/u/Documents/b.txt", nil];
    here.paths = items;
    NSArray *none = [here takePathsForPasteInto:@"/home/u/Documents"];
    PASS(none != nil && [none count] == 0 && [here.paths isEqual:items],
         "nothing is handed out and the items stay cut")
    NSArray *moved = [here takePathsForPasteInto:@"/home/u/Other"];
    PASS([[NSSet setWithArray:moved] isEqual:items] && [here.paths count] == 0,
         "into another folder they are handed out as before")
    PASS([here takePathsForPasteInto:@"/home/u/Other"] == nil,
         "with nothing cut the answer is nil, so the caller pastes a copy")
    END_SET("S-CORE-115 pasting cut items into the folder they are in does nothing")
  }
  return 0;
}
