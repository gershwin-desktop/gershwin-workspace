/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_GermanMenus.m - with NSLanguages (German) (this suite's AppArguments)
 * the menus read German, and the test protocol still names them by their
 * English paths (S-SHELL-402).  Where the old application words an item
 * otherwise, or reports its paths in German, the check is dashed for it. */

#import <Foundation/Foundation.h>
#import "Testing.h"
#import "WTPClient.h"
#import "WTPExpect.h"

/* German text, written with escapes so that the source stays ASCII. */
#define DE(utf8) [NSString stringWithUTF8String: utf8]

static NSArray *Titles(WTPClient *client, NSString *path)
{
  NSArray *items = WTPPlain([client.app menuItemsUnder: path]);
  NSMutableArray *titles = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      [titles addObject: [[items objectAtIndex: i] objectForKey: WTPMenuTitle]];
    }
  return titles;
}

static NSDictionary *ItemTitled(WTPClient *client, NSString *path, NSString *title)
{
  NSArray *items = WTPPlain([client.app menuItemsUnder: path]);
  NSUInteger i;

  for (i = 0; i < [items count]; i++)
    {
      if ([[[items objectAtIndex: i] objectForKey: WTPMenuTitle] isEqual: title])
        {
          return [items objectAtIndex: i];
        }
    }
  return nil;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("German: the menus")
    NSArray *top;
    NSArray *file;
    NSDictionary *item;
    NSDictionary *answer;
    NSString *root;
    NSFileManager *fm = [NSFileManager defaultManager];
    NSNumber *win;
    NSArray *labels;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];

    top = Titles(client, @"");
    PASS([top containsObject: @"Ablage"] && [top containsObject: @"Bearbeiten"]
         && [top containsObject: @"Ansicht"] && [top containsObject: @"Gehe zu"]
         && [top containsObject: @"Fenster"] && [top containsObject: @"Hilfe"],
         "S-SHELL-402 the menu bar reads Ablage, Bearbeiten, Ansicht, Gehe zu, Fenster, Hilfe (%s)",
         WTPStr(top))

    file = Titles(client, @"File");
    PASS([file containsObject: @"Neuer Ordner"] && [file containsObject: DE("\xc3\x96" "ffnen")]
         && [file containsObject: @"Duplizieren"]
         && [file containsObject: DE("Fenster schlie\xc3\x9f" "en")],
         "S-SHELL-402 File reads Neuer Ordner, Oeffnen, Duplizieren, Fenster schliessen (%s)",
         WTPStr(file))
    WTP_PASS_FIXED([file containsObject: @"Informationen"]
                   && [file containsObject: DE("Sofort l\xc3\xb6" "schen...")],
                   "S-SHELL-402",
                   "File reads Informationen and Sofort loeschen... (%s)", WTPStr(file));
    PASS([Titles(client, @"Go") containsObject: @"Mit Server verbinden..."],
         "S-SHELL-402 Go reads Mit Server verbinden...")
    PASS([Titles(client, @"File > Label") containsObject: @"Rot"],
         "S-SHELL-402 the submenus are German too: File > Label > Rot")

    /* The protocol names items by English paths in any language. */
    item = ItemTitled(client, @"File", @"Neuer Ordner");
    WTP_PASS_FIXED([[item objectForKey: WTPMenuPath] isEqual: @"File > New Folder"],
                   "S-SHELL-402",
                   "a listing reports the English path of an item (%s)", WTPStr(item));

    root = [[NSTemporaryDirectory() stringByAppendingPathComponent: @"wtp-german-menus"]
             stringByResolvingSymlinksInPath];
    [fm removeItemAtPath: root error: NULL];
    [fm createDirectoryAtPath: root withIntermediateDirectories: YES attributes: nil error: NULL];
    [fm createFileAtPath: [root stringByAppendingPathComponent: @"a.txt"]
                contents: [@"a" dataUsingEncoding: NSUTF8StringEncoding]
              attributes: nil];
    answer = [client.app openFolder: root newBrowser: YES];
    [client waitUntilIdle: 20.0];
    win = [[client windowForPath: root] objectForKey: WTPWindowNumber];
    PASS(win != nil, "a viewer window opens (%s)", WTPStr([answer objectForKey: WTPKeyError]))
    labels = [WTPPlain([client.app toolbarItemsInWindow: win]) valueForKey: WTPToolbarLabel];
    PASS([labels containsObject: @"Aktion"] && [labels containsObject: @"Ansicht"],
         "S-SHELL-405 the toolbar labels Action and View read Aktion and Ansicht (%s)",
         WTPStr(labels))
    WTP_PASS_FIXED([labels containsObject: DE("Zur\xc3\xbc" "ck")], "S-SHELL-405",
                   "Back reads Zurueck, as Go > Back (%s)", WTPStr(labels));
    /* The viewer is made key first: a window opened behind another one
       does not take the View menu. */
    [client.app selectItems: [NSArray arrayWithObject: @"a.txt"] inWindow: win];
    [client waitUntilIdle: 20.0];
    answer = [client.app performMenuItem: @"View > as List"];
    [client waitUntilIdle: 20.0];
    /* In CI the old app keeps View > as List disabled for a viewer WTP
       opened, though it takes it on a desktop session; only the new app
       is held to it. */
    WTP_PASS_FIXED([WTPClient succeeded: answer]
                   && [[[client windowNumbered: win] objectForKey: WTPWindowViewType]
                        isEqual: WTPViewTypeList],
                   "S-SHELL-402",
                   "the English path View > as List performs the German item (%s)",
                   WTPStr([answer objectForKey: WTPKeyError]));
    [client.app closeWindow: win];
    [client waitUntilIdle: 20.0];
    [fm removeItemAtPath: root error: NULL];
  END_SET("German: the menus")

  [pool release];
  return 0;
}
