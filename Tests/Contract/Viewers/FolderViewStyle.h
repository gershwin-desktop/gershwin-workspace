/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* FolderViewStyle.h - helpers of the tests of a folder's own view style
 * (t_FolderViewStyle.m, t_WorkspaceRestartViewStyle.m): the vstl record
 * read with the Items suite's strict reader of the store format, the View
 * menu and the View Options box that set it, and moving a window into a
 * folder. */

#import "ViewersCommon.h"
#include "DSParse.inc"

/* The style stored for name in the store of dir, as its four letters. */
static inline NSString *Style(NSString *dir, NSString *name)
{
  DSRecord *r = [[DSFile fileAtPath: [dir stringByAppendingPathComponent: @".DS_Store"]]
                  recordNamed: name code: @"vstl"];

  if (r == nil || ![[r type] isEqual: @"type"] || [[r value] length] != 4)
    {
      return nil;
    }
  return [[[NSString alloc] initWithData: [r value] encoding: NSASCIIStringEncoding] autorelease];
}

/* Every name/code pair of the store of dir, for the messages. */
static inline NSString *Records(NSString *dir)
{
  NSArray *all = [[DSFile fileAtPath: [dir stringByAppendingPathComponent: @".DS_Store"]] records];
  NSMutableArray *pairs = [NSMutableArray array];
  NSUInteger i;

  for (i = 0; i < [all count]; i++)
    {
      DSRecord *r = [all objectAtIndex: i];

      [pairs addObject: [NSString stringWithFormat: @"%@/%@", [r name], [r code]]];
    }
  return [pairs componentsJoinedByString: @" "];
}

static inline NSNumber *Panel(WTPClient *c)
{
  NSArray *windows = [c.app windows];
  NSUInteger i;

  for (i = 0; i < [windows count]; i++)
    {
      NSDictionary *d = [windows objectAtIndex: i];

      if ([[d objectForKey: WTPWindowTitle] rangeOfString: @"View Options"].location != NSNotFound)
        {
          return [d objectForKey: WTPWindowNumber];
        }
    }
  return nil;
}

/* Shows folder in a window of its own and chooses the view by the View
 * menu item ("View > as List"), then waits until the style is in the
 * parent's store as code.  Answers whether the menu item was performed. */
static inline BOOL ChooseView(WTPClient *c, NSString *folder, NSString *item, NSString *code)
{
  NSNumber *w = VOpen(c, folder, YES);
  BOOL chosen;

  VFocus(c, w);
  chosen = VMenu(c, item);
  VPOLL(5.0, [Style([folder stringByDeletingLastPathComponent], [folder lastPathComponent])
               isEqual: code]);
  VClose(c, w);
  return chosen;
}

/* Shows folder in a window of its own in the view it opens in, ticks
 * "Always open in <box>" in View Options and waits until the style is in
 * the parent's store as code.  Answers whether the box was pressed. */
static inline BOOL AlwaysOpenIn(WTPClient *c, NSString *folder, NSString *box, NSString *code)
{
  NSNumber *w = VOpen(c, folder, YES);
  NSNumber *panel;
  BOOL pressed;

  VFocus(c, w);
  VMenu(c, @"View > Show View Options");
  VPOLL(5.0, Panel(c) != nil);
  panel = Panel(c);
  pressed = panel != nil && [WTPClient succeeded: [c.app pressButton: box inWindow: panel]];
  [c waitUntilIdle: 20.0];
  VPOLL(5.0, [Style([folder stringByDeletingLastPathComponent], [folder lastPathComponent])
               isEqual: code]);
  if (panel != nil)
    {
      [c.app closeWindow: panel];
      [c waitUntilIdle: 20.0];
    }
  VClose(c, w);
  return pressed;
}

/* Moves window w into its folder name by Command-Down. */
static inline void Enter(WTPClient *c, NSNumber *w, NSString *name)
{
  VFocus(c, w);
  [c.app selectItems: [NSArray arrayWithObject: name] inWindow: w];
  [c waitUntilIdle: 20.0];
  [c.app typeKeys: @"{cmd+down}" inWindow: w];
  [c waitUntilIdle: 20.0];
}

static inline BOOL Shows(WTPClient *c, NSNumber *w, NSString *path, NSString *type)
{
  return [VCanon(VProp(c, w, WTPWindowPath)) isEqual: VCanon(path)]
    && [VProp(c, w, WTPWindowViewType) isEqual: type];
}
