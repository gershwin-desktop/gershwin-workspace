/* Inspector.m
 *  
 * Copyright (C) 2004-2013 Free Software Foundation, Inc.
 *
 * Author: Enrico Sersale <enrico@imago.ro>
 * Date: January 2004
 *
 * This file is part of the GNUstep Workspace application
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 * 
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 * 
 * You should have received a copy of the GNU General Public License
 * along with this program; if not, write to the Free Software
 * Foundation, Inc., 31 Milk Street #960789 Boston, MA 02196 USA.
 */

#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>

#import "Inspector.h"
#import "ContentViewersProtocol.h"
#import "Contents.h"
#import "Attributes.h"
#import "Tools.h"
#import "Annotations.h"
#import "FinderInfoPanel.h"
#import "SummaryInfoWindow.h"
#import "InfoWindow.h"
#import "IconView.h"
#import "Functions.h"

#define ATTRIBUTES   0
#define CONTENTS     1
#define TOOLS        2
#define ANNOTATIONS  3
#define FINDERINFO   4

static NSString *nibName = @"InspectorWin";

@implementation Inspector

- (void)dealloc
{
  [nc removeObserver: self];
  RELEASE (watchedPath);
  RELEASE (currentPaths);
  RELEASE (summaryWindow);
  RELEASE (infoWindows);
  RELEASE (inspectors);
  RELEASE (win);
   
  [super dealloc];
}

- (id)init
{
  self = [super init];
  
  if (self) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];	
    NSString *appName = [defaults stringForKey: @"DesktopApplicationName"];
    NSString *selName = [defaults stringForKey: @"DesktopApplicationSelName"];
  
    if ([NSBundle loadNibNamed: nibName owner: self] == NO) {
      DESTROY (self);
      return self;
    } 

    /* A pane that needs a taller window gets it: the pane's box grows
     * with the window and everything else stays at the top. */
    {
      NSEnumerator *e = [[[win contentView] subviews] objectEnumerator];
      NSView *v;

      while ((v = [e nextObject]) != nil)
        {
          [v setAutoresizingMask: (v == inspBox)
                                    ? (NSViewWidthSizable | NSViewHeightSizable)
                                    : NSViewMinYMargin];
        }
      [[win contentView] setAutoresizesSubviews: YES];
      [inspBox setAutoresizesSubviews: YES];
    }
    
    if (appName && selName) {
		  Class desktopAppClass = [[NSBundle mainBundle] classNamed: appName];
      SEL sel = NSSelectorFromString(selName);
      desktopApp = [desktopAppClass performSelector: sel];
    }
   
    [win setFrameUsingName: @"inspector"];
    [win setDelegate: self];
  
    inspectors = [NSMutableArray new];
    watchedPath = nil;
    currentPaths = nil;
    nc = [NSNotificationCenter defaultCenter];

    while ([[popUp itemArray] count] > 0) {
      [popUp removeItemAtIndex: 0];
    }

    currentInspector = [[Attributes alloc] initForInspector: self];
    [inspectors insertObject: currentInspector atIndex: ATTRIBUTES]; 
    [popUp insertItemWithTitle: NSLocalizedString(@"Info", @"") 
                       atIndex: ATTRIBUTES];
    [[popUp itemAtIndex: ATTRIBUTES] setKeyEquivalent: @"1"];
    DESTROY (currentInspector);

    currentInspector = [[Contents alloc] initForInspector: self];
    [inspectors insertObject: currentInspector atIndex: CONTENTS]; 
    [popUp insertItemWithTitle: NSLocalizedString(@"Contents", @"") 
                       atIndex: CONTENTS];
    [[popUp itemAtIndex: CONTENTS] setKeyEquivalent: @"2"];
    DESTROY (currentInspector);

    currentInspector = [[Tools alloc] initForInspector: self];
    [inspectors insertObject: currentInspector atIndex: TOOLS]; 
    [popUp insertItemWithTitle: NSLocalizedString(@"Tools", @"") 
                       atIndex: TOOLS];
    [[popUp itemAtIndex: TOOLS] setKeyEquivalent: @"3"];
    DESTROY (currentInspector);

    currentInspector = [[Annotations alloc] initForInspector: self];
    [inspectors insertObject: currentInspector atIndex: ANNOTATIONS]; 
    [popUp insertItemWithTitle: NSLocalizedString(@"Annotations", @"") 
                       atIndex: ANNOTATIONS];
    [[popUp itemAtIndex: ANNOTATIONS] setKeyEquivalent: @"4"];
    DESTROY (currentInspector);

    currentInspector = [[FinderInfoPanel alloc] initForInspector: self];
    [inspectors insertObject: currentInspector atIndex: FINDERINFO];
    [popUp insertItemWithTitle: NSLocalizedStringFromTableInBundle(@"Finder Info", @"FinderInfo",
                                  [NSBundle bundleForClass: [FinderInfoPanel class]], @"")
                       atIndex: FINDERINFO];
    [[popUp itemAtIndex: FINDERINFO] setKeyEquivalent: @"5"];
    DESTROY (currentInspector);

    [nc addObserver: self 
           selector: @selector(watcherNotification:) 
               name: @"GWFileWatcherFileDidChangeNotification"
             object: nil];    
  }
  
  return self;
}

- (void)activate
{
  [win makeKeyAndOrderFront: nil];

  if (currentInspector == nil) {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    id entry = [defaults objectForKey: @"last_active_inspector"];
    int index = 0;
    
    if (entry) {
      index = [entry intValue];
      index = ((index < 0) ? 0 : index);
    }
    
    [popUp selectItemAtIndex: index];
    [self activateInspector: popUp];
  }
}

/* More windows than this would bury the screen; their totals are shown. */
#define MAX_INFO_WINDOWS 10

- (void)showInfoForPaths:(NSArray *)paths
{
  NSEnumerator *e;
  NSString *path;

  if ([paths count] > MAX_INFO_WINDOWS)
    {
      [self showSummaryInfoForPaths: paths];
      return;
    }
  if (infoWindows == nil)
    {
      infoWindows = [NSMutableArray new];
    }
  e = [paths objectEnumerator];
  while ((path = [e nextObject]) != nil)
    {
      InfoWindow *iw = nil;
      NSUInteger i;

      for (i = 0; i < [infoWindows count]; i++)
        {
          if ([[[infoWindows objectAtIndex: i] path] isEqual: path])
            {
              iw = [infoWindows objectAtIndex: i];
              break;
            }
        }
      if (iw == nil)
        {
          iw = [[InfoWindow alloc] initWithPath: path labelWriter: desktopApp];
          if (iw == nil)
            {
              continue;
            }
          [infoWindows addObject: iw];
          [iw release];
          [nc addObserver: self
                 selector: @selector(infoWindowWillClose:)
                     name: NSWindowWillCloseNotification
                   object: [iw window]];
        }
      [iw show];
    }
}

- (void)infoWindowWillClose:(NSNotification *)notification
{
  NSUInteger i;

  [nc removeObserver: self name: NSWindowWillCloseNotification object: [notification object]];
  for (i = 0; i < [infoWindows count]; i++)
    {
      InfoWindow *iw = [infoWindows objectAtIndex: i];

      if ([iw window] == [notification object])
        {
          /* The window is still sending its close notification. */
          [[iw retain] autorelease];
          [infoWindows removeObjectAtIndex: i];
          break;
        }
    }
}

- (void)showSummaryInfoForPaths:(NSArray *)paths
{
  if (summaryWindow == nil)
    {
      summaryWindow = [SummaryInfoWindow new];
    }
  [summaryWindow setLabelWriter: desktopApp];
  [summaryWindow showForPaths: paths];
}

- (void)setCurrentSelection:(NSArray *)selection
{
  if (selection) {
    ASSIGN (currentPaths, selection);
    if (currentInspector) {
      [currentInspector activateForPaths: currentPaths];
    }
  }
}

- (BOOL)canDisplayDataOfType:(NSString *)type
{
  return [[self contents] canDisplayDataOfType: type];
}

- (void)showData:(NSData *)data 
          ofType:(NSString *)type
{
  [[self contents] showData: data ofType: type];
}

- (IBAction)activateInspector:(id)sender
{
  id insp = [inspectors objectAtIndex: [sender indexOfSelectedItem]];
  
	if (currentInspector != insp) {
    currentInspector = insp;
	  [win setTitle: [insp winname]];
	  [inspBox setContentView: [insp inspView]];	 
	  [self growWindowForInspector: insp];
	}
  
  if (currentPaths) {
	  [insp activateForPaths: currentPaths];
  }
}

/* A pane with more rows than the nib's window has room for gets the room,
 * and the window returns to its own size for the other panes; it keeps its
 * top edge either way. */
- (void)growWindowForInspector:(id)insp
{
  NSRect frame = [win frame];
  CGFloat baseViewHeight;
  CGFloat needed;
  NSSize size;

  if (baseWindowHeight == 0)
    {
      baseWindowHeight = NSHeight(frame);
    }
  /* What the pane has with the window at the nib's size. */
  baseViewHeight = NSHeight([[insp inspView] frame]) - (NSHeight(frame) - baseWindowHeight);
  needed = baseViewHeight;
  if ([insp respondsToSelector: @selector(minimumHeight)])
    {
      needed = MAX(needed, [insp minimumHeight]);
    }
  size = NSMakeSize(NSWidth(frame), baseWindowHeight + (needed - baseViewHeight));
  if (size.height == NSHeight(frame))
    {
      return;
    }
  [win setMinSize: size];
  [win setMaxSize: size];
  frame.origin.y = NSMaxY(frame) - size.height;
  frame.size = size;
  [win setFrame: frame display: YES];
}

- (void)showAttributes
{
  if ([win isVisible] == NO) {
    [self activate];
  }
  [popUp selectItemAtIndex: ATTRIBUTES];
  [self activateInspector: popUp];
}

- (id)attributes
{
  return [inspectors objectAtIndex: ATTRIBUTES];
}

- (void)showContents
{
  if ([win isVisible] == NO) {
    [self activate];
  }
  [popUp selectItemAtIndex: CONTENTS];
  [self activateInspector: popUp];
}

- (id)contents
{
  return [inspectors objectAtIndex: CONTENTS];
}

- (void)showTools
{
  if ([win isVisible] == NO) {
    [self activate];
  }
  [popUp selectItemAtIndex: TOOLS];
  [self activateInspector: popUp];
}

- (id)tools
{
  return [inspectors objectAtIndex: TOOLS];
}

- (void)showAnnotations
{
  if ([win isVisible] == NO) {
    [self activate];
  }
  [popUp selectItemAtIndex: ANNOTATIONS];
  [self activateInspector: popUp];
}

- (id)annotations
{
  return [inspectors objectAtIndex: ANNOTATIONS];
}

- (void)showFinderInfo
{
  if ([win isVisible] == NO) {
    [self activate];
  }
  [popUp selectItemAtIndex: FINDERINFO];
  [self activateInspector: popUp];
}

- (id)finderInfo
{
  return [inspectors objectAtIndex: FINDERINFO];
}

- (NSWindow *)win
{
  return win;
}

- (void)updateDefaults
{
  NSNumber *index = [NSNumber numberWithInt: [popUp indexOfSelectedItem]];

  [[NSUserDefaults standardUserDefaults] setObject: index 
                                            forKey: @"last_active_inspector"];
  [win saveFrameUsingName: @"inspector"];
}

- (BOOL)windowShouldClose:(id)sender
{
  [win saveFrameUsingName: @"inspector"];
	return YES;
}

- (void)addWatcherForPath:(NSString *)path
{
  if ((watchedPath == nil) || ([watchedPath isEqual: path] == NO)) {
    [desktopApp addWatcherForPath: path];
    ASSIGN (watchedPath, path);
  }
}

- (void)removeWatcherForPath:(NSString *)path
{
  if (watchedPath && [watchedPath isEqual: path]) {
    [desktopApp removeWatcherForPath: path];
    DESTROY (watchedPath);
  }
}

- (void)watcherNotification:(NSNotification *)notif
{
  NSDictionary *info = (NSDictionary *)[notif object];
  NSString *path = [info objectForKey: @"path"];
  
  if (watchedPath && [watchedPath isEqual: path]) {
    int i;

    for (i = 0; i < [inspectors count]; i++) {
      [[inspectors objectAtIndex: i] watchedPathDidChange: info];
    }
  }
}

- (id)desktopApp
{
  return desktopApp;
}

@end


@implementation Inspector (CustomDirectoryIcons)

- (NSDragOperation)draggingEntered:(id <NSDraggingInfo>)sender
                        inIconView:(IconView *)iview
{
  FSNode *dstnode;

  [iview setDndTarget: NO];

  if ((currentPaths == nil) || ([currentPaths count] > 1)) {
    return NSDragOperationNone;
  } 

  dstnode = [FSNode nodeWithPath: [currentPaths objectAtIndex: 0]];
  
  if ([dstnode isWritable] == NO) {
    return NSDragOperationNone;
  }
  if (([dstnode isDirectory] == NO) || [dstnode isPackage]) {
    return NSDragOperationNone;
  }

  if ([NSImage canInitWithPasteboard: [sender draggingPasteboard]]) {
    [iview setDndTarget: YES];
    return NSDragOperationEvery;
  }    
  
  return NSDragOperationNone;
}

- (void)draggingExited:(id <NSDraggingInfo>)sender
            inIconView:(IconView *)iview
{
  [iview setDndTarget: NO];
}

#define TMBMAX (48.0)
#define RESZLIM 4

- (void)concludeDragOperation:(id <NSDraggingInfo>)sender 
                   inIconView:(IconView *)iview
{
  CREATE_AUTORELEASE_POOL(arp);
  NSPasteboard *pb = [sender draggingPasteboard];  
  NSImage *image = [[NSImage alloc] initWithPasteboard: pb];
  NSData *data = nil;

  if (image && [image isValid]) {
    NSSize size = [image size];
    NSImageRep *rep = [image bestRepresentationForDevice: nil];

    if ((size.width <= TMBMAX) && (size.height <= TMBMAX) 
                            && (size.width >= (TMBMAX - RESZLIM)) 
                                    && (size.height >= (TMBMAX - RESZLIM))) {
 	    if ([rep isKindOfClass: [NSBitmapImageRep class]]) {
        data = [(NSBitmapImageRep *)rep TIFFRepresentation];
      }
    }
  
    if (data == nil) {
      NSRect srcr = NSMakeRect(0, 0, size.width, size.height);
	    NSRect dstr = NSZeroRect;  
      NSImage *newimage = nil;
      NSBitmapImageRep *newBitmapImageRep = nil;

      if (size.width >= size.height) {
        dstr.size.width = TMBMAX;
        dstr.size.height = TMBMAX * size.height / size.width;
      } else {
        dstr.size.height = TMBMAX;
        dstr.size.width = TMBMAX * size.width / size.height;
      }  

      newimage = [[NSImage alloc] initWithSize: dstr.size];
      [newimage lockFocus];

      [image drawInRect: dstr 
               fromRect: srcr 
              operation: NSCompositeSourceOver 
               fraction: 1.0];

      newBitmapImageRep = [[NSBitmapImageRep alloc] initWithFocusedViewRect: dstr];
      [newimage unlockFocus];

      data = [newBitmapImageRep TIFFRepresentation];
      
      RELEASE (newimage);  
      RELEASE (newBitmapImageRep);
    }
    
  } 

  [image release];

  if (data) {  
    NSString *dirpath = [currentPaths objectAtIndex: 0];
    NSString *imgpath = [dirpath stringByAppendingPathComponent: @".dir.tiff"];
    
    if ([data writeToFile: imgpath atomically: YES]) {
      NSMutableDictionary *info = [NSMutableDictionary dictionary];
      
      [info setObject: dirpath forKey: @"path"];
      [info setObject: imgpath forKey: @"icon_path"];      
      
	    [[NSDistributedNotificationCenter defaultCenter] 
            postNotificationName: @"GWCustomDirectoryIconDidChangeNotification"
	 								        object: nil 
                        userInfo: info];
    }
  }

  [iview setDndTarget: NO];

  RELEASE (arp);
}

@end



