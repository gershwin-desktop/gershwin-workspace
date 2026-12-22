/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_DSStoreState.m - what the application reads from and leaves in a
 * folder's .DS_Store: Q-A-0282, Q-B-0080, Q-C-0027, Q-C-0037, Q-C-0041,
 * Q-C-0044, Q-C-0045, Q-C-0047, Q-C-0048, Q-C-0049.  Black box: stores are
 * seeded and parsed with the DSStore library, the application is driven
 * through WTP. */

#import "Testing.h"
#import "WTPExpect.h"
#import "MiscSupport.h"

static WTPClient *client;

static void seedStore(NSString *dir, NSArray *entries)
{
  DSStore *st = [DSStore createStoreAtPath: MSStorePath(dir) withEntries: nil];
  NSUInteger i;

  for (i = 0; i < [entries count]; i++)
    {
      [st setEntry: [entries objectAtIndex: i]];
    }
  [st save];
}

static DSStoreEntry *plistRec(NSString *code, NSDictionary *d)
{
  return [DSStoreEntry plistEntryForFile: @"." code: code dictionary: d];
}

/* Open, switch views and close once more, then wait until the application
 * has written the icon positions of a file the store did not know yet, so
 * that at least one save cycle took place. */
static BOOL exercise(NSString *dir)
{
  NSNumber *win = nil;
  NSArray *acts = [NSArray arrayWithObjects: @"View > Clean Up", @"View > as List",
                                             @"View > as Columns", @"View > as Icons", nil];
  NSUInteger i;

  MSOpen(client, dir, YES, &win);
  for (i = 0; i < [acts count]; i++)
    {
      [client.app performMenuItem: [acts objectAtIndex: i]];
      [client waitUntilIdle: 30.0];
    }
  MS_POLL(MSRecord(dir, @"new.txt", @"Iloc") != nil, 10.0);
  if (win != nil)
    {
      [client.app closeWindow: win];
      [client waitUntilIdle: 30.0];
    }
  return MSRecord(dir, @"new.txt", @"Iloc") != nil;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];

  client = [WTPClient connectWithTimeout: 3.0];

  START_SET("Q-A-0282 atomic store write")
    NSString *root;
    NSNumber *win = nil;
    NSNumber *before;
    NSMutableSet *seenTemps = [NSMutableSet set];
    NSDate *deadline;
    NSArray *left;
    NSUInteger i;
    BOOL replaced = NO;

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    root = MSFreshRoot(@"dsatomic");
    MSWriteFile(root, @"a.txt", @"x");
    MSWriteFile(root, @"new.txt", @"x");
    seedStore(root, [NSArray arrayWithObject: [DSStoreEntry iconLocationEntryForFile: @"a.txt"
                                                                                  x: 7
                                                                                  y: 7]]);
    before = MSInode(MSStorePath(root));
    MSOpen(client, root, YES, &win);
    [client.app performMenuItem: @"View > Clean Up"];
    deadline = [NSDate dateWithTimeIntervalSinceNow: 15.0];
    /* Watch the folder while the save happens: a temporary name may show. */
    while ([deadline timeIntervalSinceNow] > 0)
      {
        NSArray *names = [fm contentsOfDirectoryAtPath: root error: NULL];

        for (i = 0; i < [names count]; i++)
          {
            NSString *n = [names objectAtIndex: i];

            if ([n hasPrefix: @".DS_Store"] && ![n isEqualToString: @".DS_Store"])
              {
                [seenTemps addObject: n];
              }
          }
        if (MSRecord(root, @"new.txt", @"Iloc") != nil)
          {
            replaced = ![MSInode(MSStorePath(root)) isEqual: before];
            break;
          }
        [NSThread sleepForTimeInterval: 0.002];
      }
    [client waitUntilIdle: 30.0];
    PASS(MSRecord(root, @"new.txt", @"Iloc") != nil, "Q-A-0282 the store was saved")
    PASS(replaced, "Q-A-0282 the saved store is a new file renamed over the old one")
    left = [fm contentsOfDirectoryAtPath: root error: NULL];
    PASS([left count] == 3 && [left containsObject: @".DS_Store"],
         "Q-A-0282 no temporary file is left behind (%s)", WTPStr(left))
    if ([seenTemps count] > 0)
      {
        NSString *t = [seenTemps anyObject];

        PASS([t length] == [@".DS_Store" length] + 6,
             "Q-A-0282 the temporary name adds six characters (%s)", WTPStr(t))
      }
    PASS(MSLoadStore(root) != nil, "Q-A-0282 the saved store parses")
    if (win != nil)
      {
        [client.app closeWindow: win];
      }
  END_SET("Q-A-0282 atomic store write")

  START_SET("Q-B-0080 batch of many positions survives")
    NSString *root;
    NSMutableArray *seed = [NSMutableArray array];
    NSUInteger i, found = 0;
    BOOL ok;

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    root = MSFreshRoot(@"dsbatch");
    for (i = 0; i < 150; i++)
      {
        NSString *n = [NSString stringWithFormat: @"f%03u.txt", (unsigned)i];

        MSWriteFile(root, n, @"x");
        [seed addObject: [DSStoreEntry iconLocationEntryForFile: n x: 20 + (int)i y: 30]];
      }
    MSWriteFile(root, @"new.txt", @"x");
    seedStore(root, seed);
    ok = exercise(root);
    PASS(ok, "Q-B-0080 the batch write completed")
    PASS([client.app wtpVersion] == WTPProtocolVersion, "Q-B-0080 the application survived the batch")
    for (i = 0; i < 150; i++)
      {
        if (MSRecord(root, [NSString stringWithFormat: @"f%03u.txt", (unsigned)i], @"Iloc") != nil)
          {
            found++;
          }
      }
    PASS(found == 150, "Q-B-0080 every stored position is still there (%lu of 150)",
         (unsigned long)found)
  END_SET("Q-B-0080 batch of many positions survives")

  START_SET("Q-C-0027 modern records win over legacy ones")
    NSString *root;
    NSNumber *win = nil;
    NSDictionary *w;
    NSRect fr;

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    root = MSFreshRoot(@"dslegacy1");
    MSWriteFile(root, @"a.txt", @"x");
    seedStore(root,
              [NSArray arrayWithObjects:
                  [DSStoreEntry browserWindowEntryForFile: @"."
                                             windowBounds: NSMakeRect(100, 120, 480, 360)
                                             sidebarWidth: 140],
                  [DSStoreEntry windowGeometryEntryForFile: @"."
                                                      rect: NSMakeRect(10, 20, 300, 400)
                                                 viewStyle: @"icnv"],
                  nil]);
    w = MSOpen(client, root, YES, &win);
    fr = MSContentOf(w);
    /* Finder's rule (S-VIEW-329, evidence E7): the stored height is the
     * content height plus its 22 point title bar. */
    WTP_PASS_FIXED(w != nil && fr.size.width == 480 && fr.size.height == 360 - 22, "Q-C-0027",
                   "bwsp decides the content size although fwi0 is present, 480 x 338 for "
                   "WindowBounds 480 x 360 (%s)",
                   WTPStr([w objectForKey: WTPWindowContentRect]));
    [client.app closeWindow: win];
    [client waitUntilIdle: 30.0];

    root = MSFreshRoot(@"dslegacy2");
    MSWriteFile(root, @"a.txt", @"x");
    seedStore(root, [NSArray arrayWithObject:
                                 [DSStoreEntry windowGeometryEntryForFile: @"."
                                                                     rect: NSMakeRect(10, 20, 300, 400)
                                                                viewStyle: @"icnv"]]);
    w = MSOpen(client, root, YES, &win);
    fr = MSContentOf(w);
    /* fwi0 is the content rectangle itself, counted from the top. */
    WTP_PASS_FIXED(w != nil && fr.origin.x == 10 && fr.size.width == 300 && fr.size.height == 400,
                   "Q-C-0027", "fwi0 alone is still read as a content rectangle (%s)",
                   WTPStr([w objectForKey: WTPWindowContentRect]));
    [client.app closeWindow: win];
    [client waitUntilIdle: 30.0];
  END_SET("Q-C-0027 modern records win over legacy ones")

  START_SET("S-VIEW-329 the stored window record follows Finder's formula")
    NSString *root;
    NSNumber *win = nil;
    NSDictionary *w, *bwsp;
    NSRect content;

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    root = MSFreshRoot(@"dsformula");
    MSWriteFile(root, @"a.txt", @"x");
    seedStore(root, [NSArray arrayWithObject:
                                 plistRec(@"bwsp", [NSDictionary dictionaryWithObjectsAndKeys:
                                                                     @"{{100, 120}, {480, 382}}",
                                                                     @"WindowBounds", nil])]);
    w = MSOpen(client, root, YES, &win);
    content = MSContentOf(w);
    [client.app performMenuItem: @"View > as List"];
    [client waitUntilIdle: 30.0];
    [client.app closeWindow: win];
    [client waitUntilIdle: 30.0];
    bwsp = MSPlistRecord(root, @"bwsp");
    /* The record is the measured content rectangle, taller by 22 points,
     * spelled the way other file managers parse it. */
    {
      NSString *want =
          [NSString stringWithFormat:@"{{%g, %g}, {%g, %g}}", content.origin.x, content.origin.y,
                                     content.size.width, content.size.height + 22];

      WTP_PASS_FIXED([[bwsp objectForKey:@"WindowBounds"] isEqual:want], "S-VIEW-329",
                     "WindowBounds written back is %s (%s)", WTPStr(want),
                     WTPStr([bwsp objectForKey:@"WindowBounds"]));
      PASS([[bwsp objectForKey:@"WindowBounds"] hasPrefix:@"{{"], "S-VIEW-329 %s",
           "WindowBounds is written in the {{x, y}, {w, h}} form");
    }
  END_SET("S-VIEW-329 the stored window record follows Finder's formula")

  START_SET("Q-C-0037 / Q-C-0044 what the application writes")
    NSString *root;
    NSArray *codes;
    NSArray *folderCodes;
    NSArray *legacy = [NSArray arrayWithObjects: @"icvo", @"fwi0", @"fwsw", @"BKGD", @"lsvo", nil];
    NSArray *viewOptions = [NSArray arrayWithObjects: @"icvp", @"lsvp", @"icvo", nil];
    NSUInteger i;
    BOOL anyLegacy = NO, anyOptions = NO;

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    root = MSFreshRoot(@"dswritten");
    MSWriteFile(root, @"a.txt", @"x");
    MSWriteFile(root, @"new.txt", @"x");
    PASS(exercise(root), "Q-C-0037 a store is created for a folder that had none")
    codes = MSCodes(root, @"new.txt");
    folderCodes = MSCodes(root, @".");
    for (i = 0; i < [legacy count]; i++)
      {
        if ([codes containsObject: [legacy objectAtIndex: i]]
            || [folderCodes containsObject: [legacy objectAtIndex: i]])
          {
            anyLegacy = YES;
          }
      }
    PASS(!anyLegacy, "Q-C-0037 no pre-10.6 record is written (%s / %s)", WTPStr(codes), WTPStr(folderCodes))
    for (i = 0; i < [viewOptions count]; i++)
      {
        if ([folderCodes containsObject: [viewOptions objectAtIndex: i]])
          {
            anyOptions = YES;
          }
      }
    PASS(!anyOptions,
         "Q-C-0044 icon size, label position and arrangement are not written from defaults (%s)",
         WTPStr(folderCodes))
  END_SET("Q-C-0037 / Q-C-0044 what the application writes")

  START_SET("Q-C-0045 toolbar flag selects the window kind")
    NSString *root;
    NSNumber *win = nil;
    NSDictionary *w;

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    root = MSFreshRoot(@"dstoolbar0");
    MSWriteFile(root, @"a.txt", @"x");
    seedStore(root, [NSArray arrayWithObject:
                                 plistRec(@"bwsp", [NSDictionary dictionaryWithObjectsAndKeys:
                                                                     @"{{100, 120}, {480, 360}}",
                                                                     @"WindowBounds",
                                                                     [NSNumber numberWithBool: NO],
                                                                     @"ShowToolbar", nil])]);
    w = MSOpen(client, root, NO, &win);
    PASS([[w objectForKey: WTPWindowSpatial] boolValue]
             && ![[w objectForKey: WTPWindowToolbar] boolValue],
         "Q-C-0045 ShowToolbar 0 opens a spatial window")
    [client.app closeWindow: win];
    [client waitUntilIdle: 30.0];

    root = MSFreshRoot(@"dstoolbarnone");
    MSWriteFile(root, @"a.txt", @"x");
    w = MSOpen(client, root, NO, &win);
    PASS(w != nil && ![[w objectForKey: WTPWindowSpatial] boolValue],
         "Q-C-0045 no stored flag uses the default of the viewer kind (browsing)")
    [client.app closeWindow: win];
    [client waitUntilIdle: 30.0];
  END_SET("Q-C-0045 toolbar flag selects the window kind")

  START_SET("Q-C-0041 both window kinds show a folder alike")
    NSString *root;
    NSNumber *spatialWin = nil, *browseWin = nil;
    NSDictionary *spatial, *browse;
    NSArray *si, *bi;
    NSRect sr, br;

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    root = MSFreshRoot(@"dsboth");
    MSWriteFile(root, @"a.txt", @"x");
    seedStore(root,
              [NSArray arrayWithObjects:
                  plistRec(@"bwsp", [NSDictionary dictionaryWithObjectsAndKeys:
                                                      @"{{100, 120}, {480, 360}}", @"WindowBounds",
                                                      [NSNumber numberWithBool: NO], @"ShowToolbar", nil]),
                  plistRec(@"icvp", [NSDictionary dictionaryWithObjectsAndKeys:
                                                      [NSNumber numberWithInt: 64], @"iconSize", nil]),
                  nil]);
    spatial = MSOpen(client, root, NO, &spatialWin);
    browse = MSOpen(client, root, YES, &browseWin);
    PASS([[spatial objectForKey: WTPWindowSpatial] boolValue]
             && ![[browse objectForKey: WTPWindowSpatial] boolValue],
         "Q-C-0041 the same folder opened as a spatial and as a browsing window")
    si = MSPlain([client.app itemsInWindow: spatialWin]);
    bi = MSPlain([client.app itemsInWindow: browseWin]);
    sr = [si count] > 0 ? MSFrameOf([si objectAtIndex: 0], WTPItemIconFrame) : NSZeroRect;
    br = [bi count] > 0 ? MSFrameOf([bi objectAtIndex: 0], WTPItemIconFrame) : NSZeroRect;
    PASS(sr.size.width == 64 && br.size.width == 64
             && [[spatial objectForKey: WTPWindowViewType] isEqual: [browse objectForKey: WTPWindowViewType]],
         "Q-C-0041 both windows apply the stored icon size 64 (%g, %g) and the same view type",
         sr.size.width, br.size.width)
    [client.app closeWindow: spatialWin];
    [client.app closeWindow: browseWin];
    [client waitUntilIdle: 30.0];
  END_SET("Q-C-0041 both window kinds show a folder alike")

  START_SET("Q-C-0047 / Q-C-0048 / Q-C-0049 untouched view records are kept")
    NSString *root;
    NSDictionary *icvpIn, *lsvpIn, *icvpBefore, *lsvpBefore;
    NSDictionary *columns;

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    root = MSFreshRoot(@"dskeep");
    MSWriteFile(root, @"a.txt", @"x");
    MSWriteFile(root, @"new.txt", @"x");
    icvpIn = [NSDictionary dictionaryWithObjectsAndKeys:
                               [NSNumber numberWithInt: 80], @"gridSpacing",
                               @"dateAdded", @"arrangeBy",
                               [NSNumber numberWithInt: 64], @"iconSize", nil];
    columns = [NSDictionary dictionaryWithObjectsAndKeys:
                  [NSDictionary dictionaryWithObjectsAndKeys: [NSNumber numberWithInt: 0], @"index",
                                [NSNumber numberWithBool: YES], @"visible",
                                [NSNumber numberWithInt: 300], @"width", nil], @"name",
                  [NSDictionary dictionaryWithObjectsAndKeys: [NSNumber numberWithInt: 1], @"index",
                                [NSNumber numberWithBool: NO], @"visible",
                                [NSNumber numberWithInt: 181], @"width", nil], @"dateModified",
                  [NSDictionary dictionaryWithObjectsAndKeys: [NSNumber numberWithInt: 2], @"index",
                                [NSNumber numberWithBool: YES], @"visible",
                                [NSNumber numberWithInt: 115], @"width", nil], @"kind",
                  nil];
    lsvpIn = [NSDictionary dictionaryWithObjectsAndKeys: columns, @"columns", @"name", @"sortColumn",
                           [NSNumber numberWithInt: 12], @"textSize", nil];
    seedStore(root, [NSArray arrayWithObjects: plistRec(@"icvp", icvpIn), plistRec(@"lsvp", lsvpIn), nil]);
    icvpBefore = MSPlistRecord(root, @"icvp");
    lsvpBefore = MSPlistRecord(root, @"lsvp");
    PASS(icvpBefore != nil && lsvpBefore != nil, "Q-C-0047 the seeded records parse")
    PASS(exercise(root), "Q-C-0047 the application saved the folder once")
    PASS([MSPlistRecord(root, @"icvp") isEqual: icvpBefore]
             && [[MSPlistRecord(root, @"icvp") objectForKey: @"gridSpacing"] intValue] == 80,
         "Q-C-0047 the stored grid spacing is kept (80)")
    PASS([[MSPlistRecord(root, @"icvp") objectForKey: @"arrangeBy"] isEqual: @"dateAdded"],
         "Q-C-0048 an arrangement the view cannot show is kept as stored")
    PASS([MSPlistRecord(root, @"lsvp") isEqual: lsvpBefore],
         "Q-C-0049 the list record, with its hidden column at its place, is kept")
  END_SET("Q-C-0047 / Q-C-0048 / Q-C-0049 untouched view records are kept")

  [pool release];
  return 0;
}
