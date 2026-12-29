/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* What a column of the column view costs (S-VIEW-430): nothing is made
 * per row, only rows in sight are drawn and read, and a selection change
 * leaves the rows of the window's folder as they are.  Counted, not timed:
 * the items of the folder count how often they are asked for their path,
 * their identity and their shown name. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWColumnLayout.h"
#import "GWItemCollectionController.h"
#import "IconLayoutStubs.h"
#import "Testing.h"
#import <GWCore/GWCore.h>

static NSUInteger pathsAsked, identitiesAsked, namesShown, itemsGone;

@interface CountingItem : GWItem
@end

@implementation CountingItem
- (NSString *)path
{
  pathsAsked++;
  return [super path];
}

- (GWItemIdentity *)identity
{
  identitiesAsked++;
  return [super identity];
}

- (NSString *)displayName
{
  namesShown++;
  return [super displayName];
}

- (void)dealloc
{
  itemsGone++;
  [super dealloc];
}
@end

static const NSUInteger Rows = 20000;

static void Forget(void)
{
  pathsAsked = identitiesAsked = namesShown = 0;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = @"/nonexistent-gw-column-cost";
  NSMutableArray *items = [NSMutableArray array];
  for (NSUInteger i = 0; i < Rows; i++) {
    NSString *name = [NSString stringWithFormat:@"file-%05lu.txt", (unsigned long)i];
    [items addObject:[[[CountingItem alloc]
                         initWithFolder:root
                                   name:name
                                   kind:GWItemKindFile
                               identity:[GWItemIdentity identityWithDevice:7
                                                                     inode:i + 1]] autorelease]];
  }

  START_SET("S-VIEW-430 a column costs what it shows")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  GWItemCollectionController *collection = [[[GWItemCollectionController alloc] init] autorelease];
  collection.items = items;
  GWColumnLayout *columns =
      [[[GWColumnLayout alloc] initWithFrame:NSMakeRect(0, 0, 800, 400)] autorelease];
  columns.collection = collection;
  columns.rootPath = root;
  columns.folderPath = root;
  Forget();
  [columns reloadItems];
  PASS([[columns displayedItems] count] == Rows, "the column shows every item");
  /* Rows in sight, and a screen of them each way, are read for their
   * looks, which names them to the queue; no other row is asked a thing. */
  NSUInteger inSight = (NSUInteger)ceil(400.0 / 19) + 1;
  PASS(pathsAsked <= 4 * inSight && identitiesAsked <= 4 * inSight,
       "showing %lu items asks only those near the rows in sight for their path or identity "
       "(%lu paths, %lu identities)",
       (unsigned long)Rows, (unsigned long)pathsAsked, (unsigned long)identitiesAsked);

  NSArray *rows = [columns displayedItems];
  GWItem *deep = [rows objectAtIndex:15000];
  Forget();
  NSRect place = [columns rectOfPart:GWItemPartWhole forItem:deep];
  PASS(NSMinY(place) == 15000 * 19 && pathsAsked + identitiesAsked + namesShown < 200,
       "the place of row 15000 is its index times the row height, found without a walk "
       "(%lu items asked)",
       (unsigned long)(pathsAsked + identitiesAsked + namesShown));
  Forget();
  PASS([columns itemAtPoint:NSMakePoint(10, 100 * 19 + 5)] == [rows objectAtIndex:100] &&
           [[columns itemsInRect:NSMakeRect(0, 190, 100, 38)] count] == 2 &&
           pathsAsked + identitiesAsked + namesShown == 0,
       "the item at a point and the items in a rectangle are counted off");
  Forget();
  PASS([columns itemInDirection:GWDirectionDown from:deep] == [rows objectAtIndex:15001] &&
           [columns itemInDirection:GWDirectionUp from:deep] == [rows objectAtIndex:14999] &&
           pathsAsked + identitiesAsked + namesShown < 400,
       "the row below and the row above are found without a walk (%lu items asked)",
       (unsigned long)(pathsAsked + identitiesAsked + namesShown));

  NSWindow *host = [[NSWindow alloc] initWithContentRect:[columns frame]
                                               styleMask:NSBorderlessWindowMask
                                                 backing:NSBackingStoreBuffered
                                                   defer:NO];
  [host setContentView:columns];
  [host orderFront:nil];
  Forget();
  [columns lockFocus];
  [columns drawRect:[columns bounds]];
  [columns unlockFocus];
  PASS(namesShown > 0 && namesShown <= inSight,
       "drawing shows the names of the rows in sight only (%lu of %lu)", (unsigned long)namesShown,
       (unsigned long)Rows);

  /* A selection change: the rows of the window's folder stay the array
   * they are, which shows that they were not put in order again. */
  GWStubSelectedItems = [@[ deep ] retain];
  Forget();
  [columns refreshSelection];
  PASS([columns displayedItems] == rows, "another selection keeps the rows as they are");
  PASS(pathsAsked <= 2 && identitiesAsked < 200,
       "and asks only the selected item about itself (%lu paths, %lu identities)",
       (unsigned long)pathsAsked, (unsigned long)identitiesAsked);
  PASS(NSMinY([columns rectOfPart:GWItemPartWhole forItem:deep]) >= 0 &&
           NSMaxY([columns rectOfPart:GWItemPartWhole forItem:deep]) <= NSHeight([columns bounds]),
       "the selected row is scrolled into view");
  GWStubSelectedItems = [@[ [rows objectAtIndex:15001] ] retain];
  Forget();
  [columns refreshSelection];
  PASS([columns displayedItems] == rows && pathsAsked <= 2,
       "a step to the next row keeps them too (%lu paths)", (unsigned long)pathsAsked);
  GWStubSelectedItems = nil;
  [host orderOut:nil];
  [host setContentView:nil];
  END_SET("S-VIEW-430 a column costs what it shows")

  START_SET("S-VIEW-434 a column view that let go of its columns holds no rows")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  GWItemCollectionController *collection = [[[GWItemCollectionController alloc] init] autorelease];
  GWColumnLayout *columns =
      [[[GWColumnLayout alloc] initWithFrame:NSMakeRect(0, 0, 800, 400)] autorelease];
  columns.collection = collection;
  columns.rootPath = root;
  columns.folderPath = root;
  NSAutoreleasePool *inner = [NSAutoreleasePool new];
  NSMutableArray *other = [[NSMutableArray alloc] init];
  for (NSUInteger i = 0; i < 500; i++) {
    NSString *name = [NSString stringWithFormat:@"other-%03lu.txt", (unsigned long)i];
    CountingItem *item =
        [[CountingItem alloc] initWithFolder:root
                                        name:name
                                        kind:GWItemKindFile
                                    identity:[GWItemIdentity identityWithDevice:8 inode:i + 1]];
    /* Read already, so the decoration queue is asked for none of them:
     * what it holds is its own to let go of. */
    [item loadDecoration];
    [other addObject:item];
    [item release];
  }
  collection.items = other;
  GWStubSelectedItems = [@[ [other objectAtIndex:7] ] retain];
  [columns reloadItems];
  PASS([[columns displayedItems] count] == 500, "the column shows the folder");
  [GWStubSelectedItems release];
  GWStubSelectedItems = nil;
  collection.items = @[];
  itemsGone = 0;
  [columns releaseColumns];
  [other release];
  [inner drain];
  PASS([[columns displayedItems] count] == 0 && [[columns columnDescriptions] count] == 0 &&
           [[columns lastListingItems] count] == 0,
       "no column and no row is left");
  PASS(itemsGone == 500, "every item of the folder went (%lu of 500)", (unsigned long)itemsGone);
  END_SET("S-VIEW-434 a column view that let go of its columns holds no rows")

  [pool drain];
  return 0;
}
