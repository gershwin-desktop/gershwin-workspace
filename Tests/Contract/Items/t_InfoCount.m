/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_InfoCount.m - Get Info counts a folder's items as its window lists them
 * (S-INSP-104): the folder store, "._" sidecars, "Icon\r" and "__MACOSX"
 * are no items, also in a folder below, while a dot file is one; the bytes
 * of every file are counted, since they are on the disk all the same.
 * Observed on the old application by screenshots: "25 KB on disk (16398
 * bytes) for 2 items" for the first folder below, "16 KB on disk (21
 * bytes) for 2 items" for the second.  The old application cannot list a
 * window's controls, so there the checks are skipped. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPClient.h"
#import "ItemsSupport.h"

static NSFileManager *fm;

static NSString *in_(NSString *folder, NSString *name)
{
  return [folder stringByAppendingPathComponent: name];
}

static void writeBytes(NSString *path, NSUInteger length)
{
  [[NSMutableData dataWithLength: length] writeToFile: path atomically: NO];
}

/* The size line of the Info window of root's item name, nil when it does
 * not appear. */
static NSString *sizeLine(WTPClient *client, NSString *root, NSString *name)
{
  NSNumber *w = ItemsOpen(client, root);
  NSString *title = [NSString stringWithFormat: @"%@ Info", name];
  NSNumber *info = nil;
  NSString *line = nil;
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 20.0];
  NSArray *all;
  NSUInteger i;

  [client.app selectItems: [NSArray arrayWithObject: name] inWindow: w];
  [client waitUntilIdle: 20.0];
  [client.app performMenuItem: @"File > Get Info"];
  do
    {
      [client waitUntilIdle: 20.0];
      all = [NSArray arrayWithArray: [client.app windows]];
      for (i = 0; i < [all count] && info == nil; i++)
        {
          NSDictionary *d = [NSDictionary dictionaryWithDictionary: [all objectAtIndex: i]];

          if ([[d objectForKey: WTPWindowTitle] isEqual: title])
            {
              info = [d objectForKey: WTPWindowNumber];
            }
        }
    }
  while (info == nil && [deadline timeIntervalSinceNow] > 0);
  /* The size is counted in the background and shown when it is known. */
  deadline = [NSDate dateWithTimeIntervalSinceNow: 20.0];
  while (info != nil && line == nil && [deadline timeIntervalSinceNow] > 0)
    {
      NSArray *controls = nil;

      controls = WTPPlain([client.app controlsInWindow: info]);
      for (i = 0; i < [controls count]; i++)
        {
          NSString *t = [[controls objectAtIndex: i] objectForKey: WTPControlTitle];

          if ([t isKindOfClass: [NSString class]] && [t rangeOfString: @" on disk ("].location != NSNotFound
              && [t rangeOfString: @" for "].location != NSNotFound)
            {
              line = [[t copy] autorelease];
            }
        }
      if (line == nil)
        {
          [NSThread sleepForTimeInterval: 0.3];
        }
    }
  if (info != nil)
    {
      [client.app closeWindow: info];
    }
  ItemsClose(client, w);
  return line;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  fm = [NSFileManager defaultManager];
  START_SET("Items: Get Info counts")
    NSString *root, *folder, *line;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    root = ItemsTempRoot(@"infocount");
    folder = in_(root, @"folder");
    [fm createDirectoryAtPath: in_(folder, @"sub") withIntermediateDirectories: YES attributes: nil error: NULL];
    ItemsWrite(in_(folder, @"f1.txt"), @"hello!");
    writeBytes(in_(folder, @".DS_Store"), 6148);
    writeBytes(in_(folder, @"._f1.txt"), 4096);
    writeBytes(in_(in_(folder, @"sub"), @".DS_Store"), 6148);

    {
      NSNumber *w = ItemsOpen(client, root);
      BOOL lists = YES;

      NS_DURING
        [client.app controlsInWindow: w];
      NS_HANDLER
        lists = NO;
      NS_ENDHANDLER
      ItemsClose(client, w);
      if (!lists)
        {
          [fm removeItemAtPath: root error: NULL];
          SKIP("the application cannot list the controls of a window")
        }
    }
    line = sizeLine(client, root, @"folder");
    PASS(line != nil, "the Info window shows the folder's size line (%s)", WTPStr(line))
    PASS([line hasSuffix: @"for 2 items"],
         "S-INSP-104 the store and the sidecars, also in a folder below, are no items (%s)", WTPStr(line))
    PASS(line != nil && [line rangeOfString: @"(16398 bytes)"].location != NSNotFound,
         "S-INSP-104 their bytes are counted, as they are on the disk (%s)", WTPStr(line))

    folder = in_(root, @"other");
    [fm createDirectoryAtPath: in_(folder, @"__MACOSX") withIntermediateDirectories: YES attributes: nil error: NULL];
    ItemsWrite(in_(folder, @"f1.txt"), @"hello!");
    ItemsWrite(in_(folder, @".hidden"), @"12345");
    ItemsWrite(in_(folder, @"Icon\r"), @"1234567");
    ItemsWrite(in_(folder, @"._lonely"), @"123");
    line = sizeLine(client, root, @"other");
    PASS([line hasSuffix: @"for 2 items"],
         "S-INSP-104 a dot file is an item; Icon, a lone sidecar and __MACOSX are none (%s)", WTPStr(line))
    PASS(line != nil && [line rangeOfString: @"(21 bytes)"].location != NSNotFound,
         "S-INSP-104 every file's bytes are counted (%s)", WTPStr(line))

    [fm removeItemAtPath: root error: NULL];
  END_SET("Items: Get Info counts")

  [pool release];
  return 0;
}
