/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* ItemsSupport.h - small helpers shared by the Items contract tests:
 * fixture folders, opening and closing viewers, polling with a timeout, and
 * the location of the Finder reference files. */

#import <Foundation/Foundation.h>
#import <unistd.h>
#import "WTPClient.h"

/* %s argument for an object in a PASS message (the %@ specifier trips -Wformat). */
#define WTPStr(x) [[WTPPlain(x) description] UTF8String]

/* A fresh, empty folder under the temporary directory (symlinks resolved
 * so paths compare equal with what the application reports). */
static inline NSString *ItemsTempRoot(NSString *tag)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *root = [[NSTemporaryDirectory()
      stringByAppendingPathComponent: [NSString stringWithFormat: @"wtp-items-%d-%@", (int)getpid(), tag]]
      stringByResolvingSymlinksInPath];

  [fm removeItemAtPath: root error: NULL];
  [fm createDirectoryAtPath: root withIntermediateDirectories: YES attributes: nil error: NULL];
  return root;
}

static inline void ItemsWrite(NSString *path, NSString *text)
{
  [[NSFileManager defaultManager] createFileAtPath: path
                                          contents: [text dataUsingEncoding: NSUTF8StringEncoding]
                                        attributes: nil];
}

/* Creates files f000.txt ... with one byte each. */
static inline void ItemsMakeFiles(NSString *root, int count)
{
  int i;

  for (i = 0; i < count; i++)
    {
      ItemsWrite([root stringByAppendingPathComponent: [NSString stringWithFormat: @"f%03d.txt", i]], @"x");
    }
}

static inline NSNumber *ItemsOpen(WTPClient *client, NSString *path)
{
  NSDictionary *w;

  [client.app openFolder: path newBrowser: YES];
  [client waitUntilIdle: 30.0];
  w = [client windowForPath: path];
  return [w objectForKey: WTPWindowNumber];
}

static inline void ItemsClose(WTPClient *client, NSNumber *window)
{
  if (window != nil)
    {
      [client.app closeWindow: window];
      [client waitUntilIdle: 30.0];
    }
}

/* A change the user makes, so the window has state to store: an untouched
 * folder that is opened and closed writes nothing (Q-C-0098).  Clean Up
 * places every icon, so each item gets a position record. */
static inline void ItemsCleanUp(WTPClient *client)
{
  [client.app performMenuItem: @"View > Clean Up"];
  [client waitUntilIdle: 30.0];
}

/* Poll cond (an expression) every 50 ms for up to secs seconds. */
#define ITEMS_WAIT(cond, secs)                                                                   \
  ({                                                                                             \
    NSDate *_until = [NSDate dateWithTimeIntervalSinceNow: (secs)];                              \
    BOOL _ok = (cond);                                                                           \
    while (!_ok && [_until timeIntervalSinceNow] > 0) {                                          \
      usleep(50000);                                                                             \
      _ok = (cond);                                                                              \
    }                                                                                            \
    _ok;                                                                                         \
  })

/* The Finder reference files, found through the Fixtures link next to the
 * suite (the A/B runner and a checkout both have Tests/Fixtures). */
static inline NSString *ItemsRefDir(void)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSString *dir = [fm currentDirectoryPath];
  int up;

  for (up = 0; up < 6; up++)
    {
      NSString *fx = [dir stringByAppendingPathComponent: @"Fixtures"];

      if ([fm fileExistsAtPath: fx])
        {
          NSString *tests = [[fx stringByResolvingSymlinksInPath] stringByDeletingLastPathComponent];

          return [tests stringByAppendingPathComponent: @"GWMetadata/interop/fixtures/finder106"];
        }
      dir = [dir stringByDeletingLastPathComponent];
    }
  return @"/nonexistent";
}

static inline NSArray *ItemsNames(WTPClient *client, NSNumber *window)
{
  return [NSArray arrayWithArray: [client itemNamesInWindow: window]];
}

/* The trashed items window helpers etc. */
static inline NSDictionary *ItemsItem(WTPClient *client, NSString *name, NSNumber *window)
{
  NSDictionary *d = [client itemNamed: name inWindow: window];

  return d == nil ? nil : [NSDictionary dictionaryWithDictionary: d];
}

/* The window number of the modal panel that is up, waiting up to secs;
 * nil when none appears. */
static inline NSNumber *ItemsModalPanel(WTPClient *c, NSTimeInterval secs)
{
  NSDate *until = [NSDate dateWithTimeIntervalSinceNow: secs];

  while ([until timeIntervalSinceNow] > 0)
    {
      NSArray *ws = [NSArray arrayWithArray: [c.app windows]];
      NSUInteger i;

      for (i = 0; i < [ws count]; i++)
        {
          NSDictionary *d = [NSDictionary dictionaryWithDictionary: [ws objectAtIndex: i]];

          if ([[d objectForKey: WTPWindowModal] boolValue])
            {
              return [NSNumber numberWithInteger: [[d objectForKey: WTPWindowNumber] integerValue]];
            }
        }
      usleep(100000);
    }
  return nil;
}
