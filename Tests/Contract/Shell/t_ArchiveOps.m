/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_ArchiveOps.m - archives as file operations: Extract and Mount are in
 * the File menu and the context menu of an archive (S-OPS-702,
 * S-OPS-707), a compression and an extraction keep names with spaces and
 * accents, a double click extracts, both show in the progress panel and
 * Stop leaves nothing behind (S-OPS-209), and a mounted archive is a
 * volume on the desktop that ejects (S-OPS-707).  Labels, comments,
 * resource forks, quarantine and other attributes travel in the
 * "__MACOSX/._name" companions of a zip and the "._name" members of a tar
 * (S-OPS-709). */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ShellHelpers.h"

#include <sys/xattr.h>

/* Entries of dir not in known, hidden ones too, but not .DS_Store. */
static NSArray *NewEntries(NSString *dir, NSArray *known)
{
  NSMutableArray *out = [NSMutableArray array];
  NSArray *now = [[NSFileManager defaultManager] contentsOfDirectoryAtPath: dir error: NULL];
  NSUInteger i;

  for (i = 0; i < [now count]; i++)
    {
      NSString *n = [now objectAtIndex: i];

      if (![known containsObject: n] && ![n hasPrefix: @".DS_Store"])
        {
          [out addObject: n];
        }
    }
  return out;
}

/* New entries of dir, once some appeared and stayed the same for a while. */
static NSArray *WaitNewEntries(WTPClient *client, NSString *dir, NSArray *known,
                               NSTimeInterval timeout)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: timeout];
  NSArray *added = NewEntries(dir, known);

  while ([until timeIntervalSinceNow] > 0)
    {
      BOOL visible = NO;
      NSUInteger i;

      for (i = 0; i < [added count]; i++)
        {
          visible = visible || ![[added objectAtIndex: i] hasPrefix: @"."];
        }
      if (visible && [[client.app operations] count] == 0)
        {
          break;
        }
      [NSThread sleepForTimeInterval: 0.2];
      added = NewEntries(dir, known);
    }
  [client waitUntilIdle: 30.0];
  return NewEntries(dir, known);
}

static NSString *Center(NSDictionary *item)
{
  NSRect r = NSRectFromString([item objectForKey: WTPItemFrame]);

  return NSStringFromPoint(NSMakePoint(NSMidX(r), NSMidY(r)));
}

static NSArray *ContextTitles(WTPClient *client, NSNumber *window, NSString *name)
{
  return [ShPlain([client.app contextMenuItemsAtPoint: Center(ShItemNamed(client, window, name))
                                             inWindow: window]) valueForKey: WTPMenuTitle];
}

static void Select(WTPClient *client, NSNumber *window, NSString *name)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 10.0];

  while (ShItemNamed(client, window, name) == nil && [until timeIntervalSinceNow] > 0)
    {
      [NSThread sleepForTimeInterval: 0.2];
    }
  [client.app selectItems: [NSArray arrayWithObject: name] inWindow: window];
  [client waitUntilIdle: 10.0];
}

static BOOL MenuEnabled(WTPClient *client, NSString *path)
{
  return [[ShMenuItem(client, path) objectForKey: WTPMenuEnabled] boolValue];
}

/* The running operation of type, waiting up to timeout for it. */
static NSDictionary *WaitOperation(WTPClient *client, NSString *type, NSTimeInterval timeout)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: timeout];

  do
    {
      NSArray *ops = ShPlain([client.app operations]);
      NSUInteger i;

      for (i = 0; i < [ops count]; i++)
        {
          if ([[[ops objectAtIndex: i] objectForKey: WTPOperationType] isEqual: type])
            {
              return [ops objectAtIndex: i];
            }
        }
      [NSThread sleepForTimeInterval: 0.05];
    }
  while ([until timeIntervalSinceNow] > 0);
  return nil;
}

/* Presses Stop (titled x) in whichever panel shows one, waiting a while
 * for the panel; YES when pressed. */
static BOOL PressStop(WTPClient *client)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: 5.0];

  do
    {
      NSArray *panels = ShWindowsOfKind(client, WTPKindPanel);
      NSUInteger i;

      for (i = 0; i < [panels count]; i++)
        {
          NSNumber *w = [[panels objectAtIndex: i] objectForKey: WTPWindowNumber];

          if ([WTPClient succeeded: [client.app pressButton: @"x" inWindow: w]])
            {
              return YES;
            }
        }
      [NSThread sleepForTimeInterval: 0.1];
    }
  while ([until timeIntervalSinceNow] > 0);
  return NO;
}

/* The File menu item whose title starts with Compress (it names the items). */
static NSString *CompressPath(WTPClient *c)
{
  NSArray *m = ShMenu(c, @"File");
  NSUInteger i;

  for (i = 0; i < [m count]; i++)
    {
      if ([[[m objectAtIndex: i] objectForKey: WTPMenuTitle] hasPrefix: @"Compress"])
        {
          return [[m objectAtIndex: i] objectForKey: WTPMenuPath];
        }
    }
  return @"File > Compress";
}

static BOOL WaitOperationsGone(WTPClient *client, NSTimeInterval timeout)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: timeout];

  while ([[client.app operations] count] > 0 && [until timeIntervalSinceNow] > 0)
    {
      [NSThread sleepForTimeInterval: 0.2];
    }
  return [[client.app operations] count] == 0;
}

/* The mount point of the archivemount mount whose folder is named name. */
static NSString *ArchiveMount(NSString *name)
{
  NSString *table = [NSString stringWithContentsOfFile: @"/proc/self/mounts"
                                              encoding: NSUTF8StringEncoding
                                                 error: NULL];
  NSArray *lines = [table componentsSeparatedByString: @"\n"];
  NSUInteger i;

  for (i = 0; i < [lines count]; i++)
    {
      NSArray *f = [[lines objectAtIndex: i] componentsSeparatedByString: @" "];

      if ([f count] > 2 && [[f objectAtIndex: 2] isEqual: @"fuse.archivemount"])
        {
          NSString *point = [[f objectAtIndex: 1]
              stringByReplacingOccurrencesOfString: @"\\040" withString: @" "];

          if ([[point lastPathComponent] isEqual: name])
            {
              return point;
            }
        }
    }
  return nil;
}

/* Answers every modal panel with OK; answers the titles seen. */
static NSArray *AnswerAlerts(WTPClient *client, NSTimeInterval timeout)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: timeout];
  NSMutableArray *seen = [NSMutableArray array];

  do
    {
      NSArray *windows = ShWindows(client);
      NSUInteger i;

      for (i = 0; i < [windows count]; i++)
        {
          NSDictionary *w = [windows objectAtIndex: i];

          if ([[w objectForKey: WTPWindowModal] boolValue])
            {
              [seen addObject: [w objectForKey: WTPWindowTitle] ?: @""];
              [client.app pressButton: @"OK" inWindow: [w objectForKey: WTPWindowNumber]];
              [NSThread sleepForTimeInterval: 0.5];
            }
        }
      if ([seen count] > 0)
        {
          break;
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  while ([until timeIntervalSinceNow] > 0);
  return seen;
}

/* The user attribute name of path, nil when it has none. */
static NSData *Attr(NSString *path, NSString *name)
{
  const char *file = [path fileSystemRepresentation];
  const char *key = [[@"user." stringByAppendingString: name] UTF8String];
  char buffer[4096];
  ssize_t n = lgetxattr(file, key, buffer, sizeof buffer);

  return n < 0 ? nil : [NSData dataWithBytes: buffer length: (NSUInteger)n];
}

static void SetAttr(NSString *path, NSString *name, NSData *value)
{
  lsetxattr([path fileSystemRepresentation],
            [[@"user." stringByAppendingString: name] UTF8String],
            [value bytes], [value length], 0);
}

/* 32 bytes of FinderInfo with label color (1 to 7) in the flags. */
static NSData *LabelInfo(int color)
{
  unsigned char info[32];

  memset(info, 0, sizeof info);
  info[9] = (unsigned char)(color << 1);
  return [NSData dataWithBytes: info length: sizeof info];
}

static NSData *Bytes(NSString *text)
{
  return [text dataUsingEncoding: NSUTF8StringEncoding];
}

/* Whether path has exactly the attributes of want, by value. */
static BOOL HasAttrs(NSString *path, NSDictionary *want)
{
  NSEnumerator *e = [want keyEnumerator];
  NSString *name;

  while ((name = [e nextObject]) != nil)
    {
      if (![Attr(path, name) isEqual: [want objectForKey: name]])
        {
          return NO;
        }
    }
  return YES;
}

/* Every path below dir whose name starts with "._" or is "__MACOSX". */
static NSArray *Companions(NSString *dir)
{
  NSMutableArray *out = [NSMutableArray array];
  NSDirectoryEnumerator *e = [[NSFileManager defaultManager] enumeratorAtPath: dir];
  NSString *rel;

  while ((rel = [e nextObject]) != nil)
    {
      NSString *last = [rel lastPathComponent];

      if ([last hasPrefix: @"._"] || [last isEqual: @"__MACOSX"])
        {
          [out addObject: rel];
        }
    }
  return out;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  WTPClient *client = [WTPClient connectWithTimeout: 3.0];
  BOOL old = WTPTargetIsOldApp();
  BOOL haveTar = [ShSh(@"command -v bsdtar", NULL) length] > 0;
  NSString *odd = @"my files \u00fc";

  START_SET("Extract and Mount in the menus")
    NSString *root = ShFixture(@"archivemenus");
    NSNumber *n;
    NSArray *titles;

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    if (!haveTar)
      {
        SKIP("bsdtar is not installed")
      }
    [client waitUntilIdle: 20.0];
    ShWrite([root stringByAppendingPathComponent: @"src/a.txt"], @"hello");
    ShWrite([root stringByAppendingPathComponent: @"plain.txt"], @"plain");
    ShSh([NSString stringWithFormat: @"cd '%@' && bsdtar -czf box.tar.gz -C src a.txt && "
                                     @"gzip -c plain.txt > notes.txt.gz && rm -r src", root], NULL);
    [client.app openFolder: root newBrowser: YES];
    [client waitUntilIdle: 10.0];
    n = [ShViewerFor(client, root, 5.0) objectForKey: WTPWindowNumber];

    Select(client, n, @"box.tar.gz");
    WTP_PASS_FIXED(ShMenuItem(client, @"File > Extract") != nil
                     && MenuEnabled(client, @"File > Extract"),
                   "S-OPS-702", "File > Extract is there and enabled for an archive");
    WTP_PASS_FIXED(ShMenuItem(client, @"File > Mount") != nil
                     && MenuEnabled(client, @"File > Mount"),
                   "S-OPS-707", "File > Mount is there and enabled for an archive");
    titles = ContextTitles(client, n, @"box.tar.gz");
    PASS([titles containsObject: @"Extract"], "S-OPS-702 its context menu offers Extract (%s)",
         WTPStr(titles))
    WTP_PASS_FIXED([titles containsObject: @"Mount"], "S-OPS-707",
                   "and Mount (%s)", WTPStr(titles));

    Select(client, n, @"notes.txt.gz");
    titles = ContextTitles(client, n, @"notes.txt.gz");
    PASS([titles containsObject: @"Extract"],
         "S-OPS-702 a compressed file offers Extract (%s)", WTPStr(titles))
    PASS(![titles containsObject: @"Mount"], "S-OPS-707 but no Mount, it holds no folder (%s)",
         WTPStr(titles))

    Select(client, n, @"plain.txt");
    PASS(!MenuEnabled(client, @"File > Extract") && !MenuEnabled(client, @"File > Mount"),
         "S-OPS-702 neither is enabled for another file")
    titles = ContextTitles(client, n, @"plain.txt");
    PASS(![titles containsObject: @"Extract"] && ![titles containsObject: @"Mount"],
         "S-OPS-702 nor in its context menu (%s)", WTPStr(titles))
    ShCloseViewersUnder(client, root);
    [fm removeItemAtPath: root error: NULL];
  END_SET("Extract and Mount in the menus")

  START_SET("compress then extract")
    NSString *root = ShFixture(@"archiveround");
    NSString *folder = [root stringByAppendingPathComponent: odd];
    NSString *zip = [odd stringByAppendingString: @".zip"];
    NSNumber *n;
    NSArray *known, *added;

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    ShWrite([folder stringByAppendingPathComponent: @"a b.txt"], @"spaces");
    ShWrite([folder stringByAppendingPathComponent: @"-dash.txt"], @"dash");
    ShWrite([folder stringByAppendingPathComponent: @"sub/\u00e9t\u00e9.txt"], @"accents");
    [client.app openFolder: root newBrowser: YES];
    [client waitUntilIdle: 10.0];
    n = [ShViewerFor(client, root, 5.0) objectForKey: WTPWindowNumber];

    known = [fm contentsOfDirectoryAtPath: root error: NULL];
    Select(client, n, odd);
    [client.app performContextMenuItem: [NSString stringWithFormat: @"Compress \u201c%@\u201d", odd]
                               atPoint: Center(ShItemNamed(client, n, odd))
                              inWindow: n];
    added = WaitNewEntries(client, root, known, 30.0);
    PASS([added isEqual: [NSArray arrayWithObject: zip]],
         "S-OPS-701 Compress makes name.zip beside the folder, nothing else (%s)",
         WTPStr(added))

    [fm moveItemAtPath: folder
                toPath: [root stringByAppendingPathComponent: @"original"]
                 error: NULL];
    known = [fm contentsOfDirectoryAtPath: root error: NULL];
    Select(client, n, zip);
    [client.app performContextMenuItem: @"Extract"
                               atPoint: Center(ShItemNamed(client, n, zip))
                              inWindow: n];
    added = WaitNewEntries(client, root, known, 30.0);
    PASS([added isEqual: [NSArray arrayWithObject: odd]],
         "S-OPS-702 Extract gives back the one folder it holds (%s)", WTPStr(added))
    PASS([[NSString stringWithContentsOfFile:
                [folder stringByAppendingPathComponent: @"sub/\u00e9t\u00e9.txt"]
                                     encoding: NSUTF8StringEncoding error: NULL]
             isEqual: @"accents"]
           && [[NSString stringWithContentsOfFile:
                   [folder stringByAppendingPathComponent: @"-dash.txt"]
                                         encoding: NSUTF8StringEncoding error: NULL]
                isEqual: @"dash"]
           && [fm fileExistsAtPath: [folder stringByAppendingPathComponent: @"a b.txt"]],
         "S-OPS-701 the round trip keeps names with spaces, accents and dashes")

    /* A double click extracts beside the archive (the old application
     * browsed it through a helper instead, and asked to install it with a
     * modal alert that holds the protocol). */
    if (old)
      {
        WTP_PASS_FIXED(NO, "S-OPS-702", "a double click on an archive extracts it");
      }
    else
      {
        NSMutableDictionary *click = [NSMutableDictionary dictionary];

        known = [fm contentsOfDirectoryAtPath: root error: NULL];
        [click setObject: @"click" forKey: WTPMouseKind];
        [click setObject: Center(ShItemNamed(client, n, zip)) forKey: WTPMousePoint];
        [click setObject: [NSNumber numberWithInt: 2] forKey: WTPMouseClicks];
        [client.app mouse: click inWindow: n];
        added = WaitNewEntries(client, root, known, 30.0);
        PASS([added isEqual: [NSArray arrayWithObject:
                                [odd stringByAppendingString: @" 2"]]],
             "S-OPS-702 a double click extracts it, numbered beside the first (%s)",
             WTPStr(added))
      }
    ShCloseViewersUnder(client, root);
    [fm removeItemAtPath: root error: NULL];
  END_SET("compress then extract")

  START_SET("metadata travels in the archive")
    NSString *root = ShFixture(@"archivemeta");
    NSString *proj = [root stringByAppendingPathComponent: @"proj"];
    NSString *labeled = [proj stringByAppendingPathComponent: @"labeled.txt"];
    NSString *plainFile = [proj stringByAppendingPathComponent: @"plain.txt"];
    NSMutableDictionary *fileAttrs = [NSMutableDictionary dictionary];
    NSDictionary *folderAttrs;
    NSString *listing, *companion;
    NSNumber *n;
    NSArray *known, *added;
    NSEnumerator *e;
    NSString *name;

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    if (!haveTar)
      {
        SKIP("bsdtar is not installed")
      }
    ShWrite(labeled, @"labeled");
    ShWrite(plainFile, @"plain");
    ShWrite([proj stringByAppendingPathComponent: @"sub/inner.txt"], @"inner");
    [fileAttrs setObject: LabelInfo(6) forKey: @"com.apple.FinderInfo"];
    [fileAttrs setObject: Bytes(@"a comment of the item")
                  forKey: @"com.apple.metadata:kMDItemFinderComment"];
    [fileAttrs setObject: Bytes(@"resource fork bytes") forKey: @"com.apple.ResourceFork"];
    [fileAttrs setObject: Bytes(@"0081;5f000000;Browser;") forKey: @"com.apple.quarantine"];
    [fileAttrs setObject: Bytes(@"a note") forKey: @"org.example.note"];
    e = [fileAttrs keyEnumerator];
    while ((name = [e nextObject]) != nil)
      {
        SetAttr(labeled, name, [fileAttrs objectForKey: name]);
      }
    folderAttrs = [NSDictionary dictionaryWithObject: LabelInfo(2)
                                              forKey: @"com.apple.FinderInfo"];
    SetAttr(proj, @"com.apple.FinderInfo", LabelInfo(2));
    if (Attr(labeled, @"org.example.note") == nil)
      {
        [fm removeItemAtPath: root error: NULL];
        SKIP("the file system keeps no user attributes")
      }
    [client.app openFolder: root newBrowser: YES];
    [client waitUntilIdle: 10.0];
    n = [ShViewerFor(client, root, 5.0) objectForKey: WTPWindowNumber];

    known = [fm contentsOfDirectoryAtPath: root error: NULL];
    Select(client, n, @"proj");
    [client.app performMenuItem: CompressPath(client)];
    added = WaitNewEntries(client, root, known, 30.0);
    PASS([added isEqual: [NSArray arrayWithObject: @"proj.zip"]],
         "S-OPS-709 Compress makes proj.zip (%s)", WTPStr(added))
    listing = ShSh([NSString stringWithFormat: @"cd '%@' && bsdtar -tf proj.zip | sort", root],
                   NULL);
    PASS([listing rangeOfString: @"__MACOSX/proj/._labeled.txt\n"].location != NSNotFound
           && [listing rangeOfString: @"__MACOSX/._proj\n"].location != NSNotFound,
         "S-OPS-709 the zip holds a __MACOSX companion for the labelled file and folder (%s)",
         [listing UTF8String])
    PASS([listing rangeOfString: @"._plain.txt"].location == NSNotFound
           && [listing rangeOfString: @"._sub"].location == NSNotFound,
         "S-OPS-709 and none for items without metadata (%s)", [listing UTF8String])
    companion = ShSh([NSString stringWithFormat: @"cd '%@' && unzip -p proj.zip "
                                                 @"__MACOSX/proj/._labeled.txt | od -An -c | "
                                                 @"tr -d ' \\n'", root], NULL);
    PASS([companion hasPrefix: @"\\0005026\\a"]
           && [companion rangeOfString: @"q/0081;5f000000"].location != NSNotFound
           && [companion rangeOfString: @"resourceforkbytes"].location != NSNotFound,
         "S-OPS-709 the companion is AppleDouble with the fork and a q/ quarantine (%s)",
         [companion UTF8String])

    [fm moveItemAtPath: proj toPath: [root stringByAppendingPathComponent: @"original"]
                 error: NULL];
    known = [fm contentsOfDirectoryAtPath: root error: NULL];
    Select(client, n, @"proj.zip");
    [client.app performContextMenuItem: @"Extract"
                               atPoint: Center(ShItemNamed(client, n, @"proj.zip"))
                              inWindow: n];
    added = WaitNewEntries(client, root, known, 30.0);
    PASS([added isEqual: [NSArray arrayWithObject: @"proj"]],
         "S-OPS-709 Extract gives back the one folder, no __MACOSX beside it (%s)",
         WTPStr(added))
    PASS(HasAttrs(labeled, fileAttrs),
         "S-OPS-709 the file has its label, comment, fork, quarantine and attribute back")
    PASS(HasAttrs(proj, folderAttrs), "S-OPS-709 the folder has its label back")
    PASS(Attr(plainFile, @"com.apple.FinderInfo") == nil,
         "S-OPS-709 an item without metadata gets none")
    PASS([Companions(proj) count] == 0, "S-OPS-709 no companion is left in it (%s)",
         WTPStr(Companions(proj)))

    /* A tar carries the companion as "._name" beside the item. */
    ShSh([NSString stringWithFormat:
                     @"cd '%@' && mkdir -p t && echo tarred > t/f.txt && "
                     @"unzip -p proj.zip __MACOSX/proj/._labeled.txt > t/._f.txt && "
                     @"echo odd > t/._lone && bsdtar -cf t.tar t && rm -r t", root], NULL);
    known = [fm contentsOfDirectoryAtPath: root error: NULL];
    Select(client, n, @"t.tar");
    [client.app performContextMenuItem: @"Extract"
                               atPoint: Center(ShItemNamed(client, n, @"t.tar"))
                              inWindow: n];
    added = WaitNewEntries(client, root, known, 30.0);
    PASS([added isEqual: [NSArray arrayWithObject: @"t"]], "S-OPS-709 the tar extracts (%s)",
         WTPStr(added))
    PASS(HasAttrs([root stringByAppendingPathComponent: @"t/f.txt"], fileAttrs),
         "S-OPS-709 its ._ member gives the file its metadata")
    PASS([Companions([root stringByAppendingPathComponent: @"t"])
           isEqual: [NSArray arrayWithObject: @"._lone"]],
         "S-OPS-709 and is gone, while a file merely named ._lone stays (%s)",
         WTPStr(Companions([root stringByAppendingPathComponent: @"t"])))
    ShCloseViewersUnder(client, root);
    [fm removeItemAtPath: root error: NULL];
  END_SET("metadata travels in the archive")

  START_SET("Stop leaves nothing behind")
    NSString *root = ShFixture(@"archivestop");
    NSNumber *n;
    NSArray *known, *added;
    NSDictionary *op;

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    if (!haveTar)
      {
        SKIP("bsdtar is not installed")
      }
    if (old)
      {
        /* The old application compresses and extracts on its main
         * thread with no Stop and no row in its operations. */
        WTP_PASS_FIXED(NO, "S-OPS-209", "a compression shows in the progress panel and stops");
        WTP_PASS_FIXED(NO, "S-OPS-209", "an extraction shows in the progress panel and stops");
        [fm removeItemAtPath: root error: NULL];
        SKIP("the old application has no Stop for archives")
      }
    /* Random data, which compresses slowly; bzip2 also extracts slowly,
     * so both run long enough to be stopped. */
    ShSh([NSString stringWithFormat: @"mkdir -p '%@/big' '%@/held' && cd '%@' && "
                                     @"for i in 1 2 3 4; do head -c 40000000 /dev/urandom "
                                     @"> big/part$i; done && head -c 60000000 /dev/urandom "
                                     @"> held/data && bsdtar -cjf held.tar.bz2 held && rm -r held",
                   root, root, root], NULL);
    [client.app openFolder: root newBrowser: YES];
    [client waitUntilIdle: 10.0];
    n = [ShViewerFor(client, root, 5.0) objectForKey: WTPWindowNumber];

    known = [fm contentsOfDirectoryAtPath: root error: NULL];
    Select(client, n, @"big");
    [client.app performMenuItem: CompressPath(client)];
    op = WaitOperation(client, @"compress", 10.0);
    PASS(op != nil, "S-OPS-701 a compression is an operation (%s)", WTPStr(op))
    PASS(PressStop(client), "S-OPS-209 the progress panel offers Stop for it")
    PASS(WaitOperationsGone(client, 30.0), "S-OPS-209 and it stops")
    [client waitUntilIdle: 10.0];
    added = NewEntries(root, known);
    PASS([added count] == 0, "S-OPS-209 a stopped compression leaves nothing (%s)",
         WTPStr(added))

    [fm removeItemAtPath: [root stringByAppendingPathComponent: @"big"] error: NULL];
    known = [fm contentsOfDirectoryAtPath: root error: NULL];
    Select(client, n, @"held.tar.bz2");
    [client.app performMenuItem: @"File > Extract"];
    op = WaitOperation(client, @"extract", 10.0);
    PASS(op != nil, "S-OPS-702 an extraction is an operation (%s)", WTPStr(op))
    PASS(PressStop(client), "S-OPS-209 the progress panel offers Stop for it")
    PASS(WaitOperationsGone(client, 30.0), "S-OPS-209 and it stops")
    [client waitUntilIdle: 10.0];
    added = NewEntries(root, known);
    PASS([added count] == 0, "S-OPS-209 a stopped extraction leaves nothing (%s)",
         WTPStr(added))
    PASS([AnswerAlerts(client, 1.0) count] == 0, "S-OPS-209 and a Stop is no error to report")
    ShCloseViewersUnder(client, root);
    [fm removeItemAtPath: root error: NULL];
  END_SET("Stop leaves nothing behind")

  START_SET("a damaged archive")
    NSString *root = ShFixture(@"archivebad");
    NSNumber *n;
    NSArray *known, *titles;

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    ShWrite([root stringByAppendingPathComponent: @"bad.zip"], @"this is no archive at all");
    [client.app openFolder: root newBrowser: YES];
    [client waitUntilIdle: 10.0];
    n = [ShViewerFor(client, root, 5.0) objectForKey: WTPWindowNumber];
    known = [fm contentsOfDirectoryAtPath: root error: NULL];
    Select(client, n, @"bad.zip");
    [client.app performContextMenuItem: @"Extract"
                               atPoint: Center(ShItemNamed(client, n, @"bad.zip"))
                              inWindow: n];
    titles = AnswerAlerts(client, 20.0);
    PASS([titles count] == 1, "S-OPS-705 the failure is reported once (%s)", WTPStr(titles))
    [client waitUntilIdle: 20.0];
    PASS([NewEntries(root, known) count] == 0, "S-OPS-705 and nothing is left (%s)",
         WTPStr(NewEntries(root, known)))
    ShCloseViewersUnder(client, root);
    [fm removeItemAtPath: root error: NULL];
  END_SET("a damaged archive")

  START_SET("a mounted archive")
    NSString *root = ShFixture(@"archivemount");
    NSString *point;
    NSNumber *n, *desk;
    NSDate *until;
    NSDictionary *volume;

    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    if (!haveTar || [ShSh(@"command -v archivemount", NULL) length] == 0
        || ![fm isWritableFileAtPath: @"/dev/fuse"])
      {
        SKIP("archivemount or FUSE is not available")
      }
    if (old)
      {
        WTP_PASS_FIXED(NO, "S-OPS-707", "Mount shows an archive as a volume");
        [fm removeItemAtPath: root error: NULL];
        SKIP("the old application has no Mount")
      }
    ShWrite([root stringByAppendingPathComponent: @"src/inside.txt"], @"mounted");
    ShSh([NSString stringWithFormat: @"cd '%@' && bsdtar -czf 'Photos 26.tar.gz' -C src "
                                     @"inside.txt && rm -r src", root], NULL);
    [client.app openFolder: root newBrowser: YES];
    [client waitUntilIdle: 10.0];
    n = [ShViewerFor(client, root, 5.0) objectForKey: WTPWindowNumber];
    Select(client, n, @"Photos 26.tar.gz");
    [client.app performMenuItem: @"File > Mount"];
    until = [NSDate dateWithTimeIntervalSinceNow: 20.0];
    while ((point = ArchiveMount(@"Photos 26")) == nil && [until timeIntervalSinceNow] > 0)
      {
        [NSThread sleepForTimeInterval: 0.2];
      }
    PASS(point != nil, "S-OPS-707 Mount mounts the archive on a folder of its name (%s)",
         WTPStr(point))
    PASS(point != nil
           && [[NSString stringWithContentsOfFile:
                   [point stringByAppendingPathComponent: @"inside.txt"]
                                         encoding: NSUTF8StringEncoding error: NULL]
                isEqual: @"mounted"],
         "S-OPS-707 that shows what it holds")
    PASS(point != nil && ShViewerFor(client, point, 10.0) != nil,
         "S-OPS-707 and opens a window on it")
    desk = [[ShWindowsOfKind(client, WTPKindDesktop) firstObject] objectForKey: WTPWindowNumber];
    until = [NSDate dateWithTimeIntervalSinceNow: 10.0];
    while ((volume = ShItemNamed(client, desk, @"Photos 26")) == nil
           && [until timeIntervalSinceNow] > 0)
      {
        [NSThread sleepForTimeInterval: 0.2];
      }
    PASS(volume != nil, "S-OPS-707 the volume is on the desktop")
    if (volume != nil)
      {
        [client.app selectItems: [NSArray arrayWithObject: @"Photos 26"] inWindow: desk];
        [client waitUntilIdle: 10.0];
        PASS(MenuEnabled(client, @"File > Eject"), "S-OPS-707 and can be ejected")
        [client.app performMenuItem: @"File > Eject"];
        until = [NSDate dateWithTimeIntervalSinceNow: 20.0];
        while (ArchiveMount(@"Photos 26") != nil && [until timeIntervalSinceNow] > 0)
          {
            [NSThread sleepForTimeInterval: 0.2];
          }
        PASS(ArchiveMount(@"Photos 26") == nil, "S-OPS-707 Eject unmounts it")
      }
    if (ArchiveMount(@"Photos 26") != nil)
      {
        ShSh([NSString stringWithFormat: @"fusermount -u '%@' || fusermount3 -u '%@'",
                       ArchiveMount(@"Photos 26"), ArchiveMount(@"Photos 26")], NULL);
      }
    ShCloseViewersUnder(client, root);
    [fm removeItemAtPath: root error: NULL];
  END_SET("a mounted archive")

  [pool release];
  return 0;
}
