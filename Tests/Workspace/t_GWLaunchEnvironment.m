/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* What a started program gets from the toolkit table, and the table itself. */

#import <Foundation/Foundation.h>
#import "GWLaunchEnvironment.h"
#import "Testing.h"

#define TABLE @"../../Workspace/Resources/ToolkitEnvironment.plist"

static NSDictionary *Group(id requires, NSDictionary *lists, NSDictionary *variables)
{
  NSMutableDictionary *group = [NSMutableDictionary dictionary];

  if (requires != nil) {
    [group setObject: requires forKey: @"Requires"];
  }
  if (lists != nil) {
    [group setObject: lists forKey: @"Lists"];
  }
  if (variables != nil) {
    [group setObject: variables forKey: @"Variables"];
  }
  return group;
}

#define DICT(k, v) [NSDictionary dictionaryWithObject: v forKey: k]
#define LIST(v) [NSArray arrayWithObject: v]

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSArray *table = [NSArray arrayWithObjects:
    Group(LIST(@"/"), DICT(@"LD_PRELOAD", @"/one.so"), nil),
    Group(nil, DICT(@"LD_PRELOAD", @"/two.so"), nil),
    Group([NSArray arrayWithObjects: @"/", @"/no-such-quokka", nil],
          DICT(@"GTK_MODULES", @"absent"), DICT(@"ABSENT", @"1")),
    Group(@"/", DICT(@"MALFORMED", @"1"), nil),
    Group(nil, nil, DICT(@"PREFS", @"a:b")),
    @"not a group",
    DICT(@"Lists", @"not a dictionary"),
    nil];
  NSDictionary *env;
  NSUInteger i, preloads = 0;

  START_SET("a native program")
    env = GWEnvironmentWithToolkitTable(DICT(@"DISPLAY", @":7"), table, NO);
    PASS_EQUAL([env objectForKey: @"DISPLAY"], @":7", "keeps its environment");
    PASS_EQUAL([env objectForKey: @"LD_PRELOAD"], @"/two.so:/one.so", "gets every value of a list");
    PASS([env objectForKey: @"GTK_MODULES"] == nil && [env objectForKey: @"ABSENT"] == nil,
         "nothing of a group with a path that is missing");
    PASS([env objectForKey: @"MALFORMED"] == nil, "nor of one that does not say what it requires");
    PASS_EQUAL([env objectForKey: @"PREFS"], @"a:b", "and the variables");
    PASS_EQUAL(GWEnvironmentWithToolkitTable(env, table, NO), env, "a second time adds nothing");
    env = GWEnvironmentWithToolkitTable(DICT(@"LD_PRELOAD", @"/mine.so"), table, NO);
    PASS_EQUAL([env objectForKey: @"LD_PRELOAD"], @"/two.so:/one.so:/mine.so", "the user's list stays");
    env = GWEnvironmentWithToolkitTable(DICT(@"PREFS", @"mine"), table, NO);
    PASS_EQUAL([env objectForKey: @"PREFS"], @"mine", "the user's variable stays as it is");
  END_SET("a native program")

  START_SET("a program of another system")
    env = GWEnvironmentWithToolkitTable([NSDictionary dictionaryWithObjectsAndKeys:
      @"/mine.so", @"LD_PRELOAD", @"/lib", @"LD_LIBRARY_PATH", @"x", @"GTK_MODULES", @":7", @"DISPLAY", nil],
      table, YES);
    PASS([env objectForKey: @"LD_PRELOAD"] == nil && [env objectForKey: @"LD_LIBRARY_PATH"] == nil,
         "gets no native libraries");
    PASS([env objectForKey: @"GTK_MODULES"] == nil, "nor modules, even of an absent component");
    PASS_EQUAL([env objectForKey: @"PREFS"], @"a:b", "but the variables, which load nothing");
    PASS_EQUAL([env objectForKey: @"DISPLAY"], @":7", "and keeps the rest");
  END_SET("a program of another system")

  START_SET("the table of Workspace")
    table = [NSArray arrayWithContentsOfFile: TABLE];
    PASS([table count] > 0, "is an array");
    for (i = 0; i < [table count]; i++) {
      NSDictionary *group = [table objectAtIndex: i];
      NSString *preload = [[group objectForKey: @"Lists"] objectForKey: @"LD_PRELOAD"];

      if (preload != nil) {
        preloads++;
        PASS([[group objectForKey: @"Requires"] containsObject: preload],
             "%s is only preloaded where it is installed", [preload UTF8String]);
      }
    }
    PASS(preloads == 4, "names each preload");
    env = GWEnvironmentWithToolkitTable([NSDictionary dictionary], table, NO);
    PASS_EQUAL([env objectForKey: @"MOZ_DEFAULT_PREFS"],
               @"pref(\"widget.gtk.global-menu.enabled\", true);", "and Mozilla's preference");
  END_SET("the table of Workspace")

  [pool release];
  return 0;
}
