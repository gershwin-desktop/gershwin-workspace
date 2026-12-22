/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* ViewersCommon.h - small helpers shared by the contract tests of the
 * Viewers batch.  Everything goes through WTP and the file system; nothing
 * here names a class of either application. */

#import <Foundation/Foundation.h>
#import <unistd.h>
#import <sys/stat.h>
#import "Testing.h"
#import "WTPClient.h"
#import "WTPExpect.h"

/* Menu item states, as NSCellStateValue writes them (Foundation only here). */
#define VStateOff 0
#define VStateOn 1

/* Polls cond every 100 ms until it holds or secs elapse; yields YES/NO. */
#define VPOLL(secs, cond) \
  ({ \
    BOOL _vok = NO; \
    NSDate *_vdl = [NSDate dateWithTimeIntervalSinceNow: (secs)]; \
    while (!(_vok = (cond)) && [_vdl timeIntervalSinceNow] > 0) \
      { \
        [NSThread sleepForTimeInterval: 0.1]; \
      } \
    _vok; \
  })

static inline NSString *VTempRoot(NSString *tag)
{
  NSString *root = [[NSTemporaryDirectory()
      stringByAppendingPathComponent: [NSString stringWithFormat: @"wtp-%@-%d", tag, (int)getpid()]]
      stringByResolvingSymlinksInPath];
  NSFileManager *fm = [NSFileManager defaultManager];

  [fm removeItemAtPath: root error: NULL];
  [fm createDirectoryAtPath: root withIntermediateDirectories: YES attributes: nil error: NULL];
  return root;
}

static inline NSString *VMkdir(NSString *root, NSString *rel)
{
  NSString *p = [root stringByAppendingPathComponent: rel];

  [[NSFileManager defaultManager] createDirectoryAtPath: p
                            withIntermediateDirectories: YES
                                             attributes: nil
                                                  error: NULL];
  return p;
}

static inline NSString *VTouch(NSString *dir, NSString *name)
{
  NSString *p = [dir stringByAppendingPathComponent: name];

  [[NSFileManager defaultManager] createFileAtPath: p
                                          contents: [@"x" dataUsingEncoding: NSUTF8StringEncoding]
                                        attributes: nil];
  return p;
}

/* Removes root again, first making everything below it writable. */
static inline void VRemove(NSString *root)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSDirectoryEnumerator *e = [fm enumeratorAtPath: root];
  NSString *rel;

  chmod([root fileSystemRepresentation], 0755);
  while ((rel = [e nextObject]) != nil)
    {
      chmod([[root stringByAppendingPathComponent: rel] fileSystemRepresentation], 0755);
    }
  [fm removeItemAtPath: root error: NULL];
}

static inline NSString *VCanon(NSString *p)
{
  return [[p stringByStandardizingPath] stringByResolvingSymlinksInPath];
}

/* Opens path (browsing window when newBrowser) and waits for idle; answers
 * the window number or nil. */
static inline NSNumber *VOpen(WTPClient *c, NSString *path, BOOL newBrowser)
{
  NSDictionary *a = [c.app openFolder: path newBrowser: newBrowser];

  [c waitUntilIdle: 20.0];
  if (![WTPClient succeeded: a])
    {
      return nil;
    }
  return [a objectForKey: WTPKeyWindow];
}

static inline NSDictionary *VWin(WTPClient *c, NSNumber *n)
{
  return n == nil ? nil : [c windowNumbered: n];
}

static inline NSString *VProp(WTPClient *c, NSNumber *n, NSString *key)
{
  return [[VWin(c, n) objectForKey: key] description];
}

static inline BOOL VFlag(WTPClient *c, NSNumber *n, NSString *key)
{
  return [[VWin(c, n) objectForKey: key] boolValue];
}

static inline NSRect VFrame(WTPClient *c, NSNumber *n)
{
  return NSRectFromString([VWin(c, n) objectForKey: WTPWindowFrame]);
}

/* The window without title bar and border.  The old application does not
 * report it, so its frame stands in; a test that needs the content rect then
 * measures a bug of that application, which it states with WTP_PASS_FIXED. */
static inline NSRect VContent(WTPClient *c, NSNumber *n)
{
  NSString *content = [VWin(c, n) objectForKey: WTPWindowContentRect];

  return content != nil ? NSRectFromString(content) : VFrame(c, n);
}

static inline void VClose(WTPClient *c, NSNumber *n)
{
  if (n != nil && VWin(c, n) != nil)
    {
      [c.app closeWindow: n];
      [c waitUntilIdle: 20.0];
    }
}

/* Makes win the key window without changing what it shows. */
/* Brings window n to the front and waits until it is the key window: the
 * window manager hands over input focus asynchronously, so a menu command
 * sent before that would still reach the previous key window. */
/* Makes window n the one the user looks at.  The application marks a window
 * key as soon as it asks for focus, but a focus change the window manager
 * still had queued (for the window opened last, say) can arrive after that
 * and take it away again; so n counts as focused once it has stayed key for
 * half a second, and is asked again when it lost the focus. */
static inline BOOL VFocus(WTPClient *c, NSNumber *n)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow: 10.0];

  while ([deadline timeIntervalSinceNow] > 0)
    {
      int stable = 0;

      [c.app selectItems: [NSArray array] inWindow: n];
      [c waitUntilIdle: 20.0];
      while (stable < 5 && VFlag(c, n, WTPWindowKey))
        {
          stable++;
          [NSThread sleepForTimeInterval: 0.1];
        }
      if (stable == 5)
        {
          return YES;
        }
    }
  return NO;
}

static inline BOOL VMenu(WTPClient *c, NSString *path)
{
  NSDictionary *a = [c.app performMenuItem: path];

  [c waitUntilIdle: 20.0];
  return [WTPClient succeeded: a];
}

static inline NSInteger VMenuState(WTPClient *c, NSString *path)
{
  return [[[c menuItem: path] objectForKey: WTPMenuState] integerValue];
}

static inline BOOL VMenuEnabled(WTPClient *c, NSString *path)
{
  return [[[c menuItem: path] objectForKey: WTPMenuEnabled] boolValue];
}

static inline BOOL VSelected(WTPClient *c, NSNumber *n, NSString *name)
{
  return [[[c itemNamed: name inWindow: n] objectForKey: WTPItemSelected] boolValue];
}

/* Closes every viewer window that shows something under root. */
static inline void VCloseAllUnder(WTPClient *c, NSString *root)
{
  NSArray *all = [c.app windows];
  NSUInteger i;

  for (i = 0; i < [all count]; i++)
    {
      NSDictionary *w = [all objectAtIndex: i];
      NSString *p = [w objectForKey: WTPWindowPath];

      if ([[w objectForKey: WTPWindowKind] isEqual: WTPKindViewer] && p != nil
          && [VCanon(p) hasPrefix: root])
        {
          [c.app closeWindow: [w objectForKey: WTPWindowNumber]];
        }
    }
  [c waitUntilIdle: 20.0];
}

/* The Size column's text for the space files of the given paths take: their
 * disk blocks in rounded KB, at least one block, under 1 MB (S-VIEW-121). */
static inline NSString *VSpaceText(NSArray *paths)
{
  unsigned long long total = 0;
  NSUInteger i;

  for (i = 0; i < [paths count]; i++)
    {
      struct stat st;

      if (lstat([[paths objectAtIndex: i] fileSystemRepresentation], &st) == 0)
        {
          total += (unsigned long long)st.st_blocks * 512;
        }
    }
  return [NSString stringWithFormat: @"%.0f KB", (double)((total + 500) / 1000)];
}

static inline NSData *VRead(NSString *path)
{
  return [NSData dataWithContentsOfFile: path];
}

static inline BOOL VExists(NSString *path)
{
  return [[NSFileManager defaultManager] fileExistsAtPath: path];
}

/* Number of viewer windows. */
static inline NSUInteger VViewerCount(WTPClient *c)
{
  NSArray *all = [c.app windows];
  NSUInteger i, n = 0;

  for (i = 0; i < [all count]; i++)
    {
      if ([[[all objectAtIndex: i] objectForKey: WTPWindowKind] isEqual: WTPKindViewer])
        {
          n++;
        }
    }
  return n;
}

/* The window numbers of all viewer windows showing path. */
static inline NSArray *VViewersShowing(WTPClient *c, NSString *path)
{
  NSArray *all = [c.app windows];
  NSMutableArray *r = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [all count]; i++)
    {
      NSDictionary *w = [all objectAtIndex: i];
      NSString *p = [w objectForKey: WTPWindowPath];

      if ([[w objectForKey: WTPWindowKind] isEqual: WTPKindViewer] && p != nil
          && [VCanon(p) isEqualToString: VCanon(path)])
        {
          [r addObject: [w objectForKey: WTPWindowNumber]];
        }
    }
  return r;
}

/* Opens path in a spatial window: a browsing window is opened and switched
 * by View > View Behavior > Spatial.  Answers the number of the spatial
 * window, or nil. */
static inline NSNumber *VOpenSpatial(WTPClient *c, NSString *path)
{
  NSNumber *w = VOpen(c, path, YES);
  NSArray *showing;

  if (w == nil)
    {
      return nil;
    }
  VFocus(c, w);
  if (!VMenu(c, @"View > View Behavior > Spatial"))
    {
      return nil;
    }
  showing = VViewersShowing(c, path);
  return [showing lastObject];
}

/* Finds a file of the repository by its path relative to the repository
 * root: next to the test sources, or where the chroot mounts the checkout.
 * Answers nil when it is not there. */
static inline NSString *VRepoFile(NSString *rel)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *env = [[[NSProcessInfo processInfo] environment] objectForKey: @"WTP_REPO"];
  NSArray *bases = [NSArray arrayWithObjects:
                              env != nil ? env : @"/nonexistent",
                              @"/Developer/Library/Sources/gershwin-workspace",
                              [[fm currentDirectoryPath] stringByAppendingPathComponent: @"../.."],
                              [[fm currentDirectoryPath] stringByAppendingPathComponent: @".."],
                              nil];
  NSUInteger i;

  for (i = 0; i < [bases count]; i++)
    {
      NSString *p = [[bases objectAtIndex: i] stringByAppendingPathComponent: rel];

      if ([fm fileExistsAtPath: p])
        {
          return p;
        }
    }
  return nil;
}
