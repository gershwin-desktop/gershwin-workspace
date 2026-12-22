/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_RenamePlace.m - an icon that is renamed stays where it was, in a folder
 * window and on the Desktop, as the old application does; the icons around
 * it do not move into its place.  Cards: S-VIEW-035, S-CORE-091. */

#import "KeyProbe.h"

static NSString *FrameOf(NSNumber *w, NSString *name)
{
  return [[client itemNamed:name inWindow:w] objectForKey:WTPItemFrame];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Keys: a renamed icon keeps its place")
  NSString *root, *d, *desk, *before, *cc, *dd;
  NSNumber *w, *dn;

  client = [WTPClient connectWithTimeout:3.0];
  if (client == nil) {
    SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
  }
  [client waitUntilIdle:20.0];
  root = VTempRoot(@"renameplace");
  d = VMkdir(root, @"d");
  VTouch(d, @"aa.txt");
  VTouch(d, @"bb.txt");
  VTouch(d, @"cc.txt");
  VTouch(d, @"dd.txt");
  w = VOpen(client, d, YES);
  VFocus(client, w);
  PASS(VPOLL(5.0, FrameOf(w, @"bb.txt") != nil), "the folder window shows the icons")
  before = FrameOf(w, @"bb.txt");
  cc = FrameOf(w, @"cc.txt");
  dd = FrameOf(w, @"dd.txt");
  Select(w, @"bb.txt");
  Do(w, @"{return}");
  Do(w, @"{cmd+a}zz");
  Do(w, @"{return}");
  PASS(VPOLL(5.0, FrameOf(w, @"zz.txt") != nil && FrameOf(w, @"bb.txt") == nil),
       "the icon has its new name")
  PASS([FrameOf(w, @"zz.txt") isEqual:before], "the renamed icon stays in its place (%s -> %s)",
       WTPStr(before), WTPStr(FrameOf(w, @"zz.txt")))
  PASS([FrameOf(w, @"cc.txt") isEqual:cc] && [FrameOf(w, @"dd.txt") isEqual:dd],
       "the icons after it keep theirs")
  VCloseAllUnder(client, root);
  VRemove(root);

  /* the Desktop */
  desk = [ShHome() stringByAppendingPathComponent:@"Desktop"];
  ShWrite([desk stringByAppendingPathComponent:@"aa.txt"], @"a");
  ShWrite([desk stringByAppendingPathComponent:@"bb.txt"], @"a");
  ShWrite([desk stringByAppendingPathComponent:@"cc.txt"], @"a");
  [NSThread sleepForTimeInterval:2.0];
  [client waitUntilIdle:10.0];
  dn = [[ShWindowsOfKind(client, WTPKindDesktop) objectAtIndex:0] objectForKey:WTPWindowNumber];
  before = FrameOf(dn, @"bb.txt");
  cc = FrameOf(dn, @"cc.txt");
  PASS(before != nil && cc != nil, "the Desktop shows the icons")
  ShSh([NSString stringWithFormat:@"DISPLAY=%@; export DISPLAY; xdotool mousemove 400 400 click 1",
                                  ShDisplay()],
       NULL);
  [NSThread sleepForTimeInterval:1.0];
  [client.app typeKeys:@"b" inWindow:dn];
  [client.app typeKeys:@"{return}zz{return}" inWindow:dn];
  [client waitUntilIdle:20.0];
  PASS(VPOLL(5.0, FrameOf(dn, @"zz.txt") != nil && FrameOf(dn, @"bb.txt") == nil),
       "the Desktop icon has its new name")
  PASS([FrameOf(dn, @"zz.txt") isEqual:before] && [FrameOf(dn, @"cc.txt") isEqual:cc],
       "the renamed Desktop icon stays in its place, the next one in its own (%s -> %s)",
       WTPStr(before), WTPStr(FrameOf(dn, @"zz.txt")))
  [[NSFileManager defaultManager] removeItemAtPath:[desk stringByAppendingPathComponent:@"aa.txt"]
                                             error:NULL];
  [[NSFileManager defaultManager] removeItemAtPath:[desk stringByAppendingPathComponent:@"zz.txt"]
                                             error:NULL];
  [[NSFileManager defaultManager] removeItemAtPath:[desk stringByAppendingPathComponent:@"cc.txt"]
                                             error:NULL];
  END_SET("Keys: a renamed icon keeps its place")

  [pool release];
  return 0;
}
