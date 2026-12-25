/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWCloudRules.h"
#import "GWLocalization.h"

/* rclone's own default port of remote control. */
static const NSInteger DefaultPort = 5572;

NSString *GWCloudFindExecutable(NSString *name, NSString *searchPath)
{
  NSFileManager *files = [NSFileManager defaultManager];
  for (NSString *folder in [searchPath componentsSeparatedByString:@":"]) {
    if ([folder length] == 0) {
      continue;
    }
    NSString *candidate = [folder stringByAppendingPathComponent:name];
    BOOL directory = NO;
    if ([files fileExistsAtPath:candidate isDirectory:&directory] && !directory &&
        [files isExecutableFileAtPath:candidate]) {
      return candidate;
    }
  }
  return nil;
}

BOOL GWCloudDaemonLaunch(NSDictionary *settings, NSArray **arguments, NSDictionary **environment)
{
  id url = [settings objectForKey:@"URL"];
  id user = [settings objectForKey:@"User"];
  id password = [settings objectForKey:@"Password"];
  if (![url isKindOfClass:[NSString class]] || ![user isKindOfClass:[NSString class]] ||
      ![password isKindOfClass:[NSString class]] || [user length] == 0) {
    return NO;
  }
  NSURL *address = [NSURL URLWithString:url];
  NSString *host = [address host];
  /* The daemon holds every stored cloud password; it listens on this
   * computer only. */
  if (!([host isEqualToString:@"127.0.0.1"] || [host isEqualToString:@"localhost"] ||
        [host isEqualToString:@"::1"])) {
    return NO;
  }
  NSInteger port = [address port] != nil ? [[address port] integerValue] : DefaultPort;
  NSString *listen = [host isEqualToString:@"::1"]
                         ? [NSString stringWithFormat:@"[::1]:%ld", (long)port]
                         : [NSString stringWithFormat:@"%@:%ld", host, (long)port];
  if (arguments != NULL) {
    *arguments = @[ @"rcd", @"--rc-addr", listen, @"--log-file", GWCloudDaemonLog() ];
  }
  /* rclone reads every option also from RCLONE_ and the option's name. */
  if (environment != NULL) {
    *environment = @{ @"RCLONE_RC_USER" : user, @"RCLONE_RC_PASS" : password };
  }
  return YES;
}

NSString *GWCloudDaemonLog(void)
{
  return [NSHomeDirectory() stringByAppendingPathComponent:@".cache/rclone/gershwin-rcd.log"];
}

NSString *GWCloudWatchedFolder(NSString *settingsPath)
{
  NSString *folder = [settingsPath stringByDeletingLastPathComponent];
  BOOL isFolder = NO;
  while (!([[NSFileManager defaultManager] fileExistsAtPath:folder isDirectory:&isFolder] &&
           isFolder)) {
    NSString *parent = [folder stringByDeletingLastPathComponent];
    if ([parent isEqualToString:folder] || [parent length] == 0) {
      return folder;
    }
    folder = parent;
  }
  return folder;
}

NSString *GWCloudMountFolder(NSString *cloudFolder, NSString *remote)
{
  return [cloudFolder stringByAppendingPathComponent:remote];
}

static NSMenuItem *AddItem(NSMenu *menu, NSString *title, SEL action, id target, id object)
{
  NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:title action:action keyEquivalent:@""];
#if !__has_feature(objc_arc)
  [item autorelease];
#endif
  [item setTarget:target];
  [item setRepresentedObject:object];
  [menu addItem:item];
  return item;
}

/* An item with one entry per storage, or disabled when there is none. */
static void AddStorageList(NSMenu *menu, NSString *title, NSArray *remotes, SEL action, id target,
                           NSDictionary *checked)
{
  NSMenuItem *item = AddItem(menu, title, NULL, nil, nil);
  if ([remotes count] == 0) {
    [item setEnabled:NO];
    return;
  }
  NSMenu *list = [[NSMenu alloc] initWithTitle:title];
#if !__has_feature(objc_arc)
  [list autorelease];
#endif
  for (NSString *remote in remotes) {
    NSMenuItem *entry = AddItem(list, remote, action, target, remote);
    if ([checked objectForKey:remote] != nil) {
      [entry setState:NSOnState];
    }
  }
  [menu setSubmenu:list forItem:item];
}

NSMenu *GWCloudSubmenu(NSArray *remotes, NSDictionary *mounts, id target)
{
  NSMenu *menu = [[NSMenu alloc] initWithTitle:GWLocalized(@"Cloud", @"menu title")];
#if !__has_feature(objc_arc)
  [menu autorelease];
#endif
  /* The disabled entries say what the menu offers once a storage exists. */
  [menu setAutoenablesItems:NO];
  AddStorageList(menu, GWLocalized(@"Copy to", @"Cloud submenu"), remotes, @selector(copyToRemote:),
                 target, nil);
  AddStorageList(menu, GWLocalized(@"Open", @"Cloud submenu"), remotes, @selector(openRemote:),
                 target, mounts);
  NSMutableArray *open = [NSMutableArray array];
  for (NSString *remote in remotes) {
    if ([mounts objectForKey:remote] != nil) {
      [open addObject:remote];
    }
  }
  if ([open count] > 0) {
    AddStorageList(menu, GWLocalized(@"Disconnect", @"Cloud submenu"), open,
                   @selector(disconnectRemote:), target, nil);
  }
  [menu addItem:(NSMenuItem *)[NSMenuItem separatorItem]];
  AddItem(menu, GWLocalized(@"Add Storage...", @"Cloud menu item"), @selector(addStorage:), target,
          nil);
  AddStorageList(menu, GWLocalized(@"Remove Storage", @"Cloud submenu"), remotes,
                 @selector(removeRemote:), target, nil);
  return menu;
}
