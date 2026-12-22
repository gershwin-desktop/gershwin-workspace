/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_SystemVolumes.m - a shown folder never keeps a volume busy (S-CORE-043),
 * an archive is offered for expanding (S-OPS-702), and, where a volume is
 * mounted at VOLUME for the test (mounting takes root, so CI has none), the
 * path bar starts at it (S-VIEW-346), it stays free and an image dropped on
 * its icon is answered (S-ISO-005). */

#import <Foundation/Foundation.h>
#import <sys/stat.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"

/* A read-only file system, root's, holding nothing the test needs. */
#define VOLUME @"/media/WTPVOL"

static NSString *AppPid(void)
{
  return [ShSh(@"pgrep -n -u $(id -u) -x 'Workspace|WorkspaceNext'", NULL)
      stringByTrimmingCharactersInSet: [NSCharacterSet whitespaceAndNewlineCharacterSet]];
}

/* The application's descriptors that lie under folder, as fuser lists them. */
static NSString *Held(NSString *folder)
{
  return ShSh([NSString stringWithFormat: @"for f in /proc/%@/fd/*; do readlink $f; done | "
                                          @"grep '^%@'", AppPid(), folder], NULL);
}

static NSArray *ContextTitles(WTPClient *client, NSNumber *window, NSString *name)
{
  NSRect r;

  [client.app selectItems: [NSArray arrayWithObject: name] inWindow: window];
  [client waitUntilIdle: 10.0];
  r = NSRectFromString([ShItemNamed(client, window, name) objectForKey: WTPItemFrame]);
  return [ShPlain([client.app contextMenuItemsAtPoint:
                                  NSStringFromPoint(NSMakePoint(NSMidX(r), NSMidY(r)))
                                             inWindow: window]) valueForKey: WTPMenuTitle];
}

/* Chooses Extract for name and answers what appeared in folder. */
static NSArray *Extract(WTPClient *client, NSNumber *window, NSString *folder, NSString *name)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSArray *before = [fm contentsOfDirectoryAtPath: folder error: NULL];
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 15.0];
  NSMutableArray *added = nil;
  NSRect r;

  [client.app selectItems: [NSArray arrayWithObject: name] inWindow: window];
  [client waitUntilIdle: 10.0];
  r = NSRectFromString([ShItemNamed(client, window, name) objectForKey: WTPItemFrame]);
  [client.app performContextMenuItem: @"Extract"
                             atPoint: NSStringFromPoint(NSMakePoint(NSMidX(r), NSMidY(r)))
                            inWindow: window];
  while ([added count] == 0 && [until timeIntervalSinceNow] > 0)
    {
      [NSThread sleepForTimeInterval: 0.3];
      added = [NSMutableArray arrayWithArray: [fm contentsOfDirectoryAtPath: folder error: NULL]];
      [added removeObjectsInArray: before];
      for (NSString *each in [NSArray arrayWithArray: added])
        {
          if ([each hasPrefix: @"."])
            {
              [added removeObject: each];
            }
        }
    }
  [client waitUntilIdle: 10.0];
  /* The window must show what was made before the next Extract reads the
   * archive's place: the new folder can sort before it and move it, and a
   * menu asked for at the old place would be the folder's. */
  until = [NSDate dateWithTimeIntervalSinceNow: 10.0];
  while ([added count] > 0 && ShItemNamed(client, window, [added lastObject]) == nil
         && [until timeIntervalSinceNow] > 0)
    {
      [NSThread sleepForTimeInterval: 0.2];
    }
  [client waitUntilIdle: 10.0];
  return added;
}

static NSNumber *Open(WTPClient *client, NSString *folder)
{
  NSNumber *n;

  [client.app openFolder: folder newBrowser: YES];
  [client waitUntilIdle: 10.0];
  n = [ShViewerFor(client, folder, 5.0) objectForKey: WTPWindowNumber];
  [client.app setViewType: WTPViewTypeIcon ofWindow: n];
  [client waitUntilIdle: 10.0];
  return n;
}

/* The right edge, in points from the sidebar, of the dark ink in the path
 * bar's row (as Viewers/t_PathBarItem.m measures it). */
static NSInteger PathBarInk(NSDictionary *window, NSString *shot)
{
  NSRect frame = NSRectFromString([window objectForKey: WTPWindowFrame]);
  NSInteger screen = [[[ShSh(@"xdotool getdisplaygeometry", NULL)
      componentsSeparatedByString: @" "] lastObject] integerValue];
  NSInteger left = 170, band = 22, status = 17;
  NSInteger bottom = screen - (NSInteger)NSMinY(frame);
  NSArray *out = [ShSh([NSString stringWithFormat:
      @"import -window root '%@' && convert '%@' -crop %ldx%ld+%ld+%ld +repage -colorspace Gray "
      @"-threshold 55%% -negate -trim -format '%%w %%X' info:", shot, shot,
      (long)(NSWidth(frame) - left - 4), (long)band, (long)(NSMinX(frame) + left),
      (long)(bottom - status - band - 4)], NULL) componentsSeparatedByString: @" "];

  return [out count] == 2 ? [[out objectAtIndex: 0] integerValue] + [[out objectAtIndex: 1] integerValue]
                          : 0;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  WTPClient *client = [WTPClient connectWithTimeout: 3.0];

  START_SET("a shown folder keeps no volume busy")
    NSString *folder = [NSString stringWithFormat: @"/dev/shm/wtp-busy-%d", (int)getpid()];
    struct stat root, shared;
    NSNumber *n;

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    if (stat("/", &root) != 0 || stat("/dev/shm", &shared) != 0 || root.st_dev == shared.st_dev)
      {
        SKIP("no second file system to stand for a volume")
      }
    [client waitUntilIdle: 20.0];
    ShWrite([folder stringByAppendingPathComponent: @"a.txt"], @"a");
    n = Open(client, folder);
    PASS(n != nil && [Held(folder) length] == 0,
         "S-CORE-043 the window holds no descriptor on its volume (%s)", WTPStr(Held(folder)))
    [client.app closeWindow: n];
    [client waitUntilIdle: 10.0];
    [fm removeItemAtPath: folder error: NULL];
  END_SET("a shown folder keeps no volume busy")

  START_SET("expanding archives")
    NSString *root = ShFixture(@"expand");
    NSArray *titles, *added;
    NSNumber *n;

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    ShWrite([root stringByAppendingPathComponent: @"src/a.txt"], @"hello");
    ShWrite([root stringByAppendingPathComponent: @"plain.txt"], @"plain");
    ShSh([NSString stringWithFormat: @"cd '%@/src' && tar -czf ../box.tar.gz a.txt && cd .. && "
                                     @"rm -r src", root], NULL);
    n = Open(client, root);
    titles = ContextTitles(client, n, @"box.tar.gz");
    PASS([titles containsObject: @"Extract"]
             && [[titles filteredArrayUsingPredicate:
                      [NSPredicate predicateWithFormat: @"SELF BEGINSWITH 'Compress'"]] count] == 0,
         "S-OPS-702 an archive offers Extract in place of Compress (%s)", WTPStr(titles))
    titles = ContextTitles(client, n, @"plain.txt");
    PASS(![titles containsObject: @"Extract"], "S-OPS-702 another file does not (%s)",
         WTPStr(titles))
    added = Extract(client, n, root, @"box.tar.gz");
    PASS([added isEqual: [NSArray arrayWithObject: @"box"]]
             && [fm fileExistsAtPath: [root stringByAppendingPathComponent: @"box/a.txt"]],
         "S-OPS-702 Extract makes a folder named after the archive (%s)", WTPStr(added))
    added = Extract(client, n, root, @"box.tar.gz");
    PASS([added isEqual: [NSArray arrayWithObject: @"box 2"]],
         "S-OPS-702 and numbers it when the name is taken (%s)", WTPStr(added))
    [client.app closeWindow: n];
    [client waitUntilIdle: 10.0];
    [fm removeItemAtPath: root error: NULL];
  END_SET("expanding archives")

  START_SET("a mounted volume")
    NSString *image;
    NSNumber *n;
    NSDictionary *item;
    NSDate *until;
    NSRect r;
    NSInteger ink;
    BOOL modal = NO;

    if (client == nil || ![fm fileExistsAtPath: VOLUME @"/marker"])
      {
        SKIP("no volume mounted at /media/WTPVOL")
      }
    n = Open(client, VOLUME);
    /* Clear of the Dock, which would cover the path bar. */
    [client.app setFrame: @"{{40, 160}, {700, 380}}" ofWindow: n];
    [client waitUntilIdle: 10.0];
    ink = PathBarInk([client windowForPath: VOLUME],
                     [NSTemporaryDirectory() stringByAppendingPathComponent: @"wtp-volume.png"]);
    PASS(ink > 0 && ink < 140, "S-VIEW-346 the path bar of a volume starts at the volume (ink %ld)",
         (long)ink)
    PASS([Held(VOLUME) length] == 0, "S-CORE-043 the window of a volume keeps it free (%s)",
         WTPStr(Held(VOLUME)))
    [client.app closeWindow: n];
    [client waitUntilIdle: 10.0];

    /* An image onto a volume that takes no files is answered (S-ISO-005).
     * Not asked of the old application, whose answer holds the protocol up
     * for good. */
    if (!WTPTargetIsOldApp())
      {
    image = [NSHomeDirectory() stringByAppendingPathComponent: @"wtp.iso"];
    ShWrite(image, @"not a real image");
    n = Open(client, [VOLUME stringByDeletingLastPathComponent]);
    item = ShItemNamed(client, n, @"WTPVOL");
    PASS(item != nil, "the volume shows in its folder")
    r = NSRectFromString([item objectForKey: WTPItemFrame]);
    [client.app dropPayload: [NSDictionary dictionaryWithObject: [NSArray arrayWithObject: image]
                                                         forKey: WTPDropPaths]
                   inWindow: n
                    atPoint: NSStringFromPoint(NSMakePoint(NSMidX(r), NSMidY(r)))];
    until = [NSDate dateWithTimeIntervalSinceNow: 10.0];
    while (!modal && [until timeIntervalSinceNow] > 0)
      {
        for (NSDictionary *w in ShWindows(client))
          {
            if ([[w objectForKey: WTPWindowModal] boolValue])
              {
                modal = YES;
                ShSh([NSString stringWithFormat: @"import -window root '%@'",
                          [NSTemporaryDirectory()
                              stringByAppendingPathComponent: @"wtp-refusal.png"]], NULL);
                [client.app pressButton: @"OK" inWindow: [w objectForKey: WTPWindowNumber]];
              }
          }
        usleep(200000);
      }
    /* The alert's own words cannot be read through the protocol. */
    PASS(modal, "S-ISO-005 a read-only volume answers a dropped image with an alert")
    [client waitUntilIdle: 10.0];
    [client.app closeWindow: n];
    [fm removeItemAtPath: image error: NULL];
      }
  END_SET("a mounted volume")

  [pool release];
  return 0;
}
