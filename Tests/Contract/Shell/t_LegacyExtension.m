/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_LegacyExtension.m - an extension written to the shipping application's
 * documented extension protocol and built with its documented out-of-tree
 * recipe loads, from the user's Library/Bundles, and adds its item to the
 * context menu of the items it handles, which then works (Extensions.md
 * S-EXT-030).  The sample is built here from LegacyExtension/; without the
 * node framework's headers and library it cannot be, and the test skips. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"
#import "WTPRestart.h"

static NSString *const ItemTitle = @"Legacy Sample Item";

static NSArray *TitlesAt(WTPClient *c, NSNumber *w, NSString *name)
{
  NSRect r = NSRectFromString([ShItemNamed(c, w, name) objectForKey: WTPItemFrame]);
  NSString *point = NSStringFromPoint(NSMakePoint(NSMidX(r), NSMidY(r)));

  return [ShPlain([c.app contextMenuItemsAtPoint: point inWindow: w]) valueForKey: WTPMenuTitle];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client = [WTPClient connectWithTimeout: 10.0];
  NSFileManager *fm = [NSFileManager defaultManager];

  START_SET("S-EXT-030 an extension of the older protocol")
    NSString *root = ShFixture(@"legacyext");
    NSString *build = [root stringByAppendingPathComponent: @"build"];
    NSString *here = [[fm currentDirectoryPath] stringByAppendingPathComponent: @"LegacyExtension"];
    NSString *bundles = [[NSSearchPathForDirectoriesInDomains(NSLibraryDirectory,
                                                              NSUserDomainMask, YES)
                           firstObject] stringByAppendingPathComponent: @"Bundles"];
    NSString *installed = [bundles stringByAppendingPathComponent: @"LegacySample.gwext"];
    NSString *folder = [root stringByAppendingPathComponent: @"items"];
    NSString *chosen = [folder stringByAppendingPathComponent: @"legacy-chosen.txt"];
    NSDictionary *w;
    NSNumber *win;
    NSArray *titles;
    int status = -1;

    if (client == nil)
      {
        SKIP("no application answers the test protocol")
      }
    [fm createDirectoryAtPath: build withIntermediateDirectories: YES attributes: nil error: NULL];
    [fm copyItemAtPath: [here stringByAppendingPathComponent: @"LegacySample.m"]
                toPath: [build stringByAppendingPathComponent: @"LegacySample.m"] error: NULL];
    [fm copyItemAtPath: [here stringByAppendingPathComponent: @"GWorkspaceExtension.h"]
                toPath: [build stringByAppendingPathComponent: @"GWorkspaceExtension.h"] error: NULL];
    [fm copyItemAtPath: [here stringByAppendingPathComponent: @"GNUmakefile.sample"]
                toPath: [build stringByAppendingPathComponent: @"GNUmakefile"] error: NULL];
    ShSh([NSString stringWithFormat: @"m=make; command -v gmake >/dev/null && m=gmake; "
                                     @"cd '%@' && $m messages=no >build.log 2>&1", build], &status);
    if (status != 0)
      {
        [fm removeItemAtPath: root error: NULL];
        SKIP("the sample extension does not build here (no node framework)")
      }
    [fm createDirectoryAtPath: bundles withIntermediateDirectories: YES attributes: nil error: NULL];
    [fm removeItemAtPath: installed error: NULL];
    [fm copyItemAtPath: [build stringByAppendingPathComponent: @"LegacySample.gwext"]
                toPath: installed error: NULL];
    /* Extensions load once, at start-up. */
    client = WTPRestartApp();
    if (client == nil)
      {
        [fm removeItemAtPath: installed error: NULL];
        SKIP("the application does not start again")
      }
    ShWrite([folder stringByAppendingPathComponent: @"legacy-a.txt"], @"a");
    ShWrite([folder stringByAppendingPathComponent: @"other.txt"], @"b");
    win = [[client.app openFolder: folder newBrowser: YES] objectForKey: WTPKeyWindow];
    [client waitUntilIdle: 10.0];
    w = ShViewerFor(client, folder, 6.0);
    PASS(w != nil, "a window of the folder opens with the extension loaded")
    titles = TitlesAt(client, win, @"legacy-a.txt");
    PASS([titles containsObject: ItemTitle],
         "S-EXT-030 the extension's item is in the menu of an item it handles (%s)",
         WTPStr(titles))
    titles = TitlesAt(client, win, @"other.txt");
    PASS([titles count] > 0 && ![titles containsObject: ItemTitle],
         "S-EXT-030 and not in the menu of one it does not handle")
    {
      NSRect r = NSRectFromString([ShItemNamed(client, win, @"legacy-a.txt")
                                    objectForKey: WTPItemFrame]);

      [client.app performContextMenuItem: ItemTitle
                                 atPoint: NSStringFromPoint(NSMakePoint(NSMidX(r), NSMidY(r)))
                                inWindow: win];
    }
    [client waitUntilIdle: 10.0];
    {
      NSString *written = nil;
      int i;

      for (i = 0; i < 50 && written == nil; i++)
        {
          written = [NSString stringWithContentsOfFile: chosen encoding: NSUTF8StringEncoding
                                                 error: NULL];
          if (written == nil)
            {
              [NSThread sleepForTimeInterval: 0.1];
            }
        }
      PASS_EQUAL(written, [folder stringByAppendingPathComponent: @"legacy-a.txt"],
                 "S-EXT-030 choosing the item runs the extension with the item's node")
    }
    ShCloseViewersUnder(client, root);
    [fm removeItemAtPath: installed error: NULL];
    [fm removeItemAtPath: root error: NULL];
  END_SET("S-EXT-030 an extension of the older protocol")

  [pool release];
  return 0;
}
