/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-2.0-or-later
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#if !defined(_WIN32)
#include <sys/types.h>
#include <sys/stat.h>
#include <unistd.h>
#endif
#import "FinderModulesProtocol.h"
#import "FModuleControls.h"

#if !defined(_WIN32) && (defined(__FreeBSD__) || defined(__NetBSD__) || defined(__OpenBSD__) || defined(__DragonFly__))
#define GW_HAS_ST_FLAGS 1
#endif

#if defined(__linux__)
#include <sys/acl.h>
#include <acl/libacl.h>
#define GW_HAS_ACL 1
#elif defined(__FreeBSD__)
#include <sys/acl.h>
#define GW_HAS_ACL 1
#endif

/*
 * Finds files by risky or unusual permission state. The criteria hold a
 * stable choice number under "what" (never a popup index, as the choices
 * offered differ per system), so saved criteria stay valid everywhere.
 * Every choice is decided from one lstat; only the ACL choice needs one
 * more call. lstat, never stat: a link's own mode is always 0777, and
 * following it would report the target's permissions under the link's name.
 */
typedef NS_ENUM(NSInteger, GWPermissionChoice) {
  GWPermWorldWritable = 0,
  GWPermSetuidSetgid = 1,
  GWPermExecutableByAll = 2,
  GWPermFileFlags = 3,
  GWPermExtendedACL = 4
};

@interface FModulePermissions : NSObject <FinderModulesProtocol>
{
  NSView *controlsBox;
  NSPopUpButton *popUp;

  NSInteger choice;
}

@end

@implementation FModulePermissions

- (void)dealloc
{
  RELEASE (controlsBox);
  RELEASE (popUp);
  [super dealloc];
}

- (void)addChoice:(GWPermissionChoice)number title:(NSString *)title
{
  [popUp addItemWithTitle: NSLocalizedString(title, @"")];
  [[popUp lastItem] setTag: number];
}

- (id)initInterface
{
  self = [super init];

  if (self) {
    controlsBox = [[NSView alloc] initWithFrame: NSMakeRect(0, 0, 260, 34)];
    popUp = [[NSPopUpButton alloc] initWithFrame: NSMakeRect(10, 0, 240, 20)
                                       pullsDown: NO];
    /* Same frame rule as the other modules, so the rows line up. */
    [popUp setAutoresizingMask: NSViewMaxYMargin];

    [popUp removeAllItems];
    /* Windows has no POSIX mode bits to look at, so it offers no choices. */
#if !defined(_WIN32)
    [self addChoice: GWPermWorldWritable title: @"is world-writable"];
    [self addChoice: GWPermSetuidSetgid title: @"is setuid or setgid"];
    [self addChoice: GWPermExecutableByAll title: @"is executable by everyone"];
#endif
#ifdef GW_HAS_ST_FLAGS
    [self addChoice: GWPermFileFlags title: @"has file flags set"];
#endif
#ifdef GW_HAS_ACL
    [self addChoice: GWPermExtendedACL title: @"has an extended ACL"];
#endif
    if ([popUp numberOfItems] > 0) {
      [popUp selectItemAtIndex: 0];
    }
    [controlsBox addSubview: popUp];
  }

  return self;
}

- (id)initWithSearchCriteria:(NSDictionary *)criteria
                  searchTool:(id)tool
{
  self = [super init];

  if (self) {
    choice = [[criteria objectForKey: @"what"] integerValue];
  }

  return self;
}

- (void)setControlsState:(NSDictionary *)info
{
  NSNumber *num = [info objectForKey: @"what"];

  if (num != nil) {
    [popUp selectItemWithTag: [num integerValue]];
  }
}

- (id)controls
{
  return controlsBox;
}

- (NSString *)moduleName
{
  return NSLocalizedString(@"permissions", @"");
}

- (NSDictionary *)searchCriteria
{
  return [NSDictionary dictionaryWithObject:
            [NSNumber numberWithInteger: [[popUp selectedItem] tag]]
                                     forKey: @"what"];
}

#ifdef GW_HAS_ACL
static BOOL hasExtendedACL(const char *path)
{
#if defined(__linux__)
  return acl_extended_file(path) > 0;
#else
  /* ZFS volumes carry NFSv4 ACLs, other file systems POSIX.1e ones. */
  acl_type_t type = (lpathconf(path, _PC_ACL_NFS4) > 0) ? ACL_TYPE_NFS4 : ACL_TYPE_ACCESS;
  acl_t acl = acl_get_link_np(path, type);
  int trivial = 1;
  BOOL extended;

  if (acl == NULL) {
    return NO;
  }
  extended = (acl_is_trivial_np(acl, &trivial) == 0 && trivial == 0);
  acl_free(acl);
  return extended;
#endif
}
#endif

- (BOOL)checkPath:(NSString *)path 
   withAttributes:(NSDictionary *)attributes
{
#if defined(_WIN32)
  return NO;
#else
  struct stat st;
  const char *cpath = [path fileSystemRepresentation];

  if (lstat(cpath, &st) != 0 || S_ISLNK(st.st_mode)) {
    return NO;
  }

  switch (choice) {
    case GWPermWorldWritable:
      /* A sticky directory such as /tmp is world-writable by design: only
         owners can remove entries, so listing it would only be noise. */
      return (st.st_mode & S_IWOTH) != 0 && !(S_ISDIR(st.st_mode) && (st.st_mode & S_ISVTX));
    case GWPermSetuidSetgid:
      return (st.st_mode & (S_ISUID | S_ISGID)) != 0;
    case GWPermExecutableByAll:
      /* Directories always carry x for traversal; only files can be run. */
      return S_ISREG(st.st_mode) && (st.st_mode & (S_IXUSR | S_IXGRP | S_IXOTH))
             == (S_IXUSR | S_IXGRP | S_IXOTH);
#ifdef GW_HAS_ST_FLAGS
    case GWPermFileFlags:
      return st.st_flags != 0;
#endif
#ifdef GW_HAS_ACL
    case GWPermExtendedACL:
      return hasExtendedACL(cpath);
#endif
    default:
      return NO;
  }
#endif
}

- (BOOL)metadataModule
{
  return NO;
}

@end
