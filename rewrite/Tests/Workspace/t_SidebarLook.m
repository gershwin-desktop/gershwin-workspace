/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The sidebar and the path bar as the old application shows them
 * (S-VIEW-345, S-VIEW-346): the sections and their rows, the system disk,
 * and the pixels of a section title, an entry and the bar's lines. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWImageDrawing.h"
#import "GWRecentFolders.h"
#import "GWSidebar.h"
#import "Testing.h"
#import <GNUstepGUI/GSTheme.h>
#import <GWPlatform/GWPlatform.h>

/* What GWSidebar.m takes from the rest of the application: no searches
 * are saved, and items draw no picture of their own. */
NSImage *GWIconForItem(GWItem *item, CGFloat size)
{
  return nil;
}

BOOL GWOpenSavedSearchItem(GWItem *item)
{
  return NO;
}

NSArray *GWSidebarBuiltInSearchTitles(void)
{
  return [NSArray arrayWithObjects:@"Today", @"Yesterday", nil];
}

GWSearchSpec *GWSidebarBuiltInSearch(NSString *title, NSDate *now)
{
  return nil;
}

NSArray *GWSidebarSavedSearchPaths(void)
{
  return [NSArray array];
}

void GWSidebarRemoveSavedSearch(NSString *path) {}

NSString *const GWSidebarSearchesDidChangeNotification = @"GWSidebarSearchesDidChange";

/* Stands in for the extension manager, which the path bar finds by name:
 * it notes where it is asked to draw badges. */
@interface GWExtensionsManager : NSObject
@end

static NSMutableArray *badgeCalls;

@implementation GWExtensionsManager
+ (id)sharedManager
{
  static GWExtensionsManager *shared;
  if (shared == nil) {
    shared = [[GWExtensionsManager alloc] init];
  }
  return shared;
}
- (void)drawBadgesForPath:(NSString *)path inIconRect:(NSRect)icon flipped:(BOOL)flipped
{
  [badgeCalls addObject:[NSString stringWithFormat:@"%@ %@ %d", path, NSStringFromRect(icon),
                                                   (int)flipped]];
}
@end

static NSDictionary *Section(NSArray *sections, NSString *title)
{
  for (NSDictionary *section in sections) {
    if ([[section objectForKey:@"title"] isEqual:title]) {
      return section;
    }
  }
  return nil;
}

/* The view's pixels; bitmap rows count from the top like the view's. */
static NSBitmapImageRep *Capture(NSView *view)
{
  NSWindow *window = [[NSWindow alloc] initWithContentRect:[view frame]
                                                 styleMask:NSBorderlessWindowMask
                                                   backing:NSBackingStoreBuffered
                                                     defer:NO];
  [window setContentView:view];
  [window orderFront:nil];
  [view lockFocus];
  [view drawRect:[view bounds]];
  NSBitmapImageRep *rep =
      [[[NSBitmapImageRep alloc] initWithFocusedViewRect:[view bounds]] autorelease];
  [view unlockFocus];
  [window orderOut:nil];
  [window autorelease];
  return rep;
}

static CGFloat Gray(NSBitmapImageRep *rep, NSInteger x, NSInteger y)
{
  NSUInteger pixel[5] = { 0 };
  [rep getPixel:pixel atX:x y:y];
  return (pixel[0] + pixel[1] + pixel[2]) / (3 * 255.0);
}

/* The darkest pixel of a rectangle. */
static CGFloat Darkest(NSBitmapImageRep *rep, NSRect rect)
{
  CGFloat darkest = 1;
  for (NSInteger y = NSMinY(rect); y < NSMaxY(rect); y++) {
    for (NSInteger x = NSMinX(rect); x < NSMaxX(rect); x++) {
      darkest = MIN(darkest, Gray(rep, x, y));
    }
  }
  return darkest;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  START_SET("T-040 sidebar and path bar look")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }

  NSArray *sections = GWSidebarSections();
  NSArray *titles = [sections valueForKey:@"title"];
  NSArray *want = [NSArray
      arrayWithObjects:@"LOCAL USER", @"DOMAINS", @"VOLUMES", @"SHARED", @"SEARCH FOR", nil];
  BOOL sameTitles = [titles isEqual:want];
  PASS(sameTitles, "S-VIEW-345 the sections in order");

  NSArray *user = [Section(sections, @"LOCAL USER") objectForKey:@"rows"];
  NSDictionary *home = [NSDictionary
      dictionaryWithObjectsAndKeys:NSUserName(), @"title", NSHomeDirectory(), @"path", nil];
  BOOL listsHome = [user containsObject:home];
  PASS(listsHome, "S-VIEW-345 the home folder is listed under the user's name");

  NSDictionary *disk = [[Section(sections, @"VOLUMES") objectForKey:@"rows"] firstObject];
  PASS([[disk objectForKey:@"title"] isEqual:@"System Disk"] &&
           [[disk objectForKey:@"path"] isEqual:@"/"],
       "S-VIEW-345 VOLUMES starts with the system disk");
  NSImage *diskImage = GWPlaceImage(@"/", 16);
  PASS(diskImage != nil && NSEqualSizes([diskImage size], NSMakeSize(16, 16)),
       "S-VIEW-345 the system disk has a 16-point picture of its own");

  GWSidebar *sidebar = [[[GWSidebar alloc] initWithFrame:NSMakeRect(0, 0, 166, 200)] autorelease];
  NSBitmapImageRep *rep = Capture(sidebar);
  /* Row 0 is LOCAL USER: its triangle at 3 and its title from 16.5. */
  PASS(Darkest(rep, NSMakeRect(3, 6, 6, 6)) < 0.5, "S-VIEW-345 a section has its fold triangle");
  PASS(Darkest(rep, NSMakeRect(17, 4, 60, 12)) < 0.5 &&
           Darkest(rep, NSMakeRect(10, 0, 6, 20)) > 0.8,
       "S-VIEW-345 a section title starts 16.5 points in");
  /* The home folder's row, after the section title: its name from 40,
   * nothing between icon and name. */
  CGFloat homeTop = 20 * (1 + [user indexOfObject:home]);
  PASS(Darkest(rep, NSMakeRect(41, homeTop + 4, 20, 12)) < 0.5 &&
           Darkest(rep, NSMakeRect(34, homeTop, 5, 20)) > 0.8,
       "S-VIEW-345 an entry's name starts 40 points in");

  GWPathBar *bar = [[[GWPathBar alloc] initWithFrame:NSMakeRect(0, 0, 400, 30)] autorelease];
  badgeCalls = [NSMutableArray array];
  [bar setPath:@"/tmp" selectedItem:nil];
  NSArray *components = [bar componentDescriptions];
  PASS([components count] == 2 &&
           [[[components objectAtIndex:0] objectForKey:@"title"] isEqual:@"System Disk"] &&
           [[[components objectAtIndex:1] objectForKey:@"title"] isEqual:@"tmp"],
       "S-VIEW-346 the path starts at the System Disk");
  rep = Capture(bar);
  PASS(fabs(Gray(rep, 300, 0) - 0.66) < 0.03 && fabs(Gray(rep, 300, 29) - 0.855) < 0.03,
       "S-VIEW-346 the bar has its top and bottom lines");
  /* S-EXT-029: as in the old bar, a folder's icon wears its extension
   * emblem, so a working tree's folder is marked here too. */
  NSLog(@"badge calls %@", badgeCalls);
  NSString *tmpIcon = [NSString
      stringWithFormat:@"/tmp %@ 1",
                       NSStringFromRect(NSMakeRect(
                           NSMinX([[[components objectAtIndex:1] objectForKey:@"frame"] rectValue]),
                           4, 20, 20))];
  PASS([badgeCalls containsObject:tmpIcon] && [[NSSet setWithArray:badgeCalls] count] == 2,
       "S-EXT-029 each component's icon is offered to the extensions' badges");
  [badgeCalls removeAllObjects];
  [bar display];
  [[NSNotificationCenter defaultCenter]
      postNotificationName:@"GWExtensionBadgesDidChangeNotification"
                    object:nil];
  PASS([bar needsDisplay], "S-EXT-027 and drawn again when an extension's badges changed");
  /* The separator triangle: centred two points above the middle. */
  CGFloat separator = NSMaxX([[[components objectAtIndex:0] objectForKey:@"frame"] rectValue]) + 5;
  PASS(Darkest(rep, NSMakeRect(separator, 10, 5, 7)) < 0.5 &&
           Darkest(rep, NSMakeRect(separator, 18, 5, 4)) > 0.8,
       "S-VIEW-346 the separator sits two points above the middle");
  /* S-VIEW-314, Q-C-0105: each component is as wide as its own name needs. */
  [bar setPath:@"/tmp/a/a-rather-long-folder-name" selectedItem:nil];
  components = [bar componentDescriptions];
  CGFloat shortWidth = NSWidth([[[components objectAtIndex:2] objectForKey:@"frame"] rectValue]);
  CGFloat longWidth = NSWidth([[[components objectAtIndex:3] objectForKey:@"frame"] rectValue]);
  PASS([components count] == 4 && longWidth > shortWidth + 40,
       "S-VIEW-314 a long name takes a wider component than a short one, not an equal cell");
  BOOL gapped = YES;
  for (NSUInteger i = 1; i < [components count]; i++) {
    NSRect previous = [[[components objectAtIndex:i - 1] objectForKey:@"frame"] rectValue];
    NSRect next = [[[components objectAtIndex:i] objectForKey:@"frame"] rectValue];
    gapped = gapped && NSMinX(next) > NSMaxX(previous);
  }
  PASS(gapped, "S-VIEW-314 a gap lies between every two components");
  /* S-NET-110: the Network window's bar holds the one place. */
  [bar setPath:[GWNetworkFolder defaultPath] selectedItem:nil];
  components = [bar componentDescriptions];
  PASS([components count] == 1 &&
           [[[components objectAtIndex:0] objectForKey:@"title"] isEqual:@"Network"],
       "S-NET-110 the Network window's path bar shows only Network");
  /* Parity: one selected item is appended to the path, after the folder. */
  NSString *folder = [NSTemporaryDirectory() stringByAppendingPathComponent:@"pathbar-item-test"];
  NSString *file = [folder stringByAppendingPathComponent:@"note.txt"];
  [[NSFileManager defaultManager] createDirectoryAtPath:folder
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];
  [@"x" writeToFile:file atomically:NO encoding:NSUTF8StringEncoding error:NULL];
  GWItem *selected = [GWItem itemAtPath:file];
  [bar setPath:folder selectedItem:nil];
  NSUInteger folderOnly = [[bar componentDescriptions] count];
  [bar setPath:folder selectedItem:selected];
  components = [bar componentDescriptions];
  NSDictionary *last = [components lastObject];
  PASS([components count] == folderOnly + 1 &&
           [[last objectForKey:@"title"] isEqual:selected.displayName] &&
           [[last objectForKey:@"path"] isEqual:file] && [[last objectForKey:@"item"] boolValue],
       "S-VIEW-314 a selected item is the last component of the path bar");
  NSRect previous =
      [[[components objectAtIndex:[components count] - 2] objectForKey:@"frame"] rectValue];
  PASS(NSMinX([[last objectForKey:@"frame"] rectValue]) > NSMaxX(previous),
       "S-VIEW-314 and lies after the folder's component");
  [bar setPath:folder selectedItem:nil];
  PASS([[bar componentDescriptions] count] == folderOnly,
       "S-VIEW-314 it leaves again with the selection");
  [[NSFileManager defaultManager] removeItemAtPath:folder error:NULL];

  /* Parity: the Trash is named and pictured as such, not as ".Trash". */
  [bar setPath:[[GWTrash defaultTrash] path] selectedItem:nil];
  components = [bar componentDescriptions];
  PASS([[[components lastObject] objectForKey:@"title"] isEqual:@"Trash"],
       "S-VIEW-306 the path bar names the Trash folder \"Trash\"");

  /* Parity: Go > Recent Folders names the root as the System Disk does. */
  PASS([GWRecentFolderTitle(@"/") isEqual:@"System Disk"] &&
           [GWRecentFolderTitle(@"/tmp") isEqual:@"tmp"],
       "S-DESK-047a Recent Folders names the root \"System Disk\"");
  END_SET("T-040 sidebar and path bar look")

  START_SET("Q-A-0285 the sidebar and the path bar take a new theme's pictures")
  GWSidebar *themed = [[[GWSidebar alloc] initWithFrame:NSMakeRect(0, 0, 166, 200)] autorelease];
  GWPathBar *themedBar = [[[GWPathBar alloc] initWithFrame:NSMakeRect(0, 0, 400, 30)] autorelease];
  [themedBar setPath:@"/tmp" selectedItem:nil];
  NSArray *rowsBefore = [themed valueForKey:@"_rows"];
  NSArray *partsBefore = [themedBar valueForKey:@"_components"];
  [[NSNotificationCenter defaultCenter] postNotificationName:GSThemeDidActivateNotification
                                                      object:nil];
  [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.2]];
  PASS([themed valueForKey:@"_rows"] != rowsBefore, "the sidebar fetches its pictures again");
  PASS([themedBar valueForKey:@"_components"] != partsBefore &&
           [[themedBar componentDescriptions] count] == 2,
       "the path bar fetches its pictures again, for the same path");
  END_SET("Q-A-0285 the sidebar and the path bar take a new theme's pictures")

  START_SET("S-VIEW-435 places share their pictures and the path bar keeps its folders")
  NSImage *shared = GWPlaceImage(@"/", 16);
  PASS(shared != nil && GWPlaceImage(@"/", 16) == shared,
       "a place asked for twice has one picture");
  /* (S-VIEW-437) Drawn once at rest, a place's picture is ready: the
   * toolkit has made what it draws it through, and a window that shows
   * the picture makes nothing more. */
  NSUInteger (^made)(NSImage *) = ^NSUInteger(NSImage *image) {
    NSUInteger count = 0;
    for (NSImageRep *rep in [image representations]) {
      count += [rep isKindOfClass:[NSCachedImageRep class]] ? 1 : 0;
    }
    return count;
  };
  PASS(made(shared) == 0, "a picture nothing drew is not ready");
  GWDrawImagesOnce(@[ shared ]);
  NSUInteger ready = made(shared);
  PASS(ready == 1, "drawn once it is");
  NSImage *canvas = [[[NSImage alloc] initWithSize:NSMakeSize(32, 32)] autorelease];
  [canvas lockFocus];
  [shared drawInRect:NSMakeRect(0, 0, 16, 16)
            fromRect:NSZeroRect
           operation:NSCompositeSourceOver
            fraction:1.0];
  [canvas unlockFocus];
  PASS(made(shared) == ready, "and showing it makes nothing more");
  GWWarmPlaceImages();
  NSUInteger unready = 0, places = 0;
  for (NSDictionary *section in GWSidebarSections()) {
    for (NSDictionary *row in [section objectForKey:@"rows"]) {
      NSString *path = [row objectForKey:@"path"];
      if (path != nil && [row objectForKey:@"saved"] == nil && GWPlaceImage(path, 16) != nil) {
        places++;
        unready += made(GWPlaceImage(path, 16)) == 0 ? 1 : 0;
      }
    }
  }
  PASS(places > 0 && unready == 0, "the places of a sidebar are all made ready at once");
  GWSidebar *one = [[[GWSidebar alloc] initWithFrame:NSMakeRect(0, 0, 166, 200)] autorelease];
  GWSidebar *two = [[[GWSidebar alloc] initWithFrame:NSMakeRect(0, 0, 166, 200)] autorelease];
  NSArray *picturesOfOne = [[one valueForKey:@"_rows"] valueForKey:@"image"];
  NSArray *picturesOfTwo = [[two valueForKey:@"_rows"] valueForKey:@"image"];
  BOOL same = [picturesOfOne count] == [picturesOfTwo count] && [picturesOfOne count] > 3;
  for (NSUInteger i = 0; same && i < [picturesOfOne count]; i++) {
    same = [picturesOfOne objectAtIndex:i] == [picturesOfTwo objectAtIndex:i];
  }
  PASS(same, "two sidebars draw the same pictures, not a copy each");
  GWPathBar *moving = [[[GWPathBar alloc] initWithFrame:NSMakeRect(0, 0, 400, 30)] autorelease];
  [moving setPath:@"/tmp" selectedItem:nil];
  NSArray *folders = [[[moving valueForKey:@"_components"] copy] autorelease];
  GWItem *first =
      [[[GWItem alloc] initWithFolder:@"/tmp"
                                 name:@"first.txt"
                                 kind:GWItemKindFile
                             identity:[GWItemIdentity identityWithDevice:5 inode:1]] autorelease];
  GWItem *second =
      [[[GWItem alloc] initWithFolder:@"/tmp"
                                 name:@"second.txt"
                                 kind:GWItemKindFile
                             identity:[GWItemIdentity identityWithDevice:5 inode:2]] autorelease];
  [moving setPath:@"/tmp" selectedItem:first];
  NSArray *withFirst = [[[moving valueForKey:@"_components"] copy] autorelease];
  PASS([withFirst count] == 3 && [withFirst objectAtIndex:0] == [folders objectAtIndex:0] &&
           [withFirst objectAtIndex:1] == [folders objectAtIndex:1] &&
           [[[[moving componentDescriptions] lastObject] objectForKey:@"title"]
               isEqual:first.displayName],
       "a selected item is put after the folders, which stay as they are");
  [moving setPath:@"/tmp" selectedItem:second];
  NSArray *withSecond = [[[moving valueForKey:@"_components"] copy] autorelease];
  PASS([withSecond count] == 3 && [withSecond objectAtIndex:0] == [folders objectAtIndex:0] &&
           [withSecond objectAtIndex:1] == [folders objectAtIndex:1] &&
           [[[[moving componentDescriptions] lastObject] objectForKey:@"title"]
               isEqual:second.displayName] &&
           [[[[moving componentDescriptions] lastObject] objectForKey:@"item"] boolValue],
       "another item replaces only the item's part");
  PASS(NSMinX([[[withSecond lastObject] objectForKey:@"frame"] rectValue]) ==
           NSMinX([[[withFirst lastObject] objectForKey:@"frame"] rectValue]),
       "at the same place");
  [moving setPath:@"/tmp" selectedItem:first];
  PASS([[[moving valueForKey:@"_components"] lastObject] objectForKey:@"image"] ==
           [[withFirst lastObject] objectForKey:@"image"],
       "an item shown again draws the picture made for it before");
  [moving setPath:@"/tmp" selectedItem:nil];
  PASS_EQUAL([moving valueForKey:@"_components"], folders, "no item leaves the folders alone");
  [[NSNotificationCenter defaultCenter] postNotificationName:GSThemeDidActivateNotification
                                                      object:nil];
  PASS(GWPlaceImage(@"/", 16) != shared, "a new theme brings new pictures");
  END_SET("S-VIEW-435 places share their pictures and the path bar keeps its folders")

  START_SET("S-VIEW-312, S-VIEW-372 volume rows with an eject button")
  GWVolumeClassifier *rules = [[[GWVolumeClassifier alloc] initWithSystem:GWSystemLinux
                                                                     user:@"ada"
                                                         labelDirectories:@[]] autorelease];
  NSArray *table = [GWMountEntry entriesFromTable:@"/dev/loop5 /media/ada/Mine ext4 rw 0 0\n"
                                                   "/dev/loop9 /media/ada/alpha ext4 rw 0 0\n"
                                                   "/dev/loop8 /mnt/Sys2 ext4 rw 0 0\n"
                                                   "/dev/loop6 /media/bob/His ext4 rw 0 0\n"
                                                   "fuseiso /media/ada/Disc fuse.fuseiso ro 0 0\n"
                                                   "a@h:/ /media/ada/Share fuse.sshfs rw 0 0\n"
                                                   "/dev/sdb1 /mnt/Sys ext4 rw 0 0\n"
                                                   "/dev/loop4 /mnt/Loop ext4 rw 0 0\n"
                                                   "/dev/loop3 /media/.hidden ext4 rw 0 0\n"
                                                   "/dev/sdc1 /media/ada/.cache/x ext4 rw 0 0\n"];
  NSArray *rows = GWSidebarVolumeRows([rules volumesFromEntries:table]);
  NSDictionary *mine =
      [NSDictionary dictionaryWithObjectsAndKeys:@"Mine", @"title", @"/media/ada/Mine", @"path",
                                                 [NSNumber numberWithBool:YES], @"eject", nil];
  NSDictionary *alpha =
      [NSDictionary dictionaryWithObjectsAndKeys:@"alpha", @"title", @"/media/ada/alpha", @"path",
                                                 [NSNumber numberWithBool:YES], @"eject", nil];
  NSDictionary *disc =
      [NSDictionary dictionaryWithObjectsAndKeys:@"Disc", @"title", @"/media/ada/Disc", @"path",
                                                 [NSNumber numberWithBool:YES], @"eject", nil];
  NSArray *wanted = [NSArray arrayWithObjects:alpha, disc, mine, nil];
  PASS([rows isEqual:wanted],
       "only the user's own disks and disc images are listed, by name, and "
       "they can be ejected; none under a dot folder (%s)",
       [[rows description] UTF8String]);
  END_SET("S-VIEW-312, S-VIEW-372 volume rows with an eject button")

  START_SET("S-NET-114 the SHARED section")
  GWVolumeClassifier *ada = [[[GWVolumeClassifier alloc] initWithSystem:GWSystemLinux
                                                                   user:@"ada"
                                                       labelDirectories:@[]] autorelease];
  NSArray *mounts =
      [ada volumesFromEntries:[GWMountEntry entriesFromTable:@"a@nas:/ /media/ada/Home fuse.sshfs "
                                                             @"rw 0 0\n"
                                                             @"b@pi:/ /media/ada/Pi fuse.sshfs rw "
                                                             @"0 0\n"
                                                             @"/dev/sdb1 /media/ada/Disk ext4 rw "
                                                             @"0 0\n"]];
  GWSidebarSetServerMountsSource(^NSArray *(NSString *server) {
    return [server hasSuffix:@"/NAS"] ? [NSArray arrayWithObject:@"/media/ada/Home"]
                                      : [NSArray array];
  });
  NSArray *shared =
      GWSidebarSharedRows([NSArray arrayWithObjects:@"/n/NAS", @"/n/PC", nil], mounts);
  NSArray *sharedTitles = [NSArray arrayWithObjects:@"NAS", @"PC", @"Pi", nil];
  PASS([[shared valueForKey:@"title"] isEqual:sharedTitles],
       "the servers are listed, then the shares of servers not found, no disk (%s)",
       [[[shared valueForKey:@"title"] description] UTF8String]);
  PASS([[[shared objectAtIndex:0] objectForKey:@"eject"] boolValue] &&
           ![[[shared objectAtIndex:1] objectForKey:@"eject"] boolValue] &&
           [[[shared objectAtIndex:2] objectForKey:@"eject"] boolValue],
       "a server with a share mounted and a share mounted alone have an eject button");
  NSMutableArray *many = [NSMutableArray array];
  for (int i = 0; i < 10; i++) {
    [many addObject:[NSString stringWithFormat:@"/n/S%d", i]];
  }
  shared = GWSidebarSharedRows(many, [NSArray array]);
  PASS([shared count] == 9 && [[[shared lastObject] objectForKey:@"title"] isEqual:@"All..."] &&
           [[[shared lastObject] objectForKey:@"path"]
               isEqual:[[GWNetworkFolder sharedFolder] path]],
       "past eight servers an All... row leads to the Network window");
  GWSidebarSetServerMountsSource(nil);
  END_SET("S-NET-114 the SHARED section")

  START_SET("S-VIEW-346 the volume a path is on")
  NSArray *entries =
      [NSArray arrayWithObjects:[[[GWMountEntry alloc] initWithMountPoint:@"/"
                                                                   device:@"/dev/sda1"
                                                           fileSystemType:@"ext4"
                                                                  options:@"rw"] autorelease],
                                [[[GWMountEntry alloc] initWithMountPoint:@"/media/ada/STICK"
                                                                   device:@"/dev/sdb1"
                                                           fileSystemType:@"vfat"
                                                                  options:@"rw"] autorelease],
                                nil];
  GWVolumeClassifier *classifier =
      [[[GWVolumeClassifier alloc] initWithSystem:GWSystemLinux
                                             user:@"ada"
                                 labelDirectories:[NSArray array]] autorelease];
  NSArray *volumes = [classifier volumesFromEntries:entries];
  PASS_EQUAL(GWUserVolumeOfPath(@"/media/ada/STICK/a/b", volumes).mountPoint, @"/media/ada/STICK",
             "a folder on a volume");
  PASS_EQUAL(GWUserVolumeOfPath(@"/media/ada/STICK", volumes).mountPoint, @"/media/ada/STICK",
             "the volume itself");
  PASS(GWUserVolumeOfPath(@"/tmp", volumes) == nil &&
           GWUserVolumeOfPath(@"/media/ada/STICKY", volumes) == nil,
       "the startup disk is no such volume, nor a folder with a longer name");
  END_SET("S-VIEW-346 the volume a path is on")

  [pool release];
  return 0;
}
