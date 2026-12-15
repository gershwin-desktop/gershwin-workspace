/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import "SummaryInfoModel.h"
#import "FinderInfoModel.h"
#import "FSNode.h"
#import "FSNodeRep.h"
#import "FSNFunctions.h"

@implementation SummaryInfoModel

@synthesize itemCount = _itemCount;
@synthesize folderCount = _folderCount;
@synthesize containedItemCount = _containedCount;
@synthesize totalBytes = _totalBytes;
@synthesize allocatedBytes = _allocatedBytes;
@synthesize finished = _finished;
@synthesize kinds = _kinds;
@synthesize commonLabel = _commonLabel;
@synthesize lockedState = _lockedState;
@synthesize supportsLocking = _supportsLocking;

- (id)initWithPaths:(NSArray *)paths
{
  self = [super init];
  if (self)
    {
      _paths = [paths copy];
      _kinds = [NSMutableDictionary new];
      _commonLabel = 0;
      _lockedState = SummaryStateNone;
    }
  return self;
}

- (void)dealloc
{
  [_paths release];
  [_kinds release];
  [_target release];
  [super dealloc];
}

/* The list view's Kind column asks the node, so the same words appear here. */
- (NSString *)kindOfPath:(NSString *)path
{
  return [[FSNode nodeWithPath: path] typeDescription];
}

/* Sizes of regular files only, links are not followed: a link into another
 * volume must not count the volume. */
- (unsigned long long)bytesBelow:(NSString *)path
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSDirectoryEnumerator *e = [fm enumeratorAtPath: path];
  unsigned long long sum = 0;
  NSString *sub;

  while ((sub = [e nextObject]) != nil)
    {
      NSDictionary *a = [e fileAttributes];

      if (_cancelled)
        {
          break;
        }
      /* Counted as the folder's window lists them: without the files other
       * systems and the views keep for themselves. */
      if ([FSNodeRep isInternalMetadataName: [sub lastPathComponent]] == NO)
        {
          _containedCount++;
        }
      if ([[a fileType] isEqual: NSFileTypeRegular])
        {
          sum += [a fileSize];
        }
      if ([[a fileType] isEqual: NSFileTypeDirectory] == NO)
        {
          _allocatedBytes += FSNAllocatedSizeOfPath ([path stringByAppendingPathComponent: sub]);
        }
    }
  return sum;
}

- (void)compute
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSUInteger i, lockedCount = 0, count = [_paths count];
  NSInteger label = 0;
  BOOL first = YES;

  _supportsLocking = [FinderInfoModel supportsLocking];
  for (i = 0; i < count && !_cancelled; i++)
    {
      NSAutoreleasePool *pool = [NSAutoreleasePool new];
      NSString *path = [_paths objectAtIndex: i];
      NSDictionary *a = [fm fileAttributesAtPath: path traverseLink: NO];
      NSString *type = [a fileType];
      BOOL isDir = [type isEqual: NSFileTypeDirectory];
      NSString *kind = [self kindOfPath: path];
      FinderInfoModel *info = [FinderInfoModel modelForPath: path];
      NSNumber *n;

      _itemCount++;
      if (isDir)
        {
          _folderCount++;
          _totalBytes += [self bytesBelow: path];
        }
      else
        {
          if ([type isEqual: NSFileTypeRegular])
            {
              _totalBytes += [a fileSize];
            }
          _allocatedBytes += FSNAllocatedSizeOfPath (path);
        }
      n = [_kinds objectForKey: kind];
      [_kinds setObject: [NSNumber numberWithUnsignedInteger: [n unsignedIntegerValue] + 1]
                 forKey: kind];

      if (info != nil)
        {
          if (first)
            {
              label = [info labelNumber];
            }
          else if (label != [info labelNumber])
            {
              label = -1;
            }
          if ([info locked])
            {
              lockedCount++;
            }
        }
      first = NO;
      [pool release];
    }
  _commonLabel = label;
  if (lockedCount == 0)
    {
      _lockedState = SummaryStateNone;
    }
  else if (lockedCount == count)
    {
      _lockedState = SummaryStateAll;
    }
  else
    {
      _lockedState = SummaryStateMixed;
    }
  _finished = !_cancelled;
}

- (void)runInBackground:(id)unused
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  [self compute];
  [self performSelectorOnMainThread: @selector(backgroundRunEnded)
                         withObject: nil
                      waitUntilDone: NO];
  [pool release];
}

/* The window is let go of here, on the main thread: the model may hold
 * the last reference to it, and an AppKit window must not be freed on the
 * worker. A summary cancelled while the result was on its way is not
 * reported to a window that no longer shows it. */
- (void)backgroundRunEnded
{
  id target = _target;

  _target = nil;
  if (!_cancelled && target != nil)
    {
      [target performSelector: _doneSelector withObject: self];
    }
  [target release];
}

- (void)startInBackgroundNotifying:(id)target selector:(SEL)doneSelector
{
  [target retain];
  [_target release];
  _target = target;
  _doneSelector = doneSelector;
  [NSThread detachNewThreadSelector: @selector(runInBackground:)
                           toTarget: self
                         withObject: nil];
}

- (NSUInteger)applyLabel:(NSInteger)label writer:(id<SummaryInfoLabelWriter>)writer
{
  NSUInteger failures = [writer setLabelNumber: label forPaths: _paths nodeView: nil];

  if (failures < [_paths count])
    {
      _commonLabel = failures == 0 ? label : -1;
    }
  return failures;
}

- (void)cancel
{
  _cancelled = YES;
}

+ (NSString *)descriptionForByteCount:(unsigned long long)bytes
{
  static const char *units[] = { "KB", "MB", "GB", "TB" };
  NSNumberFormatter *nf = [[NSNumberFormatter new] autorelease];
  NSString *exact;
  double v = (double)bytes;
  int u = -1;

  [nf setNumberStyle: NSNumberFormatterDecimalStyle];
  exact = [nf stringFromNumber: [NSNumber numberWithUnsignedLongLong: bytes]];
  if (bytes < 1000)
    {
      return [NSString stringWithFormat: NSLocalizedString(@"%@ bytes", @"Size"),
                exact];
    }
  while (v >= 1000.0 && u < 3)
    {
      v /= 1000.0;
      u++;
    }
  return [NSString stringWithFormat:
            NSLocalizedString(@"%.1f %s (%@ bytes)", @"Size, human readable and exact"),
            v, units[u], exact];
}

+ (NSString *)descriptionForByteCount:(unsigned long long)bytes onDisk:(unsigned long long)onDisk
{
  NSNumberFormatter *nf;

  /* "Zero bytes on disk (0 bytes)" would say the same thing twice. */
  if (bytes == 0 && onDisk == 0)
    {
      return FSNFinderSizeDescription (0, nil);
    }
  nf = [[NSNumberFormatter new] autorelease];
  [nf setNumberStyle: NSNumberFormatterDecimalStyle];
  return [NSString stringWithFormat: NSLocalizedString(@"%@ on disk (%@ bytes)",
                                                       @"Size on disk and exact"),
            FSNFinderSizeDescription (onDisk, nil),
            [nf stringFromNumber: [NSNumber numberWithUnsignedLongLong: bytes]]];
}

@end
