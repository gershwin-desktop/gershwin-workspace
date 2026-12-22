/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWExtensionsManager.h"
#import "GWAppDelegate.h"
#import "GWExtensionRules.h"
#import "GWLauncher.h"
#import "GWLayoutHost.h"
#import "GWOperations.h"
#import <GWCore/GWStallGuard.h>

NSString *const GWExtensionBadgesDidChangeNotification = @"GWExtensionBadgesDidChangeNotification";

/* An extension that raised this often is not called again (S-EXT-012). */
static const NSUInteger FailureLimit = 3;

@interface GWLoadedExtension : NSObject
@property (nonatomic, copy) NSString *name;
@property (nonatomic, strong) id instance;
@property (nonatomic) NSUInteger failures;
@end

@implementation GWLoadedExtension
@end

@implementation GWExtensionsManager {
  NSMutableArray *_extensions;
  BOOL _loaded;
  BOOL _badgeNoticePending;
}

+ (GWExtensionsManager *)sharedManager
{
  static GWExtensionsManager *shared;
  if (shared == nil) {
    shared = [[GWExtensionsManager alloc] init];
  }
  return shared;
}

- (instancetype)init
{
  self = [super init];
  if (self != nil) {
    _extensions = [NSMutableArray array];
  }
  return self;
}

- (void)loadExtensions
{
  if (_loaded) {
    return;
  }
  _loaded = YES;
  NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
  NSArray *folders = [defaults arrayForKey:@"GWExtensionFolders"];
  if (folders == nil) {
    folders = GWExtensionSearchFolders();
  }
  NSArray *disabled = [defaults arrayForKey:@"GWDisabledExtensions"];
  for (NSString *path in GWExtensionBundlePaths(folders, disabled)) {
    [self loadBundleAtPath:path];
  }
}

/* A bundle that does not load, names no usable class or raises while it
 * starts is left out; the others load all the same (S-EXT-010). */
- (void)loadBundleAtPath:(NSString *)path
{
  NSString *name = [[path lastPathComponent] stringByDeletingPathExtension];
  @try {
    NSBundle *bundle = [NSBundle bundleWithPath:path];
    if (bundle == nil || ![bundle load]) {
      NSLog(@"WorkspaceNext: the extension %@ does not load", path);
      return;
    }
    Class principal = [bundle principalClass];
    if (!GWExtensionClassIsUsable(principal)) {
      NSLog(@"WorkspaceNext: the extension %@ has no class adopting GWWorkspaceExtension", path);
      return;
    }
    id instance = [[principal alloc] init];
    if (instance == nil) {
      NSLog(@"WorkspaceNext: the extension %@ did not start", path);
      return;
    }
    if ([instance respondsToSelector:@selector(extensionDidLoadWithHost:)]) {
      [instance extensionDidLoadWithHost:self];
    }
    GWLoadedExtension *loaded = [[GWLoadedExtension alloc] init];
    loaded.name = name;
    loaded.instance = instance;
    [_extensions addObject:loaded];
  }
  @catch (NSException *exception) {
    NSLog(@"WorkspaceNext: the extension %@ raised while loading: %@", path, [exception reason]);
  }
}

- (NSArray *)loadedNames
{
  NSMutableArray *names = [NSMutableArray array];
  for (GWLoadedExtension *loaded in _extensions) {
    [names addObject:loaded.name];
  }
  return names;
}

- (void)noteFailureOf:(GWLoadedExtension *)loaded reason:(NSString *)reason
{
  loaded.failures++;
  NSLog(@"WorkspaceNext: the extension %@ raised: %@", loaded.name, reason);
  if (loaded.failures == FailureLimit) {
    NSLog(@"WorkspaceNext: the extension %@ is turned off until the next start", loaded.name);
  }
}

- (NSArray *)activeExtensions
{
  NSMutableArray *active = [NSMutableArray array];
  for (GWLoadedExtension *loaded in _extensions) {
    if (loaded.failures < FailureLimit) {
      [active addObject:loaded];
    }
  }
  return active;
}

- (void)appendItemsToMenu:(NSMenu *)menu forPaths:(NSArray *)paths
{
  if (menu == nil || [paths count] == 0) {
    return;
  }
  for (GWLoadedExtension *loaded in [self activeExtensions]) {
    NSString *failure = nil;
    if (!GWExtensionAppendItems(loaded.instance, menu, paths, &failure)) {
      [self noteFailureOf:loaded reason:failure];
    }
  }
}

- (NSImage *)badgeImageForPath:(NSString *)path
{
  for (GWLoadedExtension *loaded in [self activeExtensions]) {
    BOOL failed = NO;
    NSImage *image = GWExtensionBadgeImage(loaded.instance, path, &failed);
    if (failed) {
      [self noteFailureOf:loaded reason:@"in a badge picture"];
    }
    if (image != nil) {
      return image;
    }
  }
  return nil;
}

- (NSInteger)badgeCountForPath:(NSString *)path
{
  for (GWLoadedExtension *loaded in [self activeExtensions]) {
    BOOL failed = NO;
    NSInteger count = GWExtensionBadgeCount(loaded.instance, path, &failed);
    if (failed) {
      [self noteFailureOf:loaded reason:@"in a badge count"];
    }
    if (count > 0) {
      return count;
    }
  }
  return 0;
}

/* The picture at the lower right, where the alias arrow (lower left)
 * leaves room; the count as a red pill at the top right (S-EXT-026). */
- (void)drawBadgesForPath:(NSString *)path inIconRect:(NSRect)icon flipped:(BOOL)flipped
{
  /* An extension answers on the main thread and reads the file system to
   * do so (a repository's state, say).  On a share that can stop answering
   * that read would freeze the application, so items there wear no
   * extension badges. */
  if ([_extensions count] == 0 || path == nil || [GWStallGuard mayStallAtPath:path]) {
    return;
  }
  NSImage *image = [self badgeImageForPath:path];
  if (image != nil) {
    CGFloat side = MAX(10, floor(NSWidth(icon) * 0.4));
    CGFloat y = flipped ? NSMaxY(icon) - side : NSMinY(icon);
    /* Upright in a flipped icon view too. */
    GWDrawImageUpright(image, NSMakeRect(NSMaxX(icon) - side, y, side, side), 1.0);
  }
  NSInteger count = [self badgeCountForPath:path];
  if (count <= 0) {
    return;
  }
  NSString *text = count > 99 ? @"99+" : [NSString stringWithFormat:@"%ld", (long)count];
  CGFloat height = MAX(12, round(NSHeight(icon) * 0.3));
  NSDictionary *attributes = @{
    NSFontAttributeName : [NSFont boldSystemFontOfSize:round(height * 0.7)],
    NSForegroundColorAttributeName : [NSColor whiteColor]
  };
  NSSize size = [text sizeWithAttributes:attributes];
  CGFloat width = MAX(height, ceil(size.width) + height * 0.6);
  CGFloat y = flipped ? NSMinY(icon) - 2 : NSMaxY(icon) - height + 2;
  NSRect pill = NSMakeRect(NSMaxX(icon) - width + 2, y, width, height);
  [[NSColor colorWithCalibratedRed:0.85 green:0.1 blue:0.1 alpha:1] set];
  [[NSBezierPath bezierPathWithRoundedRect:pill xRadius:height / 2 yRadius:height / 2] fill];
  [text drawAtPoint:NSMakePoint(round(NSMidX(pill) - size.width / 2),
                                round(NSMidY(pill) - size.height / 2))
      withAttributes:attributes];
}

#pragma mark - GWExtensionHost

- (void)extensionOpenFolder:(NSString *)path
{
  id delegate = [NSApp delegate];
  if ([delegate respondsToSelector:@selector(openFolderAtPath:newBrowser:)]) {
    [(GWAppDelegate *)delegate openFolderAtPath:path newBrowser:NO];
  }
}

- (void)extensionCopyPaths:(NSArray *)paths toFolder:(NSString *)folder
{
  /* A refusal is shown to the user by the operation itself. */
  [[GWOperations sharedOperations] transferPaths:paths
                                        toFolder:folder
                                       operation:NSDragOperationCopy
                                           error:NULL];
}

- (void)extensionShowError:(NSString *)message title:(NSString *)title
{
  NSRunAlertPanel(title ?: @"Workspace", @"%@", @"OK", nil, nil, message ?: @"");
}

- (BOOL)extensionOpenURL:(NSURL *)url
{
  return [GWLauncher openURL:url];
}

- (void)extensionOpenTerminalAtFolder:(NSString *)path
{
  /* Looked up by name so the manager, which several tests build alone, does
   * not pull the whole shell layer into its link. */
  Class shell = NSClassFromString(@"GWShellServices");
  if ([shell respondsToSelector:@selector(openTerminalAt:)]) {
    [shell performSelector:@selector(openTerminalAt:) withObject:path];
  }
}

/* Many badge changes in one pass draw the icons once. */
- (void)extensionBadgesDidChange
{
  if (_badgeNoticePending) {
    return;
  }
  _badgeNoticePending = YES;
  [self performSelector:@selector(postBadgeNotice) withObject:nil afterDelay:0];
}

- (void)postBadgeNotice
{
  _badgeNoticePending = NO;
  [[NSNotificationCenter defaultCenter] postNotificationName:GWExtensionBadgesDidChangeNotification
                                                      object:self];
}

@end
