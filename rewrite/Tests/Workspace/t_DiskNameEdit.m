/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* A disk on the desktop is renamed in place like a file where its label
 * can be written, and the name typed goes to the disk rename, not to the
 * file operations (S-DESK-053).  The disk rename is stood in for here: its
 * own rules are those of the Info window (S-INSP-202, S-PLAT-611). */

#import "../Platform/ApplicationTestSupport.h"
#import "GWDesktopVolumeItem.h"
#import "ItemCollectionStubs.h"
#import "Testing.h"
#import <Foundation/Foundation.h>

static NSSet *WritableDisks;
static NSMutableArray *DiskRenames;

NSString *GWDiskNameAtPath(NSString *path)
{
  return nil;
}

BOOL GWCanRenameDiskAtPath(NSString *path)
{
  return [WritableDisks containsObject:path];
}

void GWRenameDiskAtPath(NSString *path, NSString *name, void (^done)(NSString *error))
{
  [DiskRenames addObject:@[ path, name ]];
  if (done != nil) {
    done(nil);
  }
}

NSImage *GWThemeHardDiskPicture(void)
{
  return nil;
}

NSImage *GWVolumePictureForPath(NSString *path)
{
  return nil;
}

@interface QuietOwner : NSObject <GWCollectionOwner>
@end

@implementation QuietOwner
- (BOOL)collectionOpenItems:(NSArray *)items
{
  return YES;
}
- (void)collectionSelectionDidChange
{
}
- (NSMenu *)collectionMenuForItems:(NSArray *)items
{
  return nil;
}
- (NSString *)collectionFolderPath
{
  return @"/tmp";
}
- (void)collectionMoveItems:(NSArray *)items by:(NSSize)offset
{
}
- (void)collectionWillReceiveNames:(NSArray *)names atPoint:(NSPoint)point
{
}
@end

static NSTextField *EditorOf(GWFakeLayout *layout)
{
  for (NSView *view in [layout.view subviews]) {
    if ([view isKindOfClass:[NSTextField class]]) {
      return (NSTextField *)view;
    }
  }
  return nil;
}

static GWItem *Disk(NSString *path, NSString *name)
{
  return [[[GWDesktopVolumeItem alloc] initWithMountPoint:path name:name] autorelease];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  BOOL haveApplication = StartApplicationServer();
  WritableDisks = [[NSSet alloc] initWithObjects:@"/media/WTPDISK", nil];
  DiskRenames = [[NSMutableArray alloc] init];
  GWItem *writable = Disk(@"/media/WTPDISK", @"WTPDISK");
  GWItem *locked = Disk(@"/media/CDROM", @"CDROM");
  GWItem *system = Disk(@"/", @"System Disk");
  NSArray *items = @[ system, writable, locked ];

  START_SET("S-DESK-053 which disks take a new name in place")
  PASS(!writable.nameLocked, "a disk whose label can be written is not name-locked");
  PASS(locked.nameLocked, "a read-only disk, a disc or an image keeps its name");
  PASS(system.nameLocked, "the startup disk keeps its name");
  PASS([writable conformsToProtocol:@protocol(GWItemRenaming)],
       "a disk is renamed its own way, not as a file");
  END_SET("S-DESK-053 which disks take a new name in place")

  GWItemCollectionController *collection = [[[GWItemCollectionController alloc] init] autorelease];
  QuietOwner *owner = [[[QuietOwner alloc] init] autorelease];
  GWFakeLayout *layout = [[[GWFakeLayout alloc] init] autorelease];
  layout.items = items;
  collection.layout = layout;
  collection.owner = owner;
  collection.items = items;
  NSWindow *window = nil;
  if (haveApplication) {
    window = [[NSWindow alloc] initWithContentRect:NSMakeRect(100, 100, 1000, 100)
                                         styleMask:NSTitledWindowMask
                                           backing:NSBackingStoreBuffered
                                             defer:NO];
    [[window contentView] addSubview:layout.view];
    [window orderFront:nil];
  }

  START_SET("S-DESK-053 the name field of a disk renames the disk")
  if (!haveApplication) {
    SKIP("no Xvfb could start")
  }
  /* The mount folder lies where a file could not be renamed; that is no
   * rule for the disk's label. */
  GWStubTrashedPrefix = @"/media";
  [collection selectItems:@[ locked ]];
  [collection beginRenameOfItem:locked];
  PASS(![collection isRenaming] && EditorOf(layout) == nil, "a locked disk opens no name field");
  [collection selectItems:@[ system ]];
  [collection beginRenameOfItem:system];
  PASS(![collection isRenaming], "nor does the startup disk");
  [collection selectItems:@[ writable ]];
  [collection beginRenameOfItem:writable];
  PASS([collection isRenaming] && [[EditorOf(layout) stringValue] isEqualToString:@"WTPDISK"],
       "a writable disk opens the name field on its label");
  [EditorOf(layout) setStringValue:@"My Disk"];
  [collection endRename:YES];
  PASS_EQUAL(DiskRenames, (@[ @[ @"/media/WTPDISK", @"My Disk" ] ]),
             "the typed name goes to the disk rename");
  PASS([GWStubRenameRequests() count] == 0, "and never to the file operations");
  [DiskRenames removeAllObjects];
  [collection beginRenameOfItem:writable];
  [collection endRename:YES];
  [collection beginRenameOfItem:writable];
  [EditorOf(layout) setStringValue:@""];
  [collection endRename:YES];
  PASS([DiskRenames count] == 0, "an unchanged or empty name renames nothing");
  GWStubTrashedPrefix = nil;
  END_SET("S-DESK-053 the name field of a disk renames the disk")

  [pool drain];
  return 0;
}
