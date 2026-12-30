/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The name label of the Dock (S-DOCK-056, Q-B-0171, Q-B-0173): it waits
 * for the pointer to rest, moves at once from one tile to the next and
 * follows a tile that moves under a still pointer.  The Dock is the
 * application's own window controller, on a private X server and with
 * defaults that live in memory. */

#import "../Platform/ApplicationTestSupport.h"
#import "GWDockLabel.h"
#import "GWDockTile.h"
#import "GWDockWindowController.h"
#import "Testing.h"
#import <GWCore/GWCore.h>
#import <GWPlatform/GWPlatform.h>
#import <objc/runtime.h>
#include <unistd.h>

extern NSString *ShimDockServiceName(void);
extern void ShimIsolateFromSession(void);

/* Defaults that live in memory only, so a test never touches the user's.
 * What the test has not set is read from the global domain, as it would
 * be: the menu font comes from there. */
@interface MemoryDefaults : NSUserDefaults {
  NSMutableDictionary *_store;
}
@property (nonatomic, readonly) NSMutableDictionary *store;
@property (nonatomic, retain) NSDictionary *global;
@end

@implementation MemoryDefaults
- (NSMutableDictionary *)store
{
  if (_store == nil) {
    _store = [[NSMutableDictionary alloc] init];
  }
  return _store;
}
- (id)objectForKey:(NSString *)key
{
  id value = [self.store objectForKey:key];
  return value != nil ? value : [self.global objectForKey:key];
}
- (void)setObject:(id)value forKey:(NSString *)key
{
  [self.store setObject:value forKey:key];
}
- (void)removeObjectForKey:(NSString *)key
{
  [self.store removeObjectForKey:key];
}
- (BOOL)boolForKey:(NSString *)key
{
  return [[self.store objectForKey:key] boolValue];
}
- (NSInteger)integerForKey:(NSString *)key
{
  return [[self.store objectForKey:key] integerValue];
}
- (NSArray *)arrayForKey:(NSString *)key
{
  id value = [self.store objectForKey:key];
  return [value isKindOfClass:[NSArray class]] ? value : nil;
}
- (NSDictionary *)dictionaryForKey:(NSString *)key
{
  id value = [self.store objectForKey:key];
  return [value isKindOfClass:[NSDictionary class]] ? value : nil;
}
- (void)setBool:(BOOL)value forKey:(NSString *)key
{
  [self.store setObject:@(value) forKey:key];
}
- (void)setInteger:(NSInteger)value forKey:(NSString *)key
{
  [self.store setObject:@(value) forKey:key];
}
- (NSDictionary *)persistentDomainForName:(NSString *)name
{
  return nil;
}
- (BOOL)synchronize
{
  return YES;
}
@end

static MemoryDefaults *Memory;

static id MemoryStandardDefaults(id self, SEL _cmd)
{
  return Memory;
}

/* The Dock reads and writes the shared defaults: they are replaced for
 * the whole process before anything else uses them. */
static void UseMemoryDefaults(void)
{
  Memory = [[MemoryDefaults alloc] init];
  Memory.global = [[NSUserDefaults standardUserDefaults] persistentDomainForName:NSGlobalDomain];
  Method method = class_getClassMethod([NSUserDefaults class], @selector(standardUserDefaults));
  method_setImplementation(method, (IMP)MemoryStandardDefaults);
}

@interface GWDockWindowController (LabelAccess)
- (void)layOut;
- (void)computeFramesInto:(NSMutableArray *)frames progress:(CGFloat)progress;
- (void)updateLabel:(NSTimeInterval)now;
@end

static NSRect LabelFrame(GWDockWindowController *dock)
{
  return [[[dock valueForKey:@"_label"] valueForKeyPath:@"_panel.frame"] rectValue];
}

static NSString *LabelText(GWDockWindowController *dock)
{
  return [[dock valueForKey:@"_label"] valueForKeyPath:@"_view.text"];
}

static BOOL LabelUp(GWDockWindowController *dock)
{
  return [[dock valueForKey:@"_label"] visible];
}

/* A time of the order the clock gives: the label's delay is measured by
 * subtracting two such times. */
static NSTimeInterval Seconds(NSTimeInterval offset)
{
  return 720000000.0 + offset;
}

/* The pointer rests at the middle of a tile (view coordinates); tile 0 is
 * the Workspace, then the applications. */
static void PointAt(GWDockWindowController *dock, NSUInteger index)
{
  NSRect frame = [[[dock valueForKey:@"_frames"] objectAtIndex:index] rectValue];
  [dock setValue:[NSValue valueWithPoint:NSMakePoint(NSMidX(frame), NSMidY(frame))]
          forKey:@"_lastPointer"];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *root = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_DockLabel-%d", (int)getpid()]];
  NSFileManager *manager = [NSFileManager defaultManager];
  [manager removeItemAtPath:root error:NULL];
  UseMemoryDefaults();
  ShimIsolateFromSession();

  START_SET("S-DOCK-056 Q-B-0171 Q-B-0173 the name label")
  if (!StartApplicationServer()) {
    SKIP("no Xvfb could start")
  }
  NSString *alpha = [root stringByAppendingPathComponent:@"apps/Alpha.app"];
  NSString *beta = [root stringByAppendingPathComponent:@"apps/Beta.app"];
  for (NSString *path in @[ alpha, beta ]) {
    [manager createDirectoryAtPath:path withIntermediateDirectories:YES attributes:nil error:NULL];
  }
  [Memory.store removeAllObjects];
  [Memory.store addEntriesFromDictionary:@{
    @"applications" : @{
      @"0" : @{ @"name" : @"Alpha", @"path" : alpha },
      @"1" : @{ @"name" : @"Beta", @"path" : beta }
    }
  }];
  GWDockWindowController *dock =
      [[[GWDockWindowController alloc] initWithIconServiceName:ShimDockServiceName()] autorelease];
  [dock setValue:@YES forKey:@"_startupScanned"];
  [dock layOut];
  [dock showDock];
  /* The Dock magnifies only under a compositing manager, and there is none
   * on the test's X server.  Without magnification the label would read the
   * real pointer rather than the one PointAt sets. */
  [dock setValue:@YES forKey:@"_composited"];
  [dock setValue:@YES forKey:@"_magnify"];
  [dock computeFramesInto:[dock valueForKey:@"_frames"] progress:0];
  PASS([[dock valueForKey:@"_shown"] boolValue], "the Dock is shown");

  PointAt(dock, 1);
  [dock updateLabel:Seconds(0)];
  PASS(!LabelUp(dock), "no label the moment the pointer arrives");
  [dock updateLabel:Seconds(0.25)];
  PASS(!LabelUp(dock), "nor before 0.35 seconds, so a sweep across the Dock flashes none");
  [dock updateLabel:Seconds(0.5)];
  PASS(LabelUp(dock) && [LabelText(dock) isEqual:@"Alpha"], "it appears after 0.35 seconds");

  PointAt(dock, 2);
  [dock updateLabel:Seconds(0.75)];
  PASS(LabelUp(dock) && [LabelText(dock) isEqual:@"Beta"], "it moves at once to the next tile");

  /* The tile grows under a pointer that does not move: the label follows. */
  NSRect before = LabelFrame(dock);
  NSMutableArray *frames = [dock valueForKey:@"_frames"];
  NSRect cell = [[frames objectAtIndex:2] rectValue];
  [frames replaceObjectAtIndex:2 withObject:[NSValue valueWithRect:NSInsetRect(cell, -20, -20)]];
  [dock updateLabel:Seconds(0.875)];
  PASS(!NSEqualRects(before, LabelFrame(dock)),
       "it follows a magnified tile while the pointer stands still");

  [dock setValue:@YES forKey:@"_dragging"];
  [dock updateLabel:Seconds(1)];
  PASS(!LabelUp(dock), "a drag takes it away");
  [dock setValue:@NO forKey:@"_dragging"];
  [dock updateLabel:Seconds(1.125)];
  PASS(!LabelUp(dock), "and it waits for the pointer to rest again");
  END_SET("S-DOCK-056 Q-B-0171 Q-B-0173 the name label")

  [manager removeItemAtPath:root error:NULL];
  [pool release];
  return 0;
}
