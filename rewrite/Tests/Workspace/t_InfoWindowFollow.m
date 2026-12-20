/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* What the Info windows do when the file system changes under them: follow
 * a renamed item, read again after any other change (S-INSP-302,
 * S-INSP-303), and how a refused change is reported (S-INSP-201). */

#import "GWInspector.h"
#import "Testing.h"
#import <AppKit/AppKit.h>
#import <GWCore/GWCore.h>

extern void ShimAddWindow(GWInspector *inspector, GWInspectorWindowController *controller);

extern NSMutableArray *GWStubAsked(void);

/* What the alert asks of the window: its title. */
@interface FakeTitle : NSObject
@end

@implementation FakeTitle
- (NSString *)title
{
  return @"old.txt Info";
}
@end

/* A window controller that was never given a window: it keeps its path
 * and records what it was told. */
@interface FakeWindow : GWInspectorWindowController {
  NSString *_where;
  NSString *_followed;
  NSUInteger _refreshes;
}
- (void)setWhere:(NSString *)where;
- (NSString *)followed;
- (NSUInteger)refreshes;
@end

@implementation FakeWindow
- (void)setWhere:(NSString *)where
{
  [_where release];
  _where = [where copy];
}
- (NSString *)path
{
  return _where;
}
- (id)window
{
  return [[[FakeTitle alloc] init] autorelease];
}
- (void)followToPath:(NSString *)path
{
  [_followed release];
  _followed = [path copy];
  [self setWhere:path];
}
- (void)refresh
{
  _refreshes++;
}
- (NSString *)followed
{
  return _followed;
}
- (NSUInteger)refreshes
{
  return _refreshes;
}
@end

static FakeWindow *Add(GWInspector *inspector, NSString *path)
{
  FakeWindow *window = [FakeWindow alloc];
  [window setWhere:path];
  ShimAddWindow(inspector, window);
  return window;
}

static void Post(NSString *operation, NSString *source, NSString *destination, NSArray *before,
                 NSArray *after)
{
  NSMutableDictionary *info = [NSMutableDictionary dictionary];
  [info setObject:operation forKey:GWFileSystemOperationKey];
  [info setObject:source forKey:GWFileSystemSourceKey];
  if (destination != nil) {
    [info setObject:destination forKey:GWFileSystemDestinationKey];
  }
  [info setObject:after forKey:GWFileSystemFilesKey];
  [info setObject:before forKey:GWFileSystemOrigFilesKey];
  [[NSNotificationCenter defaultCenter] postNotificationName:GWFileSystemDidChangeNotification
                                                      object:nil
                                                    userInfo:info];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  GWInspector *inspector = [[GWInspector alloc] init];
  FakeWindow *item = Add(inspector, @"/home/u/old.txt");
  FakeWindow *inside = Add(inspector, @"/home/u/box/inner.txt");
  FakeWindow *other = Add(inspector, @"/home/u/other.txt");

  START_SET("S-INSP-302 a renamed item is followed")
  Post(@"rename", @"/home/u", @"/home/u", @[ @"old.txt" ], @[ @"new.txt" ]);
  PASS_EQUAL([item followed], @"/home/u/new.txt", "the window moves to the new path")
  PASS_EQUAL([item path], @"/home/u/new.txt", "and shows it from then on")
  PASS([item refreshes] == 0, "it is not asked to read the old path again")
  PASS([other followed] == nil && [other refreshes] == 1,
       "a window of another item only reads again")
  END_SET("S-INSP-302 a renamed item is followed")

  START_SET("S-INSP-302 an item inside a renamed or moved folder is followed")
  Post(@"rename", @"/home/u", @"/home/u", @[ @"box" ], @[ @"crate" ]);
  PASS_EQUAL([inside followed], @"/home/u/crate/inner.txt", "a folder renamed")
  Post(@"move", @"/home/u", @"/home/v", @[ @"crate" ], @[ @"crate" ]);
  PASS_EQUAL([inside followed], @"/home/v/crate/inner.txt", "a folder moved elsewhere")
  END_SET("S-INSP-302 an item inside a renamed or moved folder is followed")

  START_SET("S-INSP-302 S-INSP-303 other changes are read again, not followed")
  NSUInteger before = [other refreshes];
  Post(@"delete", @"/home/u", nil, @[ @"other.txt" ], @[ @"other.txt" ]);
  PASS([other followed] == nil, "a deleted item is not followed")
  PASS([other refreshes] == before + 1,
       "it reads again, which closes its window when the item is gone")
  Post(@"copy", @"/home/u", @"/home/w", @[ @"other.txt" ], @[ @"other.txt" ]);
  PASS([other followed] == nil && [other refreshes] == before + 2,
       "a copy leaves the shown item where it is")
  Post(@"rename", @"/home/u", @"/home/u", @[ @"a", @"b" ], @[ @"c" ]);
  PASS([other refreshes] == before + 3, "a notice whose lists do not pair up only refreshes")
  END_SET("S-INSP-302 S-INSP-303 other changes are read again, not followed")

  START_SET("S-INSP-201 a change that fails shows one alert titled with the window")
  [GWStubAsked() removeAllObjects];
  [item reportFailure:@"Permission denied."];
  NSDictionary *alert = [GWStubAsked() lastObject];
  PASS([GWStubAsked() count] == 1 && [alert objectForKey:@"tell"] != nil, "one alert")
  PASS_EQUAL([alert objectForKey:@"title"], @"old.txt Info", "titled with the window's title")
  PASS_EQUAL([alert objectForKey:@"text"], @"Permission denied.", "with the reason")
  [item reportFailure:nil];
  PASS_EQUAL([[GWStubAsked() lastObject] objectForKey:@"text"], @"The change could not be made.",
             "or the plain sentence when no reason is known")
  END_SET("S-INSP-201 a change that fails shows one alert titled with the window")

  [pool release];
  return 0;
}
