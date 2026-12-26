/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_DsutilCommand.m - the dsutil command writes a store the format's strict
 * reader accepts, reads back what it wrote, and the icon positions it sets
 * are where the application shows the icons (Views.md S-VIEW-391,
 * S-VIEW-392). */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPExpect.h"
#import "ItemsSupport.h"
#import "DSParse.h"
#include "DSParse.inc"

/* Runs dsutil with args in folder; its output, status in *status.  The tool
 * built in the tree of the application under test is used, with the tree's
 * frameworks, else the one on the PATH. */
static NSString *Dsutil(NSString *folder, NSArray *args, int *status)
{
  NSString *app = [[[[NSProcessInfo processInfo] environment] objectForKey: @"WTP_APP_PATH"]
                    stringByDeletingLastPathComponent];
  NSString *tree = [[app stringByDeletingLastPathComponent] stringByDeletingLastPathComponent];
  NSString *own = [tree stringByAppendingPathComponent: @"Tools/obj/dsutil"];
  NSString *core = [tree stringByAppendingPathComponent: @"Core/GWCore.framework/Versions/1"];
  NSMutableArray *argv = [NSMutableArray array];
  NSTask *task = [[[NSTask alloc] init] autorelease];
  NSPipe *pipe = [NSPipe pipe];
  NSData *data;

  if ([[NSFileManager defaultManager] fileExistsAtPath: core])
    {
      /* A tree that was not installed: its frameworks. */
      [argv addObject: [NSString stringWithFormat:
        @"LD_LIBRARY_PATH=%@:%@/CoreServices/GWCoreServices.framework/Versions/1", core, tree]];
    }
  [argv addObject: [[NSFileManager defaultManager] isExecutableFileAtPath: own] ? own : @"dsutil"];
  [argv addObjectsFromArray: args];
  [task setLaunchPath: @"/usr/bin/env"];
  [task setArguments: argv];
  [task setCurrentDirectoryPath: folder];
  [task setStandardOutput: pipe];
  [task setStandardError: pipe];
  [task launch];
  data = [[pipe fileHandleForReading] readDataToEndOfFile];
  [task waitUntilExit];
  *status = [task terminationStatus];
  return [[[NSString alloc] initWithData: data encoding: NSUTF8StringEncoding] autorelease];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client = [WTPClient connectWithTimeout: 10.0];

  START_SET("S-VIEW-391 dsutil")
    NSString *root = ItemsTempRoot(@"dsutil");
    NSString *store = [root stringByAppendingPathComponent: @".DS_Store"];
    NSString *out;
    DSFile *file;
    DSRecord *a;
    NSData *blob;
    int status = -1;

    if (client == nil)
      {
        SKIP("no application answers the test protocol")
      }
    ItemsWrite([root stringByAppendingPathComponent: @"a.txt"], @"a");
    ItemsWrite([root stringByAppendingPathComponent: @"b.txt"], @"b");
    Dsutil(root, [NSArray arrayWithObjects: @"create", @".DS_Store", nil], &status);
    PASS(status == 0 && [[NSFileManager defaultManager] fileExistsAtPath: store],
         "S-VIEW-391 create writes a store")
    Dsutil(root, [NSArray arrayWithObjects: @"set-pos", @".DS_Store", @"a.txt", @"100", @"200", nil],
           &status);
    PASS(status == 0, "S-VIEW-392 set-pos succeeds")
    Dsutil(root, [NSArray arrayWithObjects: @"set-pos", @".DS_Store", @"b.txt", @"300", @"40", nil],
           &status);
    file = [DSFile fileAtPath: store];
    a = [file recordNamed: @"a.txt" code: @"Iloc"];
    blob = [a blob];
    PASS(file != nil && [blob length] >= 8
         && NSSwapBigIntToHost(((const uint32_t *)[blob bytes])[0]) == 100
         && NSSwapBigIntToHost(((const uint32_t *)[blob bytes])[1]) == 200,
         "S-VIEW-392 the strict reader finds the position as an Iloc record (%s)",
         file == nil ? "no store" : "")
    out = Dsutil(root, [NSArray arrayWithObjects: @"get-pos", @".DS_Store", @"a.txt", nil], &status);
    PASS(status == 0 && [out rangeOfString: @"100"].location != NSNotFound
         && [out rangeOfString: @"200"].location != NSNotFound,
         "S-VIEW-392 get-pos reads it back (%s)", [out UTF8String])
    out = Dsutil(root, [NSArray arrayWithObjects: @"validate", @".DS_Store", nil], &status);
    PASS(status == 0, "S-VIEW-391 validate accepts the store (%s)", [out UTF8String])
    {
      NSNumber *w = ItemsOpen(client, root);
      NSRect ra = NSRectFromString([ItemsItem(client, @"a.txt", w) objectForKey: WTPItemFrame]);
      NSRect rb = NSRectFromString([ItemsItem(client, @"b.txt", w) objectForKey: WTPItemFrame]);

      PASS(w != nil && fabs((NSMidX(rb) - NSMidX(ra)) - 200) < 1
           && fabs(fabs(NSMidY(rb) - NSMidY(ra)) - 160) < 1,
           "S-VIEW-392 the window shows the icons where dsutil put them (%s %s)",
           [NSStringFromRect(ra) UTF8String], [NSStringFromRect(rb) UTF8String])
      ItemsClose(client, w);
    }
    [[NSFileManager defaultManager] removeItemAtPath: root error: NULL];
  END_SET("S-VIEW-391 dsutil")

  [pool release];
  return 0;
}
