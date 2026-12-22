/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_FileAlerts.m - the names and questions of everyday file commands, as
 * the old application behaves (measured black box): the default name of a
 * new folder, Paste of cut items into the folder they are in, the question
 * of Delete Immediately and the refusals of a new name (S-OPS-114,
 * S-CORE-115, S-OPS-009, S-CORE-080). */

#import "ItemsSupport.h"
#import "Testing.h"
#import "WTPClient.h"
#import "WTPExpect.h"
#import <Foundation/Foundation.h>

static WTPClient *C;

/* Commands that may raise a modal question answer late: the timeout absorbs it. */
static void Guarded(void (^command)(void))
{
  [[(NSDistantObject *)C.app connectionForProxy] setReplyTimeout:4.0];
  NS_DURING
  command();
  NS_HANDLER
  NS_ENDHANDLER
  [[(NSDistantObject *)C.app connectionForProxy] setReplyTimeout:60.0];
}

static void Menu(NSString *path)
{
  Guarded(^{
    [C.app performMenuItem:path];
  });
}

static void Keys(NSString *keys, NSNumber *w)
{
  Guarded(^{
    [C.app typeKeys:keys inWindow:w];
  });
}

static void Select(NSArray *names, NSNumber *w)
{
  [C.app selectItems:names inWindow:w];
  [C waitUntilIdle:20.0];
}

static NSNumber *Modal(NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:timeout];

  do {
    NSArray *all = [NSArray arrayWithArray:[C.app windows]];
    NSUInteger i;

    for (i = 0; i < [all count]; i++) {
      NSDictionary *d = [NSDictionary dictionaryWithDictionary:[all objectAtIndex:i]];

      if ([[d objectForKey:WTPWindowModal] boolValue]) {
        return [d objectForKey:WTPWindowNumber];
      }
    }
    [NSThread sleepForTimeInterval:0.2];
  } while ([deadline timeIntervalSinceNow] > 0);
  return nil;
}

static BOOL Press(NSString *title, NSNumber *modal)
{
  BOOL ok = [WTPClient succeeded:[C.app pressButton:title inWindow:modal]];

  [C waitUntilIdle:20.0];
  [NSThread sleepForTimeInterval:1.0];
  return ok;
}

static BOOL ItemFlag(NSString *name, NSNumber *w, NSString *key)
{
  return [[ItemsItem(C, name, w) objectForKey:key] boolValue];
}

/* Opens the name editor of the only selected item and types a name. */
static void Rename(NSNumber *w, NSString *name, NSString *newName)
{
  Select([NSArray arrayWithObject:name], w);
  Keys(@"{return}", w);
  ITEMS_WAIT(ItemFlag(name, w, WTPItemEditing), 3.0);
  Keys([NSString stringWithFormat:@"{cmd+a}%@{return}", newName], w);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];

  START_SET("Items: the default name of a new folder")
  NSString *root;
  NSNumber *w;
  NSArray *names;

  C = [WTPClient connectWithTimeout:3.0];
  if (C == nil) {
    SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
  }
  [C waitUntilIdle:20.0];
  root = ItemsTempRoot(@"newfolder");
  ItemsWrite([root stringByAppendingPathComponent:@"a.txt"], @"a");
  w = ItemsOpen(C, root);
  [C.app setViewType:WTPViewTypeIcon ofWindow:w];
  [C waitUntilIdle:20.0];

  Menu(@"File > New Folder");
  [C waitUntilIdle:20.0];
  PASS(ITEMS_WAIT([fm fileExistsAtPath:[root stringByAppendingPathComponent:@"New Folder"]], 5.0),
       "S-OPS-114 the first new folder is named New Folder (%s)",
       WTPStr([fm contentsOfDirectoryAtPath:root error:NULL]))
  /* Return ends the name editor and keeps the name. */
  Keys(@"{return}", w);
  [C waitUntilIdle:20.0];

  Menu(@"File > New Folder");
  [C waitUntilIdle:20.0];
  Keys(@"{return}", w);
  [C waitUntilIdle:20.0];
  PASS(ITEMS_WAIT([fm fileExistsAtPath:[root stringByAppendingPathComponent:@"New Folder 2"]], 5.0),
       "S-OPS-114 with that name taken the next is New Folder 2 (%s)",
       WTPStr([fm contentsOfDirectoryAtPath:root error:NULL]))

  Menu(@"File > New Folder");
  [C waitUntilIdle:20.0];
  Keys(@"{return}", w);
  [C waitUntilIdle:20.0];
  PASS(ITEMS_WAIT([fm fileExistsAtPath:[root stringByAppendingPathComponent:@"New Folder 3"]], 5.0),
       "S-OPS-114 then New Folder 3")
  names = ItemsNames(C, w);
  PASS([names containsObject:@"New Folder"] && [names containsObject:@"New Folder 2"] &&
           [names containsObject:@"New Folder 3"],
       "S-OPS-114 and the window shows them (%s)", WTPStr(names))
  ItemsClose(C, w);
  [fm removeItemAtPath:root error:NULL];
  END_SET("Items: the default name of a new folder")

  START_SET("Items: Paste of cut items into their own folder")
  NSString *root;
  NSNumber *w;

  C = [WTPClient connectWithTimeout:3.0];
  if (C == nil) {
    SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
  }
  [C waitUntilIdle:20.0];
  root = ItemsTempRoot(@"cutpaste");
  ItemsWrite([root stringByAppendingPathComponent:@"a.txt"], @"a");
  ItemsWrite([root stringByAppendingPathComponent:@"b.txt"], @"b");
  w = ItemsOpen(C, root);
  [C.app setViewType:WTPViewTypeIcon ofWindow:w];
  Select([NSArray arrayWithObject:@"a.txt"], w);
  Menu(@"Edit > Cut");
  [C waitUntilIdle:20.0];
  PASS(ItemFlag(@"a.txt", w, WTPItemDimmed), "Cut dims the item")
  Menu(@"Edit > Paste");
  PASS(Modal(2.5) == nil, "S-CORE-115 pasting cut items into their folder asks nothing")
  [C waitUntilIdle:20.0];
  PASS([fm fileExistsAtPath:[root stringByAppendingPathComponent:@"a.txt"]] &&
           ![[fm contentsOfDirectoryAtPath:root error:NULL] containsObject:@"a copy.txt"],
       "S-CORE-115 changes nothing (%s)", WTPStr([fm contentsOfDirectoryAtPath:root error:NULL]))
  PASS(ItemFlag(@"a.txt", w, WTPItemDimmed), "S-CORE-115 and the item stays cut")
  ItemsClose(C, w);
  [fm removeItemAtPath:root error:NULL];
  END_SET("Items: Paste of cut items into their own folder")

  START_SET("Items: the question of Delete Immediately")
  NSString *root;
  NSNumber *w, *modal;

  C = [WTPClient connectWithTimeout:3.0];
  if (C == nil) {
    SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
  }
  [C waitUntilIdle:20.0];
  root = ItemsTempRoot(@"delnow");
  ItemsWrite([root stringByAppendingPathComponent:@"a.txt"], @"a");
  ItemsWrite([root stringByAppendingPathComponent:@"b.txt"], @"b");
  ItemsWrite([root stringByAppendingPathComponent:@"c.txt"], @"c");
  w = ItemsOpen(C, root);
  [C.app setViewType:WTPViewTypeIcon ofWindow:w];

  Select([NSArray arrayWithObject:@"c.txt"], w);
  Menu(@"File > Delete Immediately...");
  modal = Modal(5.0);
  PASS(modal != nil, "S-OPS-009 Delete Immediately asks first, for one item")
  if (modal != nil) {
    PASS(Press(@"Cancel", modal), "S-OPS-009 the question has a Cancel button")
  }
  PASS([fm fileExistsAtPath:[root stringByAppendingPathComponent:@"c.txt"]],
       "S-OPS-009 Cancel keeps the item")
  Menu(@"File > Delete Immediately...");
  modal = Modal(5.0);
  if (modal != nil) {
    PASS(Press(@"Delete", modal), "S-OPS-009 and a Delete button")
  }
  PASS(ITEMS_WAIT(![fm fileExistsAtPath:[root stringByAppendingPathComponent:@"c.txt"]], 5.0),
       "S-OPS-009 Delete removes the item at once, not into the Trash")

  Select([NSArray arrayWithObjects:@"a.txt", @"b.txt", nil], w);
  Menu(@"File > Delete Immediately...");
  modal = Modal(5.0);
  PASS(modal != nil, "S-OPS-009 it asks once for several items")
  if (modal != nil) {
    PASS(Press(@"Cancel", modal), "S-OPS-009 with Cancel")
  }
  PASS([fm fileExistsAtPath:[root stringByAppendingPathComponent:@"a.txt"]] &&
           [fm fileExistsAtPath:[root stringByAppendingPathComponent:@"b.txt"]],
       "S-OPS-009 which keeps them all")
  Menu(@"File > Delete Immediately...");
  modal = Modal(5.0);
  if (modal != nil) {
    PASS(Press(@"Delete", modal), "S-OPS-009 and Delete")
  }
  PASS(ITEMS_WAIT(![fm fileExistsAtPath:[root stringByAppendingPathComponent:@"a.txt"]] &&
                      ![fm fileExistsAtPath:[root stringByAppendingPathComponent:@"b.txt"]],
                  5.0),
       "S-OPS-009 which removes them all")
  ItemsClose(C, w);
  [fm removeItemAtPath:root error:NULL];
  END_SET("Items: the question of Delete Immediately")

  START_SET("Items: refused new names")
  NSString *root;
  NSNumber *w, *modal;

  C = [WTPClient connectWithTimeout:3.0];
  if (C == nil) {
    SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
  }
  [C waitUntilIdle:20.0];
  root = ItemsTempRoot(@"refused");
  ItemsWrite([root stringByAppendingPathComponent:@"x.txt"], @"x");
  ItemsWrite([root stringByAppendingPathComponent:@"y.txt"], @"y");
  w = ItemsOpen(C, root);
  [C.app setViewType:WTPViewTypeIcon ofWindow:w];

  Rename(w, @"x.txt", @"y.txt");
  modal = Modal(5.0);
  PASS(modal != nil, "S-CORE-080 a name that is taken is refused with an alert")
  if (modal != nil) {
    PASS(Press(@"OK", modal), "S-CORE-080 which has an OK button")
  }
  PASS([fm fileExistsAtPath:[root stringByAppendingPathComponent:@"x.txt"]] &&
           [fm fileExistsAtPath:[root stringByAppendingPathComponent:@"y.txt"]],
       "S-CORE-080 and nothing is renamed")
  PASS(!ItemFlag(@"x.txt", w, WTPItemEditing) && ItemFlag(@"x.txt", w, WTPItemSelected),
       "S-CORE-080 the editor is gone and the item shows its old name, selected")

  Rename(w, @"x.txt", @"a/b.txt");
  modal = Modal(5.0);
  PASS(modal != nil, "S-CORE-080 a name with a slash is refused with an alert")
  if (modal != nil) {
    PASS(Press(@"OK", modal), "S-CORE-080 which has an OK button too")
  }
  PASS([fm fileExistsAtPath:[root stringByAppendingPathComponent:@"x.txt"]] &&
           !ItemFlag(@"x.txt", w, WTPItemEditing) && ItemFlag(@"x.txt", w, WTPItemSelected),
       "S-CORE-080 and the item keeps its old name, selected, no editor")
  ItemsClose(C, w);
  [fm removeItemAtPath:root error:NULL];
  END_SET("Items: refused new names")

  [pool release];
  return 0;
}
