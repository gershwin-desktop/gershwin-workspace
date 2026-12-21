/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_ViewOptionsPanel.m - the View Options panel (S-PREF-300 to S-PREF-306),
 * the Trash window's title (S-VIEW-306) and the folder path published on
 * the window for the window manager (S-VIEW-340).  Cards: Q-C-0244,
 * Q-C-0245, Q-C-0246, Q-C-0248, Q-C-0040, Q-C-0075. */

#import "Testing.h"
#import "WTPExpect.h"
#import "MiscSupport.h"
#import <X11/Xlib.h>
#import <X11/Xatom.h>

/* The panel window, found by its title. */
static NSNumber *PPanel(WTPClient *c)
{
  NSArray *windows = MSPlain([c.app windows]);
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

static BOOL PPress(WTPClient *c, NSString *title)
{
  NSNumber *panel = PPanel(c);
  BOOL ok = panel != nil && [WTPClient succeeded: [c.app pressButton: title inWindow: panel]];

  [c waitUntilIdle: 20.0];
  return ok;
}

static void PFocus(WTPClient *c, NSNumber *w)
{
  [c.app selectItems: [NSArray array] inWindow: w];
  [c waitUntilIdle: 20.0];
  MS_POLL([[[c windowNumbered: w] objectForKey: WTPWindowKey] boolValue], 5.0);
}

static NSDictionary *PRecordPlist(NSString *parent, NSString *name, NSString *code)
{
  id v = MSRecord(parent, name, code);

  if (![v isKindOfClass: [NSData class]])
    {
      return nil;
    }
  return [NSPropertyListSerialization propertyListFromData: v
                                          mutabilityOption: NSPropertyListImmutable
                                                    format: NULL
                                          errorDescription: NULL];
}

/* The X window that carries the folder path property with value path. */
static BOOL PHasPathProperty(Display *dpy, Window window, Atom property, NSString *path, int depth)
{
  Atom type;
  int format;
  unsigned long count, after;
  unsigned char *data = NULL;
  Window rootReturn, parent, *children = NULL;
  unsigned int n, i;
  BOOL found = NO;

  if (XGetWindowProperty(dpy, window, property, 0, 4096, False, AnyPropertyType, &type, &format,
                         &count, &after, &data) == Success && data != NULL)
    {
      found = [[NSString stringWithUTF8String: (const char *)data] isEqual: path];
      XFree(data);
    }
  if (found || depth > 3)
    {
      return found;
    }
  if (XQueryTree(dpy, window, &rootReturn, &parent, &children, &n))
    {
      for (i = 0; i < n && !found; i++)
        {
          found = PHasPathProperty(dpy, children[i], property, path, depth + 1);
        }
      if (children != NULL)
        {
          XFree(children);
        }
    }
  return found;
}

static BOOL PPathPublished(NSString *path)
{
  Display *dpy = XOpenDisplay(NULL);
  BOOL found;

  if (dpy == NULL)
    {
      return NO;
    }
  /* The walk reads properties of windows it listed a moment earlier.  Without the grab, a window
   * the application destroys in between (transient helper windows while the folder window opens)
   * makes X_GetProperty fail with BadWindow, and Xlib's default handler then aborts the process. */
  XGrabServer(dpy);
  found = PHasPathProperty(dpy, DefaultRootWindow(dpy), XInternAtom(dpy, "_GW_SPATIAL_PATH", False),
                           path, 0);
  XUngrabServer(dpy);
  XCloseDisplay(dpy);
  return found;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  WTPClient *client;

  START_SET("Misc: view options panel")
    NSString *root, *folder;
    NSNumber *w, *panel;
    NSDictionary *item, *icvp;
    NSString *title;
    NSRect frame, again;
    NSArray *tiles;
    NSUInteger i;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    [client waitUntilIdle: 20.0];
    root = MSFreshRoot(@"viewoptions");
    folder = [root stringByAppendingPathComponent: @"Options Folder"];
    [[NSFileManager defaultManager] createDirectoryAtPath: folder
                              withIntermediateDirectories: YES
                                               attributes: nil
                                                    error: NULL];
    MSWriteFile(folder, @"one.txt", @"1");
    MSWriteFile(folder, @"two.txt", @"2");

    MSOpen(client, folder, YES, &w);
    PFocus(client, w);

    /* S-VIEW-340: the folder path is a property of the window. */
    MS_POLL(PPathPublished(folder), 5.0);
    WTP_PASS_FIXED(PPathPublished(folder), "S-VIEW-340", "S-VIEW-340 the window publishes its folder path");

    /* S-PREF-300: one panel, titled with the folder's name. */
    [client.app performMenuItem: @"View > Show View Options"];
    [client waitUntilIdle: 20.0];
    panel = PPanel(client);
    title = [[client windowNumbered: panel] objectForKey: WTPWindowTitle];
    PASS(panel != nil && [title rangeOfString: @"Options Folder"].location != NSNotFound,
         "S-PREF-300 View Options is titled with the folder's name (%s)", WTPStr(title))

    /* S-PREF-301: the icon pane. */
    PASS(PPress(client, @"Show icon preview"), "S-PREF-301 the icon pane has Show icon preview")
    PASS(PPress(client, @"White"), "S-PREF-301 the icon pane offers a white background")
    WTP_PASS_FIXED(PPress(client, @"Right"), "S-PREF-301", "S-PREF-301 the label can go to the right");
    /* The press happens after the answer: poll for its effect. */
    MS_POLL(NSMinX(MSFrameOf(MSPlain([client itemNamed: @"one.txt" inWindow: w]), WTPItemLabelFrame))
            >= NSMaxX(MSFrameOf(MSPlain([client itemNamed: @"one.txt" inWindow: w]), WTPItemIconFrame)) - 1,
            3.0);
    item = MSPlain([client itemNamed: @"one.txt" inWindow: w]);
    WTP_PASS_FIXED(NSMinX(MSFrameOf(item, WTPItemLabelFrame)) >= NSMaxX(MSFrameOf(item, WTPItemIconFrame)) - 1, "S-PREF-301",
                   "S-PREF-301 with the label on the right the name is beside the icon (%s %s)",
                   WTPStr([item objectForKey: WTPItemIconFrame]), WTPStr([item objectForKey: WTPItemLabelFrame]));
    PASS(PPress(client, @"Bottom"), "S-PREF-301 and back to the bottom")

    /* S-PREF-305: written about 0.4 s after the change, with the window open. */
    PASS(PPress(client, @"Show item info"), "S-PREF-301 the icon pane has Show item info")
    MS_POLL([[PRecordPlist(root, @"Options Folder", @"icvp") objectForKey: @"showItemInfo"] boolValue], 3.0);
    icvp = PRecordPlist(root, @"Options Folder", @"icvp");
    PASS([[icvp objectForKey: @"showItemInfo"] boolValue],
         "S-PREF-305 a change is written to the folder's record while the window stays open")

    /* S-PREF-304: Always open in, the only way the style is written. */
    PASS(MSRecord(root, @"Options Folder", @"vstl") == nil, "no view style is stored yet")
    PASS(PPress(client, @"Always open in icon view"), "S-PREF-304 the box is offered")
    MS_POLL(MSRecord(root, @"Options Folder", @"vstl") != nil, 3.0);
    PASS([[MSRecord(root, @"Options Folder", @"vstl") description] isEqual: @"icnv"],
         "S-PREF-304 Always open in icon view stores the style (%s)",
         WTPStr([MSRecord(root, @"Options Folder", @"vstl") description]))
    PASS(PPress(client, @"Always open in icon view"), "S-PREF-304 untick it")
    MS_POLL(MSRecord(root, @"Options Folder", @"vstl") == nil, 3.0);
    PASS(MSRecord(root, @"Options Folder", @"vstl") == nil, "S-PREF-304 unticked, the style is dropped")

    /* S-PREF-302: the list pane, columns by their titles. */
    [client.app setViewType: WTPViewTypeList ofWindow: w];
    [client waitUntilIdle: 20.0];
    PASS(PPress(client, @"Date Created"), "S-PREF-302 the list pane offers the Date Created column")
    MS_POLL([[MSPlain([client itemNamed: @"one.txt" inWindow: w]) objectForKey: WTPItemCells]
                objectForKey: @"dateCreated"] != nil, 3.0);
    item = MSPlain([client itemNamed: @"one.txt" inWindow: w]);
    WTP_PASS_FIXED([[item objectForKey: WTPItemCells] objectForKey: @"dateCreated"] != nil, "S-PREF-302",
                   "S-PREF-302 ticking it shows the column");
    PASS(PPress(client, @"Use relative dates") && PPress(client, @"Always open in list view"),
         "S-PREF-302 the list pane has Use relative dates and Always open in list view")
    WTP_PASS_FIXED(PPress(client, @"Large"), "S-PREF-302", "S-PREF-302 the list icon size can be large");

    /* S-PREF-303: the column pane. */
    [client.app setViewType: WTPViewTypeColumn ofWindow: w];
    [client waitUntilIdle: 20.0];
    PASS(PPress(client, @"Show icons") && PPress(client, @"Show icons"),
         "S-PREF-303 the column pane has Show icons")
    PASS(PPress(client, @"Show preview column"), "S-PREF-303 and Show preview column")
    PPress(client, @"Show preview column");

    /* S-PREF-306: the place survives closing and opening the panel. */
    panel = PPanel(client);
    frame = NSRectFromString([[client windowNumbered: panel] objectForKey: WTPWindowFrame]);
    PASS(NSWidth(frame) >= 520 && NSWidth(frame) <= 800,
         "S-PREF-306 the panel is 520 to 800 wide (%g)", NSWidth(frame))
    frame.origin.x = 60;
    frame.size.width = 600;
    [client.app setFrame: NSStringFromRect(frame) ofWindow: panel];
    [client waitUntilIdle: 20.0];
    frame = NSRectFromString([[client windowNumbered: panel] objectForKey: WTPWindowFrame]);
    [client.app closeWindow: panel];
    [client waitUntilIdle: 20.0];
    PFocus(client, w);
    [client.app performMenuItem: @"View > Show View Options"];
    [client waitUntilIdle: 20.0];
    panel = PPanel(client);
    again = NSRectFromString([[client windowNumbered: panel] objectForKey: WTPWindowFrame]);
    PASS(fabs(NSMinX(again) - NSMinX(frame)) <= 2 && fabs(NSMaxY(again) - NSMaxY(frame)) <= 2 &&
         fabs(NSWidth(again) - 600) <= 2,
         "S-PREF-306 the panel opens again at its corner and width (%s -> %s)",
         WTPStr(NSStringFromRect(frame)), WTPStr(NSStringFromRect(again)))
    [client.app closeWindow: panel];
    [client waitUntilIdle: 20.0];

    /* S-VIEW-306: the Trash window is titled Trash. */
    tiles = MSPlain([client.app dockTiles]);
    for (i = 0; i < [tiles count]; i++)
      {
        NSDictionary *tile = [tiles objectAtIndex: i];

        if ([[tile objectForKey: WTPTileName] isEqual: @"Trash"] && [tile objectForKey: WTPTilePath] != nil)
          {
            NSNumber *t;

            MSOpen(client, [tile objectForKey: WTPTilePath], YES, &t);
            title = [[client windowNumbered: t] objectForKey: WTPWindowTitle];
            PASS([title isEqual: @"Trash"], "S-VIEW-306 the Trash window is titled Trash (%s)",
                 WTPStr(title))
            [client.app closeWindow: t];
            [client waitUntilIdle: 20.0];
          }
      }

    [client.app closeWindow: w];
    [client waitUntilIdle: 20.0];
    [[NSFileManager defaultManager] removeItemAtPath: root error: NULL];
  END_SET("Misc: view options panel")

  [pool release];
  return 0;
}
