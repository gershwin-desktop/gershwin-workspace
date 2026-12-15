/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-or-later
 */
#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import "Testing.h"
#include <unistd.h>
#include <sys/stat.h>
#include <stdlib.h>
#include "../../Workspace/Finder/Modules/FModulePermissions/FModulePermissions.m"

static BOOL check(NSInteger what, NSString *path)
{
  NSDictionary *c = [NSDictionary dictionaryWithObject: [NSNumber numberWithInteger: what]
                                                forKey: @"what"];
  id m = [[FModulePermissions alloc] initWithSearchCriteria: c searchTool: nil];
  BOOL r = [m checkPath: path withAttributes: nil];

  [m release];
  return r;
}

static NSString *make(NSString *dir, NSString *name, mode_t mode, BOOL isDir)
{
  NSString *p = [dir stringByAppendingPathComponent: name];

  if (isDir) {
    mkdir([p fileSystemRepresentation], 0700);
  } else {
    [[NSFileManager defaultManager] createFileAtPath: p contents: [NSData data] attributes: nil];
  }
  chmod([p fileSystemRepresentation], mode);
  return p;
}

int main(void)
{
  NSAutoreleasePool *arp = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [NSTemporaryDirectory() stringByAppendingPathComponent:
                   [NSString stringWithFormat: @"t_FModulePermissions-%d", (int)getpid()]];
  NSString *plain, *ww, *su, *sg, *exe, *wwDir, *sticky, *link, *acl;

  [fm removeFileAtPath: dir handler: nil];
  [fm createDirectoryAtPath: dir attributes: nil];
  plain = make(dir, @"plain", 0644, NO);
  ww = make(dir, @"ww", 0666, NO);
  su = make(dir, @"su", 04755, NO);
  sg = make(dir, @"sg", 02755, NO);
  exe = make(dir, @"exe", 0755, NO);
  wwDir = make(dir, @"wwdir", 0777, YES);
  sticky = make(dir, @"sticky", 01777, YES);
  acl = make(dir, @"acl", 0644, NO);
  link = [dir stringByAppendingPathComponent: @"link"];
  symlink([ww fileSystemRepresentation], [link fileSystemRepresentation]);

  PASS(check(GWPermWorldWritable, ww), "world-writable file matches");
  PASS(!check(GWPermWorldWritable, plain), "plain file is not world-writable");
  PASS(check(GWPermWorldWritable, wwDir), "world-writable directory matches");
  PASS(!check(GWPermWorldWritable, sticky), "sticky directory is left out");
  PASS(!check(GWPermWorldWritable, link), "symlink to a world-writable file is left out");

  PASS(check(GWPermSetuidSetgid, su), "setuid file matches");
  PASS(check(GWPermSetuidSetgid, sg), "setgid file matches");
  PASS(!check(GWPermSetuidSetgid, plain), "plain file is not setuid");
  PASS(!check(GWPermSetuidSetgid, link), "symlink is not setuid");

  PASS(check(GWPermExecutableByAll, exe), "0755 file is executable by everyone");
  PASS(!check(GWPermExecutableByAll, plain), "0644 file is not");
  PASS(!check(GWPermExecutableByAll, make(dir, @"ownerx", 0700, NO)), "0700 file is not");
  PASS(!check(GWPermExecutableByAll, wwDir), "a directory is not");

#ifdef GW_HAS_ST_FLAGS
  PASS(!check(GWPermFileFlags, plain), "no flags on a plain file");
  if (chflags([ww fileSystemRepresentation], UF_NODUMP) == 0) {
    PASS(check(GWPermFileFlags, ww), "file with nodump flag matches");
  }
#endif

#ifdef GW_HAS_ACL
  PASS(!check(GWPermExtendedACL, plain), "no ACL on a plain file");
  {
    NSString *cmd = [NSString stringWithFormat: @"setfacl -m u:nobody:r '%@' 2>/dev/null", acl];

    if (system([cmd UTF8String]) == 0) {
      PASS(check(GWPermExtendedACL, acl), "file with a user ACL entry matches");
    } else {
      printf("setfacl unavailable or unsupported here, skipping the ACL match\n");
    }
  }
#endif

  /* criteria round trip: needs AppKit views, so a display */
  if (getenv("DISPLAY") != NULL) {
    id m;
    NSDictionary *c;

    [NSApplication sharedApplication];
    m = [[FModulePermissions alloc] initInterface];
    [m setControlsState: [NSDictionary dictionaryWithObject: [NSNumber numberWithInt: 1]
                                                     forKey: @"what"]];
    c = [m searchCriteria];
    PASS([[c objectForKey: @"what"] intValue] == 1, "the state set is the criteria given back");
    [m release];
  } else {
    printf("no DISPLAY, skipping the control checks\n");
  }

  [fm removeFileAtPath: dir handler: nil];
  [arp release];
  return 0;
}
