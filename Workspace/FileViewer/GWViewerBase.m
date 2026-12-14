/* GWViewerBase.m
 *
 * Shared implementation for the browsing (GWViewer) and spatial
 * (GWSpatialViewer) viewer kinds.  See GWViewerBase.h.
 *
 * Copyright (C) 2004-2026 Free Software Foundation, Inc.
 *
 * This file is part of the GNUstep Workspace application
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 */

#import <AppKit/AppKit.h>
#import "GWViewerBase.h"
#import "GWFolderTitle.h"
#import "GWViewer.h"
#import "GWViewerWindow.h"
#import "GWViewersManager.h"
#import "GWViewerBrowserPreview.h"
#import "Workspace.h"
#import "GWDesktopManager.h"
#import "FSNodeRep.h"
#import "FSNFunctions.h"
#import "FSNIconsView.h"
#import "FSNListView.h"
#import "DSStoreInfo.h"
#import "GWFolderViewOptions.h"
#import "GWViewSettingsManager.h"
#import "GWNavigationHistory.h"
#import "GWStatusBarText.h"
#import "GWAlignLogically.h"
#import "GWFunctions.h"
#import "NetworkFSNode.h"
#import "NetworkServiceManager.h"
#import "GWViewerChrome.h"
#import "X11AppSupport.h"
#include <GNUstepGUI/GSDisplayServer.h>

/* The decoration extents of the last window the WM framed in time: they
   only change with the theme, so they stand in when the WM is slow. */
static unsigned long lastExtents[4];
static BOOL hasLastExtents = NO;

@implementation GWViewerBase

- (void)dealloc
{
  RELEASE (pendingScrollPosition);
  RELEASE (appliedViewState);
  RELEASE (navigationHistory);
  [super dealloc];
}

/* Abstract hooks implemented by the concrete viewer classes (GWViewer and
 * GWSpatialViewer).  GWViewerBase is never instantiated directly, so these
 * raise if a subclass forgets to implement one. */
- (void)updateDefaults
{
  [NSException raise: NSInternalInconsistencyException
              format: @"%s not implemented by %@", __PRETTY_FUNCTION__, [self class]];
}

- (void)applyFolderViewOptions:(DSStoreInfo *)info includingScrollPosition:(BOOL)scroll
{
  if ([nodeView isKindOfClass: [FSNIconsView class]])
    {
      [GWFolderViewOptions applyIconViewOptionsOf: info
                                      toIconsView: nodeView
                          includingScrollPosition: scroll];
      if (scroll && [info hasScrollPosition])
        ASSIGN (pendingScrollPosition, [NSValue valueWithPoint: [info scrollPosition]]);
    }
  else if ([nodeView isKindOfClass: [FSNListView class]])
    {
      [GWFolderViewOptions applyListViewOptionsOf: info
                                     toDataSource: [nodeView dataSource]];
      if (scroll && [info hasListScrollPosition])
        {
          [GWFolderViewOptions applyListScrollPositionOf: info toListView: nodeView];
          ASSIGN (pendingScrollPosition, [NSValue valueWithPoint: [info listScrollPosition]]);
        }
    }
  ASSIGN (appliedViewState, [self currentViewState]);
  [[NSNotificationCenter defaultCenter]
    postNotificationName: GWViewerDidShowFolderOptionsNotification object: self];
}

- (NSString *)statusBarText
{
  FSNode *shownNode = [nodeView shownNode];
  NSUInteger selected = 0;

  for (FSNode *node in [nodeView selectedNodes]) {
    /* The column view gives the folder itself when nothing in it is chosen. */
    if ([node isEqual: shownNode] == NO) {
      selected++;
    }
  }
  return GWStatusBarText([[nodeView reps] count], selected, [self statusBarRoomLeft]);
}

- (NSString *)statusBarRoomLeft
{
  NSNumber *room = [[[NSFileManager defaultManager]
    fileSystemAttributesAtPath: [[nodeView shownNode] path]] objectForKey: NSFileSystemFreeSize];

  return room ? FSNFinderSizeDescription([room unsignedLongLongValue], nil) : nil;
}

- (NSDictionary *)currentViewState
{
  if ([nodeView isKindOfClass: [FSNIconsView class]])
    return [GWFolderViewOptions iconViewStateOf: nodeView];
  if ([nodeView isKindOfClass: [FSNListView class]])
    return [GWFolderViewOptions listViewStateOf: [nodeView dataSource]];
  return nil;
}

- (void)takeWindowChromeInto:(DSStoreInfo *)info
{
}

- (BOOL)isMenuTarget
{
  return [gworkspace menuTargetWindow] == vwrwin;
}

- (BOOL)isSpatial
{
  [self subclassResponsibility: _cmd];
  return NO;
}

- (FSNode *)baseNode
{
  return baseNode;
}

- (void)networkServicesDidChange:(NSNotification *)notification
{
  /* Refresh the network node's subnodes and reload the view */
  if ([baseNode isKindOfClass:[NetworkFSNode class]]) {
    [self reloadNodeContents];
  }
}

- (GWViewerWindow *)win
{
  return vwrwin;
}

- (void)setExtendedShownType:(id)sender
{
  [(id <FSNodeRepContainer>)nodeView setExtendedShowType: [sender title]];
  [self scrollToBeginning];
  [nodeView updateNodeInfo: YES];
}

- (void)selectAllInViewer
{
  [nodeView selectAll];
}

- (int)vtype
{
  return [self isSpatial] ? SPATIAL : BROWSING;
}

- (BOOL)isSearching
{
  return NO;
}

- (BOOL)validateItem:(id)menuItem
{
  SEL action = [menuItem action];

  // Always enable view type/behaviour items regardless of key window
  if (sel_isEqual(action, @selector(setViewerType:)))
    {
      GWViewType vtype = [self viewType];
      [menuItem setState: ([menuItem tag] == vtype) ? NSOnState : NSOffState];
      return [self showsViewType: [menuItem tag]];
    }
  if (sel_isEqual(action, @selector(setViewerBehaviour:)))
    {
      int vt = [self vtype];
      [menuItem setState: ([menuItem tag] == vt) ? NSOnState : NSOffState];
      return YES;
    }

  if ([self isMenuTarget]) {
    SEL action = [menuItem action];
    NSString *itemTitle = [menuItem title];
    NSString *menuTitle = [[menuItem menu] title];

    if ([menuTitle isEqual: NSLocalizedString(@"Icon Size", @"")]) {
      return [nodeView respondsToSelector: @selector(setIconSize:)];
    } else if ([menuTitle isEqual: NSLocalizedString(@"Icon Position", @"")]) {
      return [nodeView respondsToSelector: @selector(setIconPosition:)];
    } else if ([menuTitle isEqual: NSLocalizedString(@"Label Size", @"")]) {
      return [nodeView respondsToSelector: @selector(setLabelTextSize:)];
    } else if ([itemTitle isEqual: NSLocalizedString(@"Label Color...", @"")]) {
      return [nodeView respondsToSelector: @selector(setTextColor:)];
    } else if ([itemTitle isEqual: NSLocalizedString(@"Background Color...", @"")]) {
      return [nodeView respondsToSelector: @selector(setBackgroundColor:)];

    } else if (sel_isEqual(action, @selector(duplicateFiles:))
                    || sel_isEqual(action, @selector(makeAliasFiles:))
                    || sel_isEqual(action, @selector(recycleFiles:))
                        || sel_isEqual(action, @selector(deleteFiles:))) {
      /* With no result selected, the selection is the folder searched in,
       * which is not shown and so not what these act on. */
      if ([self isSearching] && [lastSelection count] == 1 &&
          [[lastSelection objectAtIndex:0] isEqual:[nodeView shownNode]]) {
        return NO;
      }
      if (lastSelection && [lastSelection count]
              && ([lastSelection isEqual: baseNodeArray] == NO)) {
        return ([[baseNode path] isEqual: [gworkspace trashPath]] == NO);
      }

      return NO;
    } else if (sel_isEqual(action, @selector(openSelection:))) {
      if ([[baseNode path] isEqual: [gworkspace trashPath]] == NO) {
        if (lastSelection && [lastSelection count]
                && ([lastSelection isEqual: baseNodeArray] == NO)) {
          return YES;
        }
        return NO;
      }

      return NO;

    } else if (sel_isEqual(action, @selector(openSelectionAsFolder:))) {
      if (lastSelection && ([lastSelection count] == 1)) {  
        return [[lastSelection objectAtIndex: 0] isDirectory];
      }

      return NO;

    } else if (sel_isEqual(action, @selector(openWith:))) {
      BOOL canopen = YES;
      int i;

      if (lastSelection && [lastSelection count]
            && ([lastSelection isEqual: baseNodeArray] == NO)) {
        for (i = 0; i < [lastSelection count]; i++) {
          FSNode *node = [lastSelection objectAtIndex: i];

          if (([node isPlain] == NO) 
                && (([node isPackage] == NO) || [node isApplication])) {
            canopen = NO;
            break;
          }
        }
      } else {
        canopen = NO;
      }

      return canopen;

    } else if (sel_isEqual(action, @selector(newFolder:))
                                  || sel_isEqual(action, @selector(newFile:))) {
      /* Search results are no folder to make anything in. */
      if ([self isSearching]) {
        return NO;
      }
      if ([[baseNode path] isEqual: [gworkspace trashPath]] == NO) {
        return [[nodeView shownNode] isWritableWithAuthorization];
      }

      return NO;

    } else if (sel_isEqual(action, @selector(setLabelForNodes:))) {
      // Label menu items are enabled when there's a valid selection
      if (lastSelection && [lastSelection count]
            && ([lastSelection isEqual: baseNodeArray] == NO)) {
        return YES;
      }
      return NO;
    }

    return YES;
  } else {
    SEL action = [menuItem action];
    if (sel_isEqual(action, @selector(makeKeyAndOrderFront:))) {
      return YES;
    }
  }
  
  return NO;
}


- (void)forgetChosenViewType
{
  viewTypeChosenByUser = NO;
}

/* Finder's windows without a toolbar are its spatial ones [decision A].
 * Every bwsp we write records the kind: left out, the write adds Finder's
 * default ShowToolbar=YES and a spatial window would come back browsing. */
- (void)takeWindowKindInto:(DSStoreInfo *)info
{
  [GWFolderViewOptions takeWindowKindOfSpatial: [self isSpatial] into: info];
}

- (DSStoreInfo *)saveFolderSettingsWithPrefs:(NSDictionary *)prefs
{
  GWViewSettingsManager *sm =
    [GWViewSettingsManager managerForDirectoryPath: [baseNode path]];
  /* Read first, so the write keeps icon positions persisted since the
   * window opened and every record Finder wrote. */
  DSStoreInfo *info = [sm readSettings];
  NSMutableDictionary *folderPrefs =
    [NSMutableDictionary dictionaryWithDictionary: [GWFolderViewOptions folderPrefsFromViewerPrefs: prefs]];

  if (viewTypeChosenByUser == NO && [info hasViewStyle] == NO)
    {
      /* Without a per-folder view Finder uses its last used one [O:E5];
       * storing ours for every folder opened would pin them all. */
      [folderPrefs removeObjectForKey: @"viewtype"];
    }
  [info takeValuesFromViewerPrefs: folderPrefs];

  /* The node view of a browsing window may show another folder by now;
   * its options are not this folder's. */
  if ([[[nodeView shownNode] path] isEqual: [baseNode path]])
    {
      /* Options the user did not touch stay as stored: taking them all
       * would create an icvp or lsvp for every folder opened, and turn
       * values from records Finder ignores into ones it reads. */
      BOOL changed = ![[self currentViewState] isEqual: appliedViewState];

      if (changed && [nodeView isKindOfClass: [FSNIconsView class]])
        {
          [GWFolderViewOptions takeIconViewOptionsOf: nodeView into: info];
        }
      else if (changed && [nodeView isKindOfClass: [FSNListView class]])
        {
          [GWFolderViewOptions takeListViewOptionsOf: [nodeView dataSource] into: info];
          [GWFolderViewOptions takeListScrollPositionOf: nodeView into: info];
        }

      /* The live layout, not whatever a stale .DS_Store (possibly with
       * foreign colliding positions) had. */
      if ([nodeView respondsToSelector: @selector(liveIconPositions)])
        {
          NSDictionary *live = [nodeView liveIconPositions];

          if ([live count] > 0)
            [info setLiveIconPositions: live];
        }
    }
  [self takeWindowChromeInto: info];
  [self takeWindowKindInto: info];

  [sm writeSettings: info];
  return info;
}

- (void)listViewOptionsDidChange:(NSNotification *)notification
{
  GWViewSettingsManager *sm;
  DSStoreInfo *info;

  if ([notification object] != nodeView || [nodeView shownNode] == nil)
    return;

  sm = [GWViewSettingsManager managerForDirectoryPath: [[nodeView shownNode] path]];
  info = [sm readSettings];
  [GWFolderViewOptions takeListViewOptionsOf: [nodeView dataSource] into: info];
  [GWFolderViewOptions takeListScrollPositionOf: nodeView into: info];
  [sm writeSettings: info];
}

- (void)listViewDidReloadData
{
}

- (BOOL)showsViewType:(GWViewType)type
{
  return ([self GWViewTypeName: type] != nil);
}

- (void)updatePreviewPaneForCurrentType
{
  [NSException raise: NSInternalInconsistencyException
              format: @"%s not implemented by %@", __PRETTY_FUNCTION__, [self class]];
}

- (void)reloadFromNode:(FSNode *)anode
{
  [NSException raise: NSInternalInconsistencyException
              format: @"%s not implemented by %@", __PRETTY_FUNCTION__, [self class]];
}

- (void)deactivate
{
  [vwrwin close];
}

- (void)deleteFiles
{
  NSArray *selection = [nodeView selectedNodes];

  if (selection && [selection count]) {
    if ([nodeView isSingleNode]) {
      [gworkspace deleteFiles];
    } else if ([selection isEqual: baseNodeArray] == NO) {
      [gworkspace deleteFiles];
    }
  }
}

- (void)duplicateFiles
{
  if ([[baseNode path] isEqual: [gworkspace trashPath]] == NO) {
    NSArray *selection = [nodeView selectedNodes];

    if (selection && [selection count]) {
      if ([nodeView isSingleNode]) {
        [gworkspace duplicateFiles];
      } else if ([selection isEqual: baseNodeArray] == NO) {
        [gworkspace duplicateFiles];
      }
    }
  } else {
    NSRunAlertPanel(nil, 
                  NSLocalizedString(@"You can't duplicate files in the Recycler!", @""),
					        NSLocalizedString(@"OK", @""), 
                  nil, 
                  nil);  
  }
}

- (void)makeAliasFiles
{
  if ([[baseNode path] isEqual: [gworkspace trashPath]] == NO) {
    NSArray *selection = [nodeView selectedNodes];

    if (selection && [selection count]) {
      if ([nodeView isSingleNode]) {
        [gworkspace makeAliasFiles:nil];
      } else if ([selection isEqual: baseNodeArray] == NO) {
        [gworkspace makeAliasFiles:nil];
      }
    }
  } else {
    NSRunAlertPanel(nil,
                  NSLocalizedString(@"You can't create aliases in the Recycler!", @""),
					        NSLocalizedString(@"OK", @""), 
                  nil, 
                  nil);  
  }
}

- (void)emptyTrash
{
  [gworkspace emptyTrash: nil];
}

- (void)goBackwardInHistory
{
  [manager goBackwardInHistoryOfViewer: self];
}

- (void)goForwardInHistory
{
  [manager goForwardInHistoryOfViewer: self];
}

- (void)hiddenFilesChanged:(NSArray *)paths
{
  [self reloadFromNode: baseNode];
}

- (void)hideDotsFileChanged:(BOOL)hide
{
  [self reloadFromNode: baseNode];
}

- (GWNavigationHistory *)navigationHistory
{
  if (navigationHistory == nil) {
    navigationHistory = [GWNavigationHistory new];
  }
  return navigationHistory;
}

- (NSMutableArray *)history
{
  return [[self navigationHistory] items];
}

- (int)historyPosition
{
  return (int)[[self navigationHistory] position];
}

- (BOOL)invalidated
{
  return invalidated;
}

- (BOOL)isInspectorShown
{
  return showInspector;
}

- (NSArray *)lastSelection
{
  return lastSelection;
}

- (void)newFile
{
  if ([[baseNode path] isEqual: [gworkspace trashPath]] == NO) {
    [gworkspace newObjectAtPath: [[nodeView shownNode] path] 
                    isDirectory: NO];
  } else {
    NSRunAlertPanel(nil, 
                  NSLocalizedString(@"You can't create a new file in the Recycler!", @""),
					        NSLocalizedString(@"OK", @""), 
                  nil, 
                  nil);  
  }
}

- (void)newFolder
{
  if ([[baseNode path] isEqual: [gworkspace trashPath]] == NO) {
    [gworkspace newObjectAtPath: [[nodeView shownNode] path] 
                    isDirectory: YES];
  } else {
    NSRunAlertPanel(nil, 
                  NSLocalizedString(@"You can't create a new folder in the Recycler!", @""),
					        NSLocalizedString(@"OK", @""), 
                  nil, 
                  nil);  
  }
}

- (void)nodeContentsWillChange:(NSDictionary *)info
{
  [nodeView nodeContentsWillChange: info];
}

- (id)nodeView
{
  return nodeView;
}

- (FSNode *)shownNode
{
  return [nodeView shownNode];
}

/* A view that shows one folder at a time (icons, list) moves away from
 * baseNode when the user opens a subfolder in place, so baseNode is only
 * where the window started.  Everything the user reads as "this window's
 * folder" - title, Enclosing Folder - has to follow what is shown instead. */
- (FSNode *)shownFolderNode
{
  if ([nodeView isSingleNode])
    {
      return [nodeView shownNode];
    }

  return baseNode;
}

/* Computed from the path: -[FSNode parent] is only set for nodes that were
 * created from their parent, which a folder opened by path is not. */
- (FSNode *)enclosingFolderNode
{
  NSString *path = [[self shownFolderNode] path];
  NSString *parentPath = [path stringByDeletingLastPathComponent];

  if (path == nil || [parentPath isEqual: path])
    {
      return nil;
    }

  return [FSNode nodeWithPath: parentPath];
}

/* What a spatial window does: each folder has a window of its own. */
- (void)openEnclosingFolderClosingViewer:(BOOL)close
{
  FSNode *parentNode = [self enclosingFolderNode];
  FSNode *dskNode = [[[Workspace gworkspace] desktopManager] desktopNode];

  if (parentNode == nil
      || (dskNode && [[parentNode path] isEqual: [dskNode path]]))
    {
      return;
    }

  [manager viewerOfType: SPATIAL
               showType: nil
                forNode: parentNode
          showSelection: NO
         closeOldViewer: close ? self : nil
               forceNew: NO];
}

- (NSString *)titleForNode:(FSNode *)node
{
  return GWFolderTitle(node, [gworkspace trashPath]);
}

- (void)setWindowTitleForNode:(FSNode *)node
{
  [vwrwin setTitle: [self titleForNode: node]];
}

/* What both kinds of viewer start from: the folder shown, a virtual one
 * (the Network folder) as it is, any other one fresh from its path. */
- (void)takeBaseNode:(FSNode *)node
{
  if ([node isKindOfClass: NSClassFromString(@"NetworkFSNode")]) {
    ASSIGN (baseNode, node);
  } else {
    ASSIGN (baseNode, [FSNode nodeWithPath: [node path]]);
  }
  ASSIGN (baseNodeArray, [NSArray arrayWithObject: baseNode]);
  fsnodeRep = [FSNodeRep sharedInstance];
  lastSelection = nil;
  watchedNodes = [NSMutableArray new];
  manager = [GWViewersManager viewersManager];
  gworkspace = [Workspace gworkspace];
  nc = [NSNotificationCenter defaultCenter];
}

- (void)observeViewerNotifications
{
  [nc addObserver: self
         selector: @selector(columnsWidthChanged:)
             name: @"GWBrowserColumnWidthChangedNotification"
           object: nil];

  [nc addObserver: self
         selector: @selector(windowChromeDidChange:)
             name: GWViewerChromeDidChangeNotification
           object: nil];

  [nc addObserver: self
         selector: @selector(listViewOptionsDidChange:)
             name: FSNListViewOptionsDidChangeNotification
           object: nil];

  /* Whenever the window shows the Network folder, its items follow the
   * services found. */
  [nc addObserver: self
         selector: @selector(networkServicesDidChange:)
             name: NetworkServicesDidChangeNotification
           object: nil];
}

/* Watches the folders from the window's own folder down to the one
 * components ends in, and stops watching those no longer on that path. */
- (void)watchComponents:(NSArray *)components
{
  NSUInteger count = [components count];
  NSUInteger pos = 0;
  NSUInteger i;

  if ([components isEqual: watchedNodes]) {
    return;
  }

  for (i = 0; i < [watchedNodes count]; i++) {
    FSNode *nd = [watchedNodes objectAtIndex: i];

    if ((i < count) && [nd isEqual: [components objectAtIndex: i]]) {
      pos = i + 1;
    } else {
      [gworkspace removeWatcherForPath: [nd path]];
    }
  }

  for (i = pos; i < count; i++) {
    [gworkspace addWatcherForPath: [[components objectAtIndex: i] path]];
  }

  [watchedNodes removeAllObjects];
  [watchedNodes addObjectsFromArray: components];
}

/* The keys that open things alike in the icon and list views of every
 * viewer; YES when the event was one of them. */
- (BOOL)performOpeningKey:(NSEvent *)theEvent hasSelection:(BOOL)hasSelection
{
  NSUInteger flags = [theEvent modifierFlags];
  NSString *characters = [theEvent characters];
  unichar character = ([characters length] > 0) ? [characters characterAtIndex: 0] : 0;
  BOOL command = (flags & NSCommandKeyMask) != 0;
  BOOL shift = (flags & NSShiftKeyMask) != 0;

  if ((character == NSDownArrowFunctionKey) && command) {
    if (shift) {
      [self openSelectionAsFolder];
    } else {
      [self openSelectionInNewViewer: NO];
    }
    return YES;
  }

  if ((character == NSUpArrowFunctionKey) && command) {
    [self openEnclosingFolderClosingViewer: shift];
    return YES;
  }

  if ((character == '\r') && shift && hasSelection) {
    [self openSelectionAsFolder];
    return YES;
  }

  return NO;
}

- (void)openSelectionAsFolder
{
  if ([[baseNode path] isEqual: [gworkspace trashPath]] == NO) {
    [manager openAsFolderSelectionInViewer: self];
  } else {
    NSRunAlertPanel(nil, 
                  NSLocalizedString(@"You can't do this in the Recycler!", @""),
					        NSLocalizedString(@"OK", @""), 
                  nil, 
                  nil);  
  }
}

- (void)openSelectionWith
{
  if ([[baseNode path] isEqual: [gworkspace trashPath]] == NO) {
    [manager openWithSelectionInViewer: self];
  } else {
    NSRunAlertPanel(nil, 
                  NSLocalizedString(@"You can't do this in the Recycler!", @""),
					        NSLocalizedString(@"OK", @""), 
                  nil, 
                  nil);  
  }
}

- (void)recycleFiles
{
  if ([[baseNode path] isEqual: [gworkspace trashPath]] == NO) {
    NSArray *selection = [nodeView selectedNodes];

    if (selection && [selection count]) {
      if ([nodeView isSingleNode]) {
        [gworkspace moveToTrash];
      } else if ([selection isEqual: baseNodeArray] == NO) {
        [gworkspace moveToTrash];
      }
    }
  }
}

- (void)reloadNodeContents
{
  [nodeView reloadContents];
}

- (void)scrollToBeginning
{
  if ([nodeView isSingleNode]) {
    [nodeView scrollSelectionToVisible];
  }
  if (pendingScrollPosition && [nodeView respondsToSelector: @selector(setScrollPosition:)])
    {
      [nodeView setScrollPosition: [pendingScrollPosition pointValue]];
    }
  DESTROY (pendingScrollPosition);
}

- (void)setHistoryPosition:(int)pos
{
  [[self navigationHistory] setPosition: pos];
  /* Back and Forward follow at once, not at the window's next event. */
  [[vwrwin toolbar] validateVisibleItems];
}

- (void)setInspectorShown:(BOOL)shown
{
  if (showInspector != shown)
    {
      showInspector = shown;
      [self updatePreviewPaneForCurrentType];
      [vwrwin display];
      [self updateDefaults];
    }
}

- (void)setOpened:(BOOL)opened 
        repOfNode:(FSNode *)anode
{
  id rep = [nodeView repOfSubnode: anode];

  if (rep) {
    [rep setOpened: opened];
    
    if ([nodeView isSingleNode]) { 
      [rep select];
    }
  }
}

- (void)showAttributesInspector:(id)sender
{
  [gworkspace showAttributesInspector: sender];
}

- (void)toggleToolbarShown:(id)sender
{
  [manager replaceViewer: self
          withViewerType: ([self isSpatial] ? BROWSING : SPATIAL)];
}

- (void)ejectSelectedVolumes
{
  [gworkspace ejectVolumesAmongNodes: lastSelection];
}

- (void)toggleInspector:(id)sender
{
  [self setInspectorShown: !showInspector];
}

- (void)updateWindowTitle
{
  [self setWindowTitleForNode:[self shownFolderNode]];
}

- (NSArray *)watchedNodes
{
  return watchedNodes;
}

- (BOOL)windowShouldClose:(id)sender
{
	return YES;
}

- (void)prepareToCloseWindow
{
}

- (void)windowWillClose:(NSNotification *)aNotification
{
  /* Resolve the folder's current icon position and tell the WindowManager
   * to shrink the window into it as it closes, or fade when the folder is
   * no longer visible.  A window whose folder went away (deleted, hidden,
   * unmounted) closes the same way, only without its icon to shrink to. */
  [manager prepareCloseAnimationForViewer: self];
  if (invalidated == NO) {
    /* Before closing is set: what the subclass winds down may still
     * change the selection. */
    [self prepareToCloseWindow];
    closing = YES;
    [self updateDefaults];
    [vwrwin setDelegate: nil];
    [manager viewerWillClose: self];
  }
}

- (void)windowWillMiniaturize:(NSNotification *)aNotification
{
  NSImage *image = [fsnodeRep iconOfSize: 48 forNode: baseNode];

  [vwrwin setMiniwindowImage: image];
  [vwrwin setMiniwindowTitle: [baseNode name]];
}

- (NSArray *)storedSelection
{
  NSFileManager *fm = [NSFileManager defaultManager];
  NSMutableArray *selection = [NSMutableArray array];

  for (NSString *path in [viewerPrefs objectForKey: @"lastselection"]) {
    if ([fm fileExistsAtPath: path]) {
      [selection addObject: path];
    }
  }
  return selection;
}

- (void)setPendingRestoreFrame:(NSRect)content
{
  pendingRestoreFrame = content;
  hasPendingRestoreFrame = YES;
  [vwrwin setFrame: frameRectForScreenContentRect(vwrwin, content) display: NO];
}

/* The X window of the viewer window; 0 before it exists and on Windows. */
- (GWNativeWindowID)nativeWindowID
{
#ifndef _WIN32
  GSDisplayServer *gsrv = GSServerForWindow(vwrwin);

  if (gsrv == nil) {
    gsrv = GSCurrentServer();
  }
  if (gsrv != nil) {
    return (GWNativeWindowID)(uintptr_t)[gsrv windowDevice: [vwrwin windowNumber]];
  }
#endif
  return 0;
}

/* Viewers persist the window's CONTENT rect, not the full frame: .DS_Store
 * fwi0/bwsp stores the content area (excluding title bar/border), per
 * the MozillaWiki DS_Store format notes and Finder behavior.  Storing
 * stringWithSavedFrame (the full frame) would make restore add the
 * decoration height again, so the window would grow and drift upward on
 * every open/close cycle.  We measure the content rect from the ACTUAL
 * X geometry of the client window (EWMH §5.17), because GNUstep's
 * tracked frame can include a stale clientBorder and be a couple of px
 * wider/taller than the WM's real frame - using it would make the saved
 * rect grow on every cycle.  The content rect is in GNUstep screen
 * coords (bottom-left origin); the DS_Store coordinate conversion
 * happens in dsStoreWindowFrameForScreen:. */
- (void)applyContentBackgroundColor
{
  NSColor *bg = [NSColor controlBackgroundColor];
  NSScrollView *scroll = [nodeView enclosingScrollView];

  [scroll setBackgroundColor: bg];
  [scroll setDrawsBackground: YES];
  if ([nodeView respondsToSelector: @selector(setBackgroundColor:)]) {
    [nodeView setBackgroundColor: bg];
  }
}

- (void)takeMeasuredGeometryInto:(NSMutableDictionary *)prefs
{
  NSRect contentRect = NSZeroRect;

  /* Otherwise "geometry" stays out, so the write that follows keeps the
   * stored frame (takeValuesFromViewerPrefs: only sets it when present). */
  if ([self getMeasuredContentRect: &contentRect]) {
    [prefs setObject: NSStringFromRect(contentRect) forKey: @"geometry"];
  }
}

- (BOOL)getMeasuredContentRect:(NSRect *)rect
{
  GWNativeWindowID xwin = [self nativeWindowID];
  GWX11WindowManager *wm = [GWX11WindowManager sharedManager];

  /* Only a mapped, WM-framed client window has a settled position: a ghost
   * (never mapped) window or one caught mid-framing would otherwise be
   * saved and poison the .DS_Store for every later open of the folder. */
  return xwin != 0 && [wm windowIsMappedAndFramed: xwin]
    && [wm contentRectFromXGeometry: xwin
                       screenHeight: [[NSScreen mainScreen] frame].size.height
                            outRect: rect];
}

/* Re-applies the saved content rect through GNUstep's own setFrame: now that
 * the WM has framed the window and set _NET_FRAME_EXTENTS on it, GNUstep's
 * frame math (styleoffsets: reads _NET_FRAME_EXTENTS first) is exact.  The
 * frame set in init used the cached decoration offsets (correct position,
 * size within a px) so the window maps and animates at its real geometry;
 * this second pass corrects any residual offset error so the restore is
 * pixel-exact, and because it happens while the birth animation is still
 * playing the tiny correction is not visible.  setFrame: also keeps
 * GNUstep's internal frame in sync with the real X client - a raw X
 * placement would leave the two disagreeing. */
- (void)applyPendingRestoreFrame
{
  GWNativeWindowID xwin = [self nativeWindowID];
  unsigned long l = 0, r = 0, t = 0, b = 0;
  int attempts = 0;
  NSRect full = pendingRestoreFrame;

  hasPendingRestoreFrame = NO;

  /* The WM sets _NET_FRAME_EXTENTS asynchronously after framing the window,
   * and can transiently set all-zero values (borders and titlebar not yet
   * applied): zero top extents mean "not framed yet", so the retry keeps
   * polling instead of snapping to a frame without a title bar. */
  while (xwin != 0 && attempts < 20
         && !([[GWX11WindowManager sharedManager] frameExtentsForWindow: xwin
                                                                 outLeft: &l
                                                                outRight: &r
                                                                  outTop: &t
                                                               outBottom: &b]
              && t > 0)) {
    [NSThread sleepForTimeInterval: 0.05];
    attempts++;
  }

  if (xwin != 0 && attempts < 20 && t > 0) {
    lastExtents[0] = l;
    lastExtents[1] = r;
    lastExtents[2] = t;
    lastExtents[3] = b;
    hasLastExtents = YES;
  } else if (hasLastExtents == NO) {
    NSLog(@"WARNING: frame extents missing for viewer window %@: "
          @"xwin=%lu attempts=%d - restore not placed exactly",
          vwrwin, (unsigned long)xwin, attempts);
    return;
  }

  /* Leaving the init frame would vary it by the title bar between opens. */
  full.origin.x -= (CGFloat)lastExtents[0];
  full.origin.y -= (CGFloat)lastExtents[3];
  full.size.width += (CGFloat)lastExtents[0] + (CGFloat)lastExtents[1];
  full.size.height += (CGFloat)lastExtents[2] + (CGFloat)lastExtents[3];
  [vwrwin setFrame: full display: YES];
}

- (void)showWindowAtRestoredFrame
{
  if ([vwrwin isMiniaturized]) {
    [vwrwin deminiaturize: nil];
  }

  /* Arranged before the window is on screen, so it looks as though it had
   * been arranged all along. */
  if (arrangeLogicallyPending) {
    arrangeLogicallyPending = NO;
    [[GWAlignLogically sharedAligner] arrangeUnarrangedIconView: (FSNIconsView *)nodeView
                                                      forFolder: [baseNode path]];
  }

  [vwrwin makeKeyAndOrderFront: nil];

  /* Draw the content into the mapped window now, synchronously: the
   * WindowManager starts the birth animation zoom as soon as the window is
   * mapped and scales the client window's live drawable, and the extents
   * retry below blocks the main thread, so the regular deferred draw would
   * only come after the animation.  A draw before the window is mapped is
   * useless: XGetImage on an unmapped window fails. */
  [vwrwin display];

  if (hasPendingRestoreFrame) {
    [self applyPendingRestoreFrame];
  }
}

@end
