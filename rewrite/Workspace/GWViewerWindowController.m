/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

#import "GWViewerWindowController.h"
#import "GWIconLayout.h"
#import "GWListLayout.h"

static NSString *const IconTypeName = @"icon";
static NSString *const ListTypeName = @"list";

@implementation GWViewerWindowController {
  GWFolderModel *_model;
  GWSelection *_selection;
  GWIconLayout *_iconLayout;
  GWListLayout *_listLayout;
  NSScrollView *_iconScroll;
  NSScrollView *_listScroll;
  NSArray *_items;
}

@synthesize path = _path;
@synthesize viewType = _viewType;
@synthesize lastActivity = _lastActivity;

- (instancetype)initWithPath:(NSString *)path frameIndex:(NSUInteger)frameIndex
{
  self = [super initWithWindow:nil];
  if (self == nil) {
    return nil;
  }
  _path = [path copy];
  _model = [GWFolderModel modelForPath:path];
  _selection = [[GWSelection alloc] init];
  _selection.observer = self;
  _items = _model.items;
  [_selection setOrderedIdentities:[_items valueForKey:@"identity"]];
  _lastActivity = [NSDate date];

  NSScreen *screen = [NSScreen mainScreen];
  CGFloat step = 24.0 * (frameIndex % 8);
  NSRect frame = NSMakeRect(40 + step, NSHeight([screen frame]) - 400 - step, 480, 340);
  NSWindow *window = [[NSWindow alloc]
      initWithContentRect:frame
                styleMask:NSTitledWindowMask | NSClosableWindowMask | NSMiniaturizableWindowMask |
                          NSResizableWindowMask
                  backing:NSBackingStoreBuffered
                    defer:NO];
  /* ARC owns the window; closing must not release it a second time. */
  [window setReleasedWhenClosed:NO];
  [window setTitle:[[NSFileManager defaultManager] displayNameAtPath:path]];
  [window setDelegate:self];
  [window setMinSize:NSMakeSize(200, 120)];
  [self setWindow:window];
  [self buildContent];
  [_model addObserver:self];
  [self reloadViews];
  return self;
}

- (void)buildContent
{
  NSView *content = [[self window] contentView];
  NSRect bounds = [content bounds];

  _iconScroll = [[NSScrollView alloc] initWithFrame:bounds];
  [_iconScroll setHasVerticalScroller:YES];
  [_iconScroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
  _iconLayout = [[GWIconLayout alloc] initWithFrame:NSMakeRect(0, 0, NSWidth(bounds), NSHeight(bounds))];
  _iconLayout.host = self;
  [_iconScroll setDocumentView:_iconLayout];

  _listScroll = [[NSScrollView alloc] initWithFrame:bounds];
  [_listScroll setHasVerticalScroller:YES];
  [_listScroll setAutoresizingMask:NSViewWidthSizable | NSViewHeightSizable];
  _listLayout = [[GWListLayout alloc] initWithFrame:bounds];
  _listLayout.host = self;
  [_listScroll setDocumentView:_listLayout];
  [_listScroll setHidden:YES];

  [content addSubview:_iconScroll];
  [content addSubview:_listScroll];
  [[self window] makeFirstResponder:_iconLayout];
}

- (void)dealloc
{
  [_model removeObserver:self];
}

#pragma mark - State

- (NSArray *)items
{
  return _items;
}

- (NSView *)layoutView
{
  return _viewType == GWViewTypeList ? (NSView *)_listLayout : (NSView *)_iconLayout;
}

- (NSScrollView *)activeScrollView
{
  return _viewType == GWViewTypeList ? _listScroll : _iconScroll;
}

- (id<GWLayoutView>)activeLayout
{
  return (id<GWLayoutView>)[self layoutView];
}

- (void)touch
{
  _lastActivity = [NSDate date];
}

- (NSArray *)selectedPaths
{
  NSMutableArray *paths = [NSMutableArray array];
  for (GWItem *item in _items) {
    if ([_selection containsIdentity:item.identity]) {
      [paths addObject:item.path];
    }
  }
  return paths;
}

- (void)reloadViews
{
  [self touch];
  [_iconLayout tileForWidth:[_iconScroll contentSize].width
              minimumHeight:[_iconScroll contentSize].height];
  [_iconLayout reloadItems];
  [_listLayout reloadItems];
}

- (void)setViewType:(GWViewType)viewType
{
  _viewType = viewType;
  [_iconScroll setHidden:viewType != GWViewTypeIcon];
  [_listScroll setHidden:viewType != GWViewTypeList];
  [self reloadViews];
  [[self window] makeFirstResponder:[self layoutView]];
}

- (NSString *)viewTypeName
{
  return _viewType == GWViewTypeList ? ListTypeName : IconTypeName;
}

- (BOOL)setViewTypeNamed:(NSString *)name
{
  if ([name isEqualToString:IconTypeName]) {
    [self setViewType:GWViewTypeIcon];
    return YES;
  }
  if ([name isEqualToString:ListTypeName]) {
    [self setViewType:GWViewTypeList];
    return YES;
  }
  return NO;
}

- (NSString *)selectItemsNamed:(NSArray *)names
{
  NSMutableArray *identities = [NSMutableArray array];
  for (NSString *name in names) {
    GWItem *found = nil;
    for (GWItem *item in _items) {
      if ([item.displayName isEqualToString:name] || [item.name isEqualToString:name]) {
        found = item;
        break;
      }
    }
    if (found == nil) {
      return name;
    }
    [identities addObject:found.identity];
  }
  [_selection setSelectedIdentities:identities];
  return nil;
}

- (void)scrollToOffset:(NSPoint)offset
{
  NSScrollView *scroll = [self activeScrollView];
  [[scroll contentView] scrollToPoint:offset];
  [scroll reflectScrolledClipView:[scroll contentView]];
}

#pragma mark - Geometry

- (NSRect)screenRectOfPart:(GWItemPart)part forItemAtIndex:(NSUInteger)index
{
  NSView *view = [self layoutView];
  NSRect local = [[self activeLayout] rectOfPart:part forItemAtIndex:index];
  return [[self window] convertRectToScreen:[view convertRect:local toView:nil]];
}

- (BOOL)itemAtIndexIsVisible:(NSUInteger)index
{
  NSView *view = [self layoutView];
  NSRect whole = [[self activeLayout] rectOfPart:GWItemPartWhole forItemAtIndex:index];
  return NSIntersectsRect(whole, [view visibleRect]);
}

#pragma mark - Model and selection observers

- (void)folderModel:(GWFolderModel *)model didChange:(GWFolderChange *)change
{
  _items = model.items;
  [_selection setOrderedIdentities:[_items valueForKey:@"identity"]];
  [self reloadViews];
}

- (void)folderModelDidVanish:(GWFolderModel *)model
{
  [[self window] close];
}

- (void)folderModel:(GWFolderModel *)model didMoveFromPath:(NSString *)oldPath
{
  _path = [model.path copy];
  [[self window] setTitle:[[NSFileManager defaultManager] displayNameAtPath:_path]];
  [self touch];
}

- (void)selectionDidChange:(GWSelection *)selection
{
  [self touch];
  [_iconLayout refreshSelection];
  [_listLayout refreshSelection];
}

#pragma mark - GWLayoutHost

- (NSArray *)layoutItems
{
  return _items;
}

- (BOOL)layoutItemIsSelected:(GWItem *)item
{
  return [_selection containsIdentity:item.identity];
}

- (void)layoutClickItem:(GWItem *)item modifiers:(NSUInteger)modifiers
{
  if (item == nil) {
    if ((modifiers & (NSCommandKeyMask | NSShiftKeyMask)) == 0) {
      [_selection clear];
    }
  } else if (modifiers & NSCommandKeyMask) {
    [_selection toggle:item.identity];
  } else if (modifiers & NSShiftKeyMask) {
    [_selection extendTo:item.identity];
  } else {
    [_selection selectOnly:item.identity];
  }
}

- (void)layoutSetSelectedItems:(NSArray *)items
{
  [_selection setSelectedIdentities:[items valueForKey:@"identity"]];
}

- (void)layoutOpenItem:(GWItem *)item
{
  if (item.kind == GWItemKindFolder) {
    [self.viewerOwner viewer:self openFolderAtPath:item.path];
  }
}

- (void)layoutCancelOperation
{
  [[GWCutSet sharedCutSet] clear];
}

#pragma mark - Commands

- (void)cut:(id)sender
{
  [[GWCutSet sharedCutSet] setPaths:[NSSet setWithArray:[self selectedPaths]]];
}

- (void)copy:(id)sender
{
  NSPasteboard *board = [NSPasteboard generalPasteboard];
  [board declareTypes:@[ NSFilenamesPboardType ] owner:nil];
  [board setPropertyList:[self selectedPaths] forType:NSFilenamesPboardType];
  [[GWCutSet sharedCutSet] clear];
}

- (void)selectAll:(id)sender
{
  [_selection selectAll];
}

- (void)viewAsIcons:(id)sender
{
  [self setViewType:GWViewTypeIcon];
}

- (void)viewAsList:(id)sender
{
  [self setViewType:GWViewTypeList];
}

- (void)closeViewerWindow:(id)sender
{
  [[self window] performClose:sender];
}

- (void)toggleViewerFullScreen:(id)sender
{
  /* Stub: the window manager request (S-VIEW-335) is not wired yet. */
}

- (void)cancelOperation:(id)sender
{
  [self layoutCancelOperation];
}

- (BOOL)validateMenuItem:(NSMenuItem *)item
{
  SEL action = [item action];
  if (action == @selector(cut:) || action == @selector(copy:)) {
    return [[self selectedPaths] count] > 0;
  }
  if (action == @selector(viewAsIcons:)) {
    [item setState:_viewType == GWViewTypeIcon ? NSOnState : NSOffState];
    return YES;
  }
  if (action == @selector(viewAsList:)) {
    [item setState:_viewType == GWViewTypeList ? NSOnState : NSOffState];
    return YES;
  }
  return YES;
}

#pragma mark - NSWindowDelegate

- (void)windowDidBecomeKey:(NSNotification *)note
{
  [self.viewerOwner viewerDidBecomeActive:self];
}

- (void)windowDidResize:(NSNotification *)note
{
  [self reloadViews];
}

- (void)windowWillClose:(NSNotification *)note
{
  [_model removeObserver:self];
  [self.viewerOwner viewerWillClose:self];
}

@end
