/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_FolderInfoState.m - folder state that comes from or goes to other
 * systems besides the bwsp and vstl records: the window rectangle of a
 * folder's own Finder information, which opens a folder without records
 * there and is never written (S-VIEW-325), and the background picture,
 * stored as an alias record in the icon options so it travels with the
 * folder, the record of a picture on another system written back as it was
 * (S-VIEW-334).  Black box: stores are seeded and parsed with the DSStore
 * library, the application is driven through WTP. */

#import "Testing.h"
#import "WTPExpect.h"
#import "MiscSupport.h"
#include <sys/xattr.h>

static WTPClient *client;

static NSData *finderInfo(NSString *path)
{
  char buf[64];
  ssize_t n = getxattr([path fileSystemRepresentation], "user.com.apple.FinderInfo", buf, sizeof buf);

  return n > 0 ? [NSData dataWithBytes: buf length: n] : nil;
}

/* The icon options record of the folder name in dir. */
static NSDictionary *iconRecord(NSString *dir, NSString *name)
{
  id v = MSRecord(dir, name, @"icvp");

  if (![v isKindOfClass: [NSData class]])
    {
      return nil;
    }
  return [NSPropertyListSerialization propertyListFromData: v
                                          mutabilityOption: NSPropertyListImmutable
                                                    format: NULL
                                          errorDescription: NULL];
}

static BOOL dataHolds(NSData *d, NSString *s)
{
  NSData *needle = [s dataUsingEncoding: NSUTF8StringEncoding];
  const char *b = [d bytes];
  NSUInteger i;

  for (i = 0; [d length] >= [needle length] && i <= [d length] - [needle length]; i++)
    {
      if (memcmp(b + i, [needle bytes], [needle length]) == 0)
        {
          return YES;
        }
    }
  return NO;
}

/* The finder106 reference files, through the Fixtures link of Tests. */
static NSString *refDir(void)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [fm currentDirectoryPath];
  int up;

  for (up = 0; up < 6; up++)
    {
      NSString *fx = [dir stringByAppendingPathComponent: @"Fixtures"];

      /* The runner links Fixtures to the checkout's Tests. */
      if ([fm fileExistsAtPath: fx])
        {
          return [[[fx stringByResolvingSymlinksInPath] stringByDeletingLastPathComponent]
                   stringByAppendingPathComponent: @"GWMetadata/interop/fixtures/finder106"];
        }
      dir = [dir stringByDeletingLastPathComponent];
    }
  return @"/nonexistent";
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];

  client = [WTPClient connectWithTimeout: 3.0];

  START_SET("S-VIEW-325 a folder's Finder information places its window")
    NSString *root, *folder;
    NSNumber *win = nil;
    NSDictionary *w;
    NSRect frame;
    NSData *seeded;
    unsigned char raw[32] = { 0 };

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    root = MSFreshRoot(@"folderinfo");
    folder = [root stringByAppendingPathComponent: @"placed"];
    [fm createDirectoryAtPath: folder withIntermediateDirectories: YES attributes: nil error: NULL];
    MSWriteFile(folder, @"a.txt", @"x");
    /* frRect top 100, left 50, bottom 400, right 650 (y down); frView list. */
    raw[1] = 100; raw[3] = 50; raw[4] = 0x01; raw[5] = 0x90; raw[6] = 0x02; raw[7] = 0x8a;
    raw[15] = 1;
    seeded = [NSData dataWithBytes: raw length: 32];
    if (setxattr([folder fileSystemRepresentation], "user.com.apple.FinderInfo", raw, 32, 0) != 0)
      {
        SKIP("the file system keeps no extended attributes")
      }
    MSOpen(client, folder, YES, &win);
    /* The old application may answer before its window is up. */
    MS_POLL(win != nil && [MSPlain([client windowNumbered: win]) objectForKey: WTPWindowFrame] != nil,
            10.0);
    w = win != nil ? MSPlain([client windowNumbered: win]) : nil;
    frame = NSRectFromString([w objectForKey: WTPWindowFrame]);
    /* The content rectangle is 50, 100 to 650, 400 from the top of the
     * 600 point screen; the old application reports no content rectangle,
     * its frame shares the left, bottom and width with it. */
    PASS(fabs(frame.origin.x - 50) <= 2 && fabs(frame.origin.y - 200) <= 2
         && fabs(frame.size.width - 600) <= 2,
         "S-VIEW-325 a folder without records opens where its Finder information says (%s)",
         WTPStr([w objectForKey: WTPWindowFrame]))
    PASS([[w objectForKey: WTPWindowViewType] isEqual: WTPViewTypeIcon],
         "S-VIEW-325 its view code chooses no view (%s)", WTPStr([w objectForKey: WTPWindowViewType]))
    if (win != nil)
      {
        [client.app closeWindow: win];
        [client waitUntilIdle: 30.0];
      }
    sleep(1);
    PASS([finderInfo(folder) isEqual: seeded],
         "S-VIEW-325 closing the window leaves the Finder information as it was")
    [fm removeItemAtPath: root error: NULL];
  END_SET("S-VIEW-325 a folder's Finder information places its window")

  START_SET("S-VIEW-334 the background picture is stored as an alias")
    NSString *root, *folder, *picture;
    NSNumber *win = nil;
    NSDictionary *icons;

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    root = MSFreshRoot(@"bgalias");
    folder = [root stringByAppendingPathComponent: @"pictured"];
    [fm createDirectoryAtPath: folder withIntermediateDirectories: YES attributes: nil error: NULL];
    MSWriteFile(folder, @"a.txt", @"x");
    picture = [root stringByAppendingPathComponent: @"backdrop.png"];
    [MSMakePNG(64, 64) writeToFile: picture atomically: YES];
    MSOpen(client, folder, YES, &win);
    PASS([WTPClient succeeded: [client.app setViewOption: @"backgroundPicture"
                                                 toValue: picture
                                                ofWindow: win]],
         "a picture is chosen for the folder")
    [client waitUntilIdle: 30.0];
    if (win != nil)
      {
        [client.app closeWindow: win];
        [client waitUntilIdle: 30.0];
      }
    MS_POLL([[iconRecord(root, @"pictured") objectForKey: @"backgroundType"] intValue] == 2, 10.0);
    icons = iconRecord(root, @"pictured");
    /* The old application's protocol hook shows the picture without storing it. */
    WTP_PASS_FIXED([[icons objectForKey: @"backgroundType"] intValue] == 2
                   && [[icons objectForKey: @"backgroundImageAlias"] isKindOfClass: [NSData class]]
                   && dataHolds([icons objectForKey: @"backgroundImageAlias"], @"backdrop.png"),
                   "S-VIEW-334",
                   "the icon options hold picture background and the picture's alias (%s)",
                   WTPStr(icons));
    [fm removeItemAtPath: root error: NULL];
  END_SET("S-VIEW-334 the background picture is stored as an alias")

  START_SET("S-VIEW-334 a picture on another system stays in the record")
    NSString *root, *folder;
    NSData *alias = [NSData dataWithContentsOfFile:
                              [refDir() stringByAppendingPathComponent:
                                          @"E12-finder-written-background.alias"]];
    NSMutableDictionary *seed;
    NSNumber *win = nil;
    NSDictionary *icons;
    DSStore *st;

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    if (alias == nil)
      {
        SKIP("the finder106 fixtures are not found")
      }
    root = MSFreshRoot(@"bgforeign");
    folder = [root stringByAppendingPathComponent: @"foreign"];
    [fm createDirectoryAtPath: folder withIntermediateDirectories: YES attributes: nil error: NULL];
    MSWriteFile(folder, @"a.txt", @"x");
    MSWriteFile(folder, @"bb.txt", @"xxxxxxxx");
    seed = [NSMutableDictionary dictionaryWithObjectsAndKeys:
      @"none", @"arrangeBy", [NSNumber numberWithDouble: 1], @"backgroundColorBlue",
      [NSNumber numberWithDouble: 1], @"backgroundColorGreen",
      [NSNumber numberWithDouble: 1], @"backgroundColorRed",
      [NSNumber numberWithInt: 2], @"backgroundType", alias, @"backgroundImageAlias",
      [NSNumber numberWithDouble: 0], @"gridOffsetX", [NSNumber numberWithDouble: 0], @"gridOffsetY",
      [NSNumber numberWithDouble: 54], @"gridSpacing", [NSNumber numberWithDouble: 64], @"iconSize",
      [NSNumber numberWithBool: YES], @"labelOnBottom", [NSNumber numberWithBool: YES], @"showIconPreview",
      [NSNumber numberWithBool: NO], @"showItemInfo", [NSNumber numberWithDouble: 12], @"textSize",
      [NSNumber numberWithInt: 0], @"viewOptionsVersion", nil];
    st = [DSStore createStoreAtPath: MSStorePath(root) withEntries: nil];
    [st setEntry: [DSStoreEntry plistEntryForFile: @"foreign" code: @"icvp" dictionary: seed]];
    [st save];
    MSOpen(client, folder, YES, &win);
    PASS([[client.app performMenuItem: @"View > Sort By > Size"] objectForKey: @"enabled"] != nil,
         "the icons are sorted, a change of the icon options")
    [client waitUntilIdle: 30.0];
    if (win != nil)
      {
        [client.app closeWindow: win];
        [client waitUntilIdle: 30.0];
      }
    MS_POLL(![[iconRecord(root, @"foreign") objectForKey: @"arrangeBy"] isEqual: @"none"], 10.0);
    icons = iconRecord(root, @"foreign");
    PASS(![[icons objectForKey: @"arrangeBy"] isEqual: @"none"],
         "the icon options were written again (%s)", WTPStr([icons objectForKey: @"arrangeBy"]))
    PASS([[icons objectForKey: @"backgroundImageAlias"] isEqual: alias]
         && [[icons objectForKey: @"backgroundType"] intValue] == 2,
         "S-VIEW-334 the alias of a picture this system does not have is written back unchanged")
    [fm removeItemAtPath: root error: NULL];
  END_SET("S-VIEW-334 a picture on another system stays in the record")

  [pool release];
  return 0;
}
