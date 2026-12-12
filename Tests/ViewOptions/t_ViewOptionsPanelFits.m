/*
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

/* The View Options panel is as tall as the options of the window it edits,
 * with "Always open in ... view" first, above them, and no empty band below
 * a view whose options are fewer than another's.  Needs a display. */

#import "FSNIconsView.h"
#import "FSNListView.h"
#import "FSNode.h"
#import "GWFolderViewOptions.h"
#import "GWViewOptionsPanel.h"
#import "Testing.h"
#import <AppKit/AppKit.h>

/* Stands in for a viewer: all the panel asks of one is its node view. */
@interface FakeViewer : NSObject {
  id view;
}
- (id)initWithView:(id)aview;
- (id)nodeView;
- (void)setNodeView:(id)aview;
@end

@implementation FakeViewer
- (id)initWithView:(id)aview
{
  self = [super init];
  view = [aview retain];
  return self;
}
- (void)dealloc
{
  [view release];
  [super dealloc];
}
- (id)nodeView
{
  return view;
}
- (void)setNodeView:(id)aview
{
  [view autorelease];
  view = [aview retain];
}
@end

/* The lowest edge, in the content view's flipped coordinates, of the
 * visible controls of the shown pane: where the options end. */
static CGFloat optionsBottom(NSView *content)
{
  CGFloat bottom = 0;
  NSView *pane;

  for (pane in [content subviews]) {
    NSView *control;

    if ([pane isHidden]) {
      continue;
    }
    for (control in [pane subviews]) {
      if ([control isHidden] == NO) {
        bottom = MAX(bottom, NSMinY([pane frame]) + NSMaxY([control frame]));
      }
    }
  }
  return bottom;
}

/* The checkbox that says which view the folder always opens in. */
static NSButton *alwaysOpenButton(NSView *content)
{
  NSView *sub;

  for (sub in [content subviews]) {
    if ([sub isKindOfClass:[NSButton class]] && [[(NSButton *)sub title] hasPrefix:@"Always"]) {
      return (NSButton *)sub;
    }
  }
  return nil;
}

int main(void)
{
  NSAutoreleasePool *pool = [NSAutoreleasePool new];
  NSString *dir;
  GWViewOptionsPanel *options;
  FSNListView *list;
  FSNIconsView *icons;
  FakeViewer *listViewer;
  FakeViewer *iconsViewer;
  NSView *content;
  CGFloat listHeight;
  CGFloat iconsHeight;
  CGFloat bottomMargin;

  if (getenv("DISPLAY") == NULL) {
    printf("no DISPLAY, skipping\n");
    [pool release];
    return 0;
  }
  [NSApplication sharedApplication];

  dir = [NSTemporaryDirectory()
      stringByAppendingPathComponent:[NSString stringWithFormat:@"t_ViewOptionsPanelFits_%d",
                                                                (int)getpid()]];
  [[NSFileManager defaultManager] createDirectoryAtPath:dir
                            withIntermediateDirectories:YES
                                             attributes:nil
                                                  error:NULL];

  list = [[[FSNListView alloc] initWithFrame:NSMakeRect(0, 0, 600, 300)
                             dataSourceClass:[FSNListViewDataSource class]] autorelease];
  [list showContentsOfNode:[FSNode nodeWithPath:dir]];
  icons = [[[FSNIconsView alloc] init] autorelease];
  [icons setFrame:NSMakeRect(0, 0, 600, 300)];
  [icons showContentsOfNode:[FSNode nodeWithPath:dir]];
  listViewer = [[[FakeViewer alloc] initWithView:list] autorelease];
  iconsViewer = [[[FakeViewer alloc] initWithView:icons] autorelease];

  options = [GWViewOptionsPanel sharedPanel];
  [options showForViewer:listViewer];
  content = [[options panel] contentView];
  listHeight = NSHeight([content frame]);
  bottomMargin = listHeight - optionsBottom(content);

  [options showForViewer:iconsViewer];
  content = [[options panel] contentView];
  iconsHeight = NSHeight([content frame]);

  PASS(NSMinY([alwaysOpenButton(content) frame]) < 30,
       "Always open in icon view comes first, at the top");
  PASS(fabs((iconsHeight - optionsBottom(content)) - bottomMargin) < 1,
       "the icon options end as near the bottom edge as the list options do (%.0f, %.0f)",
       iconsHeight - optionsBottom(content), bottomMargin);

  [options showForViewer:listViewer];
  PASS(fabs(NSHeight([[[options panel] contentView] frame]) - listHeight) < 1,
       "back on the list the panel is as tall as before");

  /* The window turns to another view, or another folder, and says so. */
  [listViewer setNodeView:icons];
  [[NSNotificationCenter defaultCenter]
      postNotificationName:GWViewerDidShowFolderOptionsNotification
                    object:listViewer];
  PASS(
      [[alwaysOpenButton([[options panel] contentView]) title] isEqual:@"Always open in icon view"],
      "the panel follows its window to the icon view");
  PASS(fabs(NSHeight([[[options panel] contentView] frame]) - iconsHeight) < 1,
       "and is as tall as the icon options");

  [[NSFileManager defaultManager] removeItemAtPath:dir error:NULL];
  [pool release];
  return 0;
}
