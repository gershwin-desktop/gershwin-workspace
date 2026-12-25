/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_GermanAlerts.m - with NSLanguages (German) the questions and the
 * names an operation gives read German (S-SHELL-400): the question of
 * Delete Immediately and its buttons, and the name of a new folder.
 * Where the old application words them otherwise, the check is dashed. */

#import "Testing.h"
#import "WTPClient.h"
#import "WTPExpect.h"
#import <Foundation/Foundation.h>

/* German text, written with escapes so that the source stays ASCII. */
#define DE(utf8) [NSString stringWithUTF8String:utf8]

static WTPClient *C;

/* A command that raises a modal question answers late: the timeout
 * absorbs it. */
static void Menu(NSString *path)
{
  [[(NSDistantObject *)C.app connectionForProxy] setReplyTimeout:4.0];
  NS_DURING
  [C.app performMenuItem:path];
  NS_HANDLER
  NS_ENDHANDLER
  [[(NSDistantObject *)C.app connectionForProxy] setReplyTimeout:60.0];
}

static NSNumber *Modal(NSTimeInterval timeout)
{
  NSDate *deadline = [NSDate dateWithTimeIntervalSinceNow:timeout];

  do {
    NSArray *all = WTPPlain([C.app windows]);
    NSUInteger i;

    for (i = 0; i < [all count]; i++) {
      NSDictionary *d = [all objectAtIndex:i];

      if ([[d objectForKey:WTPWindowModal] boolValue]) {
        return [d objectForKey:WTPWindowNumber];
      }
    }
    [NSThread sleepForTimeInterval:0.2];
  } while ([deadline timeIntervalSinceNow] > 0);
  return nil;
}

/* Every text of the window's controls, joined by newlines; empty where
 * the application cannot list them (the old one has no -controlsInWindow:). */
static NSString *Texts(NSNumber *window)
{
  NSArray *controls = nil;
  NSMutableArray *texts = [NSMutableArray array];
  NSUInteger i;

  NS_DURING
  controls = WTPPlain([C.app controlsInWindow:window]);
  NS_HANDLER
  controls = nil;
  NS_ENDHANDLER

  for (i = 0; i < [controls count]; i++) {
    NSString *title = [[controls objectAtIndex:i] objectForKey:WTPControlTitle];

    if ([title length] > 0) {
      [texts addObject:title];
    }
  }
  return [texts componentsJoinedByString:@"\n"];
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSFileManager *fm = [NSFileManager defaultManager];

  START_SET("German: the questions of operations")
  NSString *root;
  NSNumber *win;
  NSNumber *modal;
  NSString *texts;

  C = [WTPClient connectWithTimeout:3.0];
  if (C == nil) {
    SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
  }
  [C waitUntilIdle:20.0];

  root = [[NSTemporaryDirectory() stringByAppendingPathComponent:@"wtp-german-alerts"]
      stringByResolvingSymlinksInPath];
  [fm removeItemAtPath:root error:NULL];
  [fm createDirectoryAtPath:root withIntermediateDirectories:YES attributes:nil error:NULL];
  [fm createFileAtPath:[root stringByAppendingPathComponent:@"a.txt"]
              contents:[@"a" dataUsingEncoding:NSUTF8StringEncoding]
            attributes:nil];
  [C.app openFolder:root newBrowser:YES];
  [C waitUntilIdle:20.0];
  win = [[C windowForPath:root] objectForKey:WTPWindowNumber];
  PASS(win != nil, "a viewer window opens")
  [C.app setViewType:WTPViewTypeIcon ofWindow:win];
  [C.app selectItems:[NSArray arrayWithObject:@"a.txt"] inWindow:win];
  [C waitUntilIdle:20.0];

  Menu(@"File > Delete Immediately...");
  modal = Modal(5.0);
  PASS(modal != nil, "S-SHELL-400 Delete Immediately asks first")
  texts = modal != nil ? Texts(modal) : @"";
  WTP_PASS_FIXED([texts rangeOfString:DE("M\xc3\xb6"
                                         "chten Sie")]
                             .location != NSNotFound &&
                     [texts rangeOfString:DE("wirklich l\xc3\xb6"
                                             "schen?")]
                             .location != NSNotFound,
                 "S-SHELL-400", "the question reads German (%s)", [texts UTF8String]);
  WTP_PASS_FIXED([texts rangeOfString:DE("L\xc3\xb6"
                                         "schen")]
                             .location != NSNotFound &&
                     [texts rangeOfString:@"Abbrechen"].location != NSNotFound,
                 "S-SHELL-400", "its buttons are Loeschen and Abbrechen (%s)", [texts UTF8String]);
  if (modal != nil) {
    BOOL pressed = [WTPClient succeeded:[C.app pressButton:@"Abbrechen" inWindow:modal]];

    WTP_PASS_FIXED(pressed, "S-SHELL-400", "Abbrechen is pressed by its German title");
    if (!pressed) {
      [C.app pressButton:@"Cancel" inWindow:modal];
    }
    [C waitUntilIdle:20.0];
  }
  PASS([fm fileExistsAtPath:[root stringByAppendingPathComponent:@"a.txt"]],
       "S-SHELL-400 Abbrechen keeps the item")

  Menu(@"File > New Folder");
  [C waitUntilIdle:20.0];
  [NSThread sleepForTimeInterval:1.0];
  /* The old application names it in English in any language. */
  WTP_PASS_FIXED([fm fileExistsAtPath:[root stringByAppendingPathComponent:@"Neuer Ordner"]],
                 "S-SHELL-400", "a new folder is named Neuer Ordner (%s)",
                 WTPStr([fm contentsOfDirectoryAtPath:root error:NULL]));

  [C.app closeWindow:win];
  [C waitUntilIdle:20.0];
  [fm removeItemAtPath:root error:NULL];
  END_SET("German: the questions of operations")

  [pool release];
  return 0;
}
