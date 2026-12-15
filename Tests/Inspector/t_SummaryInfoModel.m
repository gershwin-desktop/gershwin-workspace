/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import "Testing.h"
#import "FSNode.h"
#import "FSNKindNames.h"
#import "FSNFunctions.h"
#include "../../Inspector/SummaryInfoModel.m"

/* Stands for Workspace: records what it was asked and labels like it does. */
@interface StubWriter : NSObject <SummaryInfoLabelWriter>
{
@public
  NSArray *paths;
  NSInteger label;
  id nodeView;
}
@end
@implementation StubWriter
- (NSUInteger)setLabelNumber:(NSInteger)l forPaths:(NSArray *)p nodeView:(id)v
{
  NSUInteger i, failures = 0;

  paths = [p retain];
  label = l;
  nodeView = v;
  for (i = 0; i < [p count]; i++)
    {
      FinderInfoModel *info = [FinderInfoModel modelForPath: [p objectAtIndex: i]];

      [info setLabelNumber: l];
      if (![info write: NULL])
        {
          failures++;
        }
    }
  return failures;
}
@end

/* Stands for the Info window: the model keeps it while it works, and the
 * window is an AppKit object that must go on the main thread. */
static volatile int watchersFreed = 0;
static volatile BOOL watcherFreedOffMain = NO;
static volatile int watcherReports = 0;

@interface FinishWatcher : NSObject
@end
@implementation FinishWatcher
- (void)modelDidFinish:(id)model
{
  watcherReports++;
}
- (void)dealloc
{
  if ([NSThread isMainThread] == NO)
    {
      watcherFreedOffMain = YES;
    }
  watchersFreed++;
  [super dealloc];
}
@end

static void runUntilFreed(int expected)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 5.0];

  while (watchersFreed < expected && [deadline timeIntervalSinceNow] > 0)
    {
      [[NSRunLoop currentRunLoop] runMode: NSDefaultRunLoopMode
                               beforeDate: [NSDate dateWithTimeIntervalSinceNow: 0.02]];
    }
}

static void writeBytes(NSString *path, NSUInteger n)
{
  NSMutableData *d = [NSMutableData dataWithLength: n];

  [d writeToFile: path atomically: NO];
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [NSTemporaryDirectory() stringByAppendingPathComponent:
                      [NSString stringWithFormat: @"gwsummary-%d", (int)getpid()]];
  NSString *dir = [root stringByAppendingPathComponent: @"folder"];
  NSString *a = [root stringByAppendingPathComponent: @"a.txt"];
  NSString *b = [root stringByAppendingPathComponent: @"b.txt"];
  NSString *c = [root stringByAppendingPathComponent: @"c.pdf"];
  SummaryInfoModel *m;
  NSArray *sel;

  [fm removeFileAtPath: root handler: nil];
  [fm createDirectoryAtPath: dir withIntermediateDirectories: YES attributes: nil error: NULL];
  writeBytes(a, 100);
  writeBytes(b, 200);
  writeBytes(c, 1000);
  writeBytes([dir stringByAppendingPathComponent: @"inner.bin"], 5000);
  [fm createSymbolicLinkAtPath: [dir stringByAppendingPathComponent: @"link"]
           withDestinationPath: dir error: NULL];
  /* Kept by other systems and by the views for themselves: never listed,
   * so not counted either. */
  writeBytes([dir stringByAppendingPathComponent: @".DS_Store"], 0);

  sel = [NSArray arrayWithObjects: a, b, c, dir, nil];
  m = [[SummaryInfoModel alloc] initWithPaths: sel];
  [m compute];
  PASS([m itemCount] == 4 && [m folderCount] == 1, "counts items and folders");
  PASS([m containedItemCount] == 2, "counts what the folders hold, links included");
  PASS([m totalBytes] == 6300, "total size includes the content of folders, not links");
  {
    NSArray *files = [NSArray arrayWithObjects: a, b, c, [dir stringByAppendingPathComponent: @"inner.bin"],
                              [dir stringByAppendingPathComponent: @"link"], nil];
    unsigned long long onDisk = 0;
    NSUInteger i;

    for (i = 0; i < [files count]; i++)
      onDisk += FSNAllocatedSizeOfPath([files objectAtIndex: i]);
    PASS([m allocatedBytes] == onDisk,
         "the size on disk counts every item that is not a folder, as the list view's folder sizes do");
  }
  /* The kinds are the ones the list view's Kind column shows. */
  {
    NSString *txt = [[FSNode nodeWithPath: a] typeDescription];
    NSString *pdf = [[FSNode nodeWithPath: c] typeDescription];
    NSString *folder = [[FSNode nodeWithPath: dir] typeDescription];

    PASS([[[m kinds] objectForKey: txt] intValue] == 2
         && [[[m kinds] objectForKey: pdf] intValue] == 1
         && [[[m kinds] objectForKey: folder] intValue] == 1, "groups items by the list view kind");
    PASS([[[m kinds] objectForKey: txt] intValue] == 2 && ![txt hasSuffix: @" file"]
         , "a kind is a description, not EXT file");
    PASS_EQUAL(pdf, [FSNKindNames kindForExtension: @"pdf"], "a PDF is named from the kind table");
    PASS(![pdf hasPrefix: @"NS"], "a pasteboard type is not shown as the kind");
  }
  PASS([m commonLabel] == 0, "items without a label share the None label");
  PASS([m lockedState] == SummaryStateNone, "unlocked items report not locked");
  PASS([m finished], "finished after compute");

  /* One label for all items; Mixed when they differ. */
  StubWriter *writer = [StubWriter new];

  PASS([m applyLabel: 3 writer: writer] == 0, "label applied to every item without failure");
  PASS(writer->label == 3 && [writer->paths isEqual: sel] && writer->nodeView == nil,
       "the window hands the label and all paths to the one Workspace writer");
  PASS([m commonLabel] == 3, "model reports the label it applied");
  PASS([[FinderInfoModel modelForPath: a] labelNumber] == 3
       && [[FinderInfoModel modelForPath: dir] labelNumber] == 3, "label reaches each file and folder");
  [m release];
  {
    FinderInfoModel *one = [FinderInfoModel modelForPath: b];

    [one setLabelNumber: 1];
    [one write: NULL];
  }
  m = [[SummaryInfoModel alloc] initWithPaths: sel];
  [m compute];
  PASS([m commonLabel] == -1, "differing labels are Mixed");
  [m release];

  /* A file nobody ever labeled has no metadata at all; it is None, not absent. */
  {
    NSString *e = [root stringByAppendingPathComponent: @"e.txt"];

    writeBytes(e, 10);
    m = [[SummaryInfoModel alloc] initWithPaths: [NSArray arrayWithObjects: a, e, nil]];
    [m compute];
    PASS([m commonLabel] == -1, "a labeled and an unlabeled file are Mixed");
    [m release];
  }

  m = [[SummaryInfoModel alloc] initWithPaths: sel];
  [m cancel];
  [m compute];
  PASS([m finished] == NO && [m itemCount] == 0, "a cancelled run stops at once");
  [m release];

  PASS_EQUAL([SummaryInfoModel descriptionForByteCount: 12], @"12 bytes", "small size");
  PASS_EQUAL([SummaryInfoModel descriptionForByteCount: 2 onDisk: 4096],
             ([NSString stringWithFormat: @"%@ on disk (2 bytes)", FSNFinderSizeDescription(4096, nil)]),
             "a size is the space on disk, as in the list, then the exact byte count");
  PASS_EQUAL([SummaryInfoModel descriptionForByteCount: 0 onDisk: 0], FSNFinderSizeDescription(0, nil),
             "an empty file is only Zero bytes, with nothing on disk to tell apart");
  /* the grouping separator follows the user's locale */
  {
    NSString *big = [SummaryInfoModel descriptionForByteCount: 1500000];

    PASS([big hasPrefix: @"1.5 MB ("] && [big hasSuffix: @" bytes)"], "large size");
  }

  /* A window closed while its summary is being worked out goes on the
   * main thread, and is not told about a result it no longer shows. */
  {
    SummaryInfoModel *m = [[SummaryInfoModel alloc] initWithPaths: [NSArray arrayWithObject: dir]];
    FinishWatcher *w = [FinishWatcher new];

    [m startInBackgroundNotifying: w selector: @selector(modelDidFinish:)];
    [m cancel];
    [w release];
    [m release];
    runUntilFreed(1);
    PASS(watchersFreed == 1, "a cancelled summary lets its window go");
    PASS(watcherFreedOffMain == NO, "and the window goes on the main thread");
    PASS(watcherReports == 0, "a cancelled summary is not reported");
  }
  {
    SummaryInfoModel *m = [[SummaryInfoModel alloc] initWithPaths: [NSArray arrayWithObject: dir]];
    FinishWatcher *w = [FinishWatcher new];

    [m startInBackgroundNotifying: w selector: @selector(modelDidFinish:)];
    [w release];
    [m release];
    runUntilFreed(2);
    PASS(watcherReports == 1, "a finished summary is reported once");
    PASS(watchersFreed == 2 && watcherFreedOffMain == NO,
         "and its window goes on the main thread afterwards");
  }

  [fm removeFileAtPath: root handler: nil];
  [arp release];
  return 0;
}
