/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* t_ColumnDrop.m - files dragged with the pointer from the desktop into a
 * column view: onto a folder row they go into that folder, onto the empty
 * part of a column into the folder the column lists, and the empty columns
 * past the last take nothing.  Measured on the old application.  Cards:
 * S-CORE-090, S-VIEW-201. */

#import "ViewersCommon.h"
#import "../DragSupport.h"

static WTPClient *client;

static NSNumber *Desktop(void)
{
  NSArray *all = WTPPlain([client.app windows]);
  NSUInteger i;

  for (i = 0; i < [all count]; i++)
    {
      NSDictionary *o = [all objectAtIndex: i];

      if ([[o objectForKey: WTPWindowKind] isEqual: WTPKindDesktop])
        {
          return [o objectForKey: WTPWindowNumber];
        }
    }
  return nil;
}

static NSString *DesktopFile(void)
{
  return [[NSHomeDirectory() stringByAppendingPathComponent: @"Desktop"]
           stringByAppendingPathComponent: @"cdrop.txt"];
}

/* Puts the file back on the desktop, wherever a drop left it, and waits
 * until the desktop shows it. */
static BOOL Reset(NSString *root)
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSArray *places = [NSArray arrayWithObjects: @"to", @"to/inbox", @"to/sub2", nil];
  NSUInteger i;

  for (i = 0; i < [places count]; i++)
    {
      [fm removeItemAtPath: [[root stringByAppendingPathComponent: [places objectAtIndex: i]]
                             stringByAppendingPathComponent: @"cdrop.txt"]
                     error: NULL];
    }
  if (!VExists(DesktopFile()))
    {
      VTouch([DesktopFile() stringByDeletingLastPathComponent], @"cdrop.txt");
    }
  return VPOLL(8.0, !NSIsEmptyRect(DGItemRect(client, Desktop(), @"cdrop.txt", WTPItemIconFrame)));
}

/* Drags the desktop file to point and answers where it went: a path
 * relative to root, "Desktop" or "?". */
static NSString *DropAt(NSString *root, NSPoint point)
{
  NSArray *places = [NSArray arrayWithObjects: @"to/inbox", @"to/sub2", @"to", nil];
  NSUInteger i;

  DGDrag(DGItemPoint(client, Desktop(), @"cdrop.txt"), point, @"");
  [client waitUntilIdle: 20.0];
  for (i = 0; i < 40; i++)
    {
      NSUInteger j;

      for (j = 0; j < [places count]; j++)
        {
          NSString *place = [places objectAtIndex: j];

          if (VExists([[root stringByAppendingPathComponent: place]
                        stringByAppendingPathComponent: @"cdrop.txt"]))
            {
              return place;
            }
        }
      [NSThread sleepForTimeInterval: 0.2];
    }
  return VExists(DesktopFile()) ? @"Desktop" : @"?";
}

/* A fresh window on folder in the column view, with names selected; the
 * one before is closed.  A drop can leave a window elsewhere: hovering a
 * folder springs it open. */
static NSNumber *Fresh(NSNumber *before, NSString *folder, NSArray *names)
{
  NSNumber *w;

  VClose(client, before);
  /* The window leaves the desktop's top right corner free, where the
   * file's icon sits. */
  w = VOpen(client, folder, YES);
  [client.app setViewType: WTPViewTypeColumn ofWindow: w];
  [client.app setFrame: @"{{0, 64}, {690, 420}}" ofWindow: w];
  [client waitUntilIdle: 20.0];
  if ([names count] > 0)
    {
      [client.app selectItems: names inWindow: w];
      [client waitUntilIdle: 20.0];
    }
  [NSThread sleepForTimeInterval: 0.6];
  return w;
}

static NSRect Column(NSNumber *w, NSUInteger i)
{
  NSArray *columns = WTPPlain([client.app columnsInWindow: w]);

  if (i >= [columns count])
    {
      return NSZeroRect;
    }
  return NSRectFromString([[columns objectAtIndex: i] objectForKey: WTPColumnFrame]);
}

/* The middle of a column's first row, which shows its first item. */
static NSPoint FirstRow(NSRect column)
{
  return NSMakePoint(NSMinX(column) + 50, NSMaxY(column) - 10);
}

/* A point of a column below its rows. */
static NSPoint Below(NSRect column)
{
  return NSMakePoint(NSMinX(column) + 60, NSMinY(column) + 40);
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];

  START_SET("Viewers: drops into a column view")
    NSString *root, *to, *where;
    NSNumber *w;
    NSRect first;

    client = [WTPClient connectWithTimeout: 3.0];
    if (client == nil)
      {
        SKIP("no application answers on WorkspaceTestProtocol (start it with -d)")
      }
    DGXdo(@"keyup Escape mouseup 1");
    [client waitUntilIdle: 20.0];
    /* Beside the desktop folder, on its volume, so the drops move the file
     * rather than copy it. */
    root = [NSHomeDirectory() stringByAppendingPathComponent: @"wtp-coldrop"];
    VRemove(root);
    VMkdir(root, @".");
    to = VMkdir(root, @"to");
    VMkdir(to, @"inbox");
    VMkdir(to, @"sub2/deep");
    VTouch(to, @"zz.txt");
    w = Fresh(nil, to, nil);
    if (!Reset(root))
      {
        SKIP("the desktop does not show a file put on it")
      }
    first = Column(w, 0);

    where = DropAt(root, NSMakePoint(NSMaxX(first) + 60, NSMidY(first)));
    PASS([where isEqual: @"Desktop"],
         "S-CORE-090 the empty column past the last takes nothing (%s)", WTPStr(where))

    Reset(root);
    w = Fresh(w, to, nil);
    where = DropAt(root, FirstRow(first));
    PASS([where isEqual: @"to/inbox"],
         "S-CORE-090 a file dropped on a folder row of a column goes into that folder (%s)",
         WTPStr(where))

    Reset(root);
    w = Fresh(w, to, nil);
    where = DropAt(root, Below(first));
    PASS([where isEqual: @"to"],
         "S-CORE-090 a file dropped below the rows of a column goes into the folder it "
         "lists (%s)", WTPStr(where))

    /* With a folder selected its column shows; the first column still
     * takes drops onto its folders, the folder's column into the folder. */
    Reset(root);
    w = Fresh(w, to, [NSArray arrayWithObject: @"sub2"]);
    where = DropAt(root, FirstRow(Column(w, 0)));
    PASS([where isEqual: @"to/inbox"],
         "S-CORE-090 with a folder selected a drop on another folder's row goes into that "
         "folder (%s)", WTPStr(where))

    Reset(root);
    w = Fresh(w, to, [NSArray arrayWithObject: @"sub2"]);
    where = DropAt(root, Below(Column(w, 1)));
    PASS([where isEqual: @"to/sub2"],
         "S-CORE-090 a drop below the rows of the selected folder's column goes into that "
         "folder (%s)", WTPStr(where))

    Reset(root);
    [[NSFileManager defaultManager] removeItemAtPath: DesktopFile() error: NULL];
    VCloseAllUnder(client, root);
    VRemove(root);
  END_SET("Viewers: drops into a column view")

  [pool release];
  return 0;
}
