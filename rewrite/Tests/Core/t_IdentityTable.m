/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* A folder that is only listed holds no identity object and no table of
 * identities for its items (S-CORE-133): both are made when an item is
 * first asked for by its identity, and the table is right from then on,
 * through items that come and go. */

#import "CoreTestSupport.h"
#import "GWItemPrivate.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

static void Settle(void)
{
  NSDate *limit = [NSDate dateWithTimeIntervalSinceNow:10.0];
  SpinRunLoop(0.12);
  while ([GWFolderModel isLoading] && [limit timeIntervalSinceNow] > 0) {
    SpinRunLoop(0.02);
  }
}

static NSUInteger WithIdentity(NSArray *items)
{
  NSUInteger made = 0;
  for (GWItem *item in items) {
    made += [item valueForKey:@"_identity"] != nil ? 1 : 0;
  }
  return made;
}

int main(void)
{
  @autoreleasepool {
    NSString *folder = MakeTempFolder();
    for (NSUInteger i = 0; i < 60; i++) {
      WriteFile(folder, [NSString stringWithFormat:@"file%02lu", (unsigned long)i], 10);
    }
    FakeChangeSource *source = [[FakeChangeSource alloc] init];
    [GWFolderModel setChangeSource:source];
    GWFolderModel *model = [GWFolderModel modelForPath:folder];
    RecordingObserver *observer = [[RecordingObserver alloc] init];
    [model addObserver:observer];
    Settle();

    START_SET("S-CORE-133 a listed folder holds no identities")
    PASS([model.items count] == 60, "the folder is listed");
    PASS(WithIdentity(model.items) == 0, "no item was given an identity object");
    PASS([model valueForKey:@"_itemsByIdentity"] == nil, "and the model made no table of them");
    [model setSortKey:GWSortBySize];
    [model setSortKey:GWSortByName];
    PASS(WithIdentity(model.items) == 0 && [model valueForKey:@"_itemsByIdentity"] == nil,
         "putting the folder in order makes none either");
    END_SET("S-CORE-133 a listed folder holds no identities")

    START_SET("S-CORE-133 the table is made when asked and stays right")
    GWItem *seventh = [model.items objectAtIndex:7];
    PASS([model itemWithIdentity:seventh.identity] == seventh, "an item is found by its identity");
    PASS([model indexOfItemWithIdentity:seventh.identity] == 7, "at its place");
    PASS([[model valueForKey:@"_itemsByIdentity"] count] == 60, "the table then holds every item");

    GWItemIdentity *gone = [[model itemNamed:@"file03"] identity];
    /* The new file first, so it cannot take the number of the one that goes. */
    WriteFile(folder, @"fresh", 10);
    [[NSFileManager defaultManager]
        removeItemAtPath:[folder stringByAppendingPathComponent:@"file03"]
                   error:NULL];
    [model reload];
    Settle();
    PASS([model.items count] == 60 && [model itemNamed:@"fresh"] != nil, "the folder changed");
    PASS([model itemWithIdentity:gone] == nil, "an item that went is not found");
    GWItem *fresh = [model itemNamed:@"fresh"];
    PASS([model itemWithIdentity:fresh.identity] == fresh, "one that came is");
    PASS([model indexOfItemWithIdentity:fresh.identity] ==
             [model.items indexOfObjectIdenticalTo:fresh],
         "at its place");
    BOOL all = YES;
    for (GWItem *item in model.items) {
      all = all && [model itemWithIdentity:item.identity] == item;
    }
    PASS(all, "and every item the folder shows is found by its identity");
    END_SET("S-CORE-133 the table is made when asked and stays right")

    [model removeObserver:observer];
    [[NSFileManager defaultManager] removeItemAtPath:folder error:NULL];
  }
  return 0;
}
