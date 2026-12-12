/* DesktopPref.m
 *  
 * Copyright (C) 2005-2021 Free Software Foundation, Inc.
 *
 * Author: Enrico Sersale <enrico@imago.ro>
 *         Riccardo Mottola <rm@gnu.org>
 * Date: January 2005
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
#import "DesktopPref.h"
#import "GWDesktopManager.h"
#import "Workspace.h"
#import "GWDesktopView.h"
#import "Dock.h"
#import "GWImageFileWell.h"

static NSString *nibName = @"DesktopPref";

@interface DesktopPref ()
- (void)takeImageFileDrops;
- (void)useImageAtPath:(NSString *)path;
- (void)setImageControlsEnabled:(BOOL)enabled;
@end

@implementation DesktopPref

- (void)dealloc
{
  [[NSNotificationCenter defaultCenter] removeObserver: self];
  RELEASE (prefbox);
  RELEASE (imagePath);
  RELEASE (imagesDir);

  [super dealloc];
}

- (id)init
{
  self = [super init];

  if (self)
    {
      if ([NSBundle loadNibNamed: nibName owner: self] == NO)
	{
	}
      else
	{
	  NSString *impath;
	  id cell;

	  RETAIN (prefbox);
	  RELEASE (win);

	  manager = [GWDesktopManager desktopManager];
	  gworkspace = [Workspace gworkspace];

	  // Color
	  [NSColorPanel setPickerMask: NSColorPanelWheelModeMask
			| NSColorPanelRGBModeMask
			| NSColorPanelColorListModeMask];
	  [NSColorPanel setPickerMode: NSWheelModeColorPanel];
	  [colorWell setColor: [[manager desktopView] currentColor]];

	  // Background image
	  [self takeImageFileDrops];

	  impath = [[manager desktopView] backImagePath];
	  if (impath) {
	    ASSIGN (imagePath, impath);
	  }

	  /* The preview is decoded in -prefView, when the pane is first shown:
	     the preferences are built at launch and the wallpaper decoded here
	     would be a second full-size copy held by every session. */

	  [imagePosMatrix selectCellAtRow: [[manager desktopView] backImageStyle] column: 0];

	  BOOL useImage = [[manager desktopView] useBackImage];
	  [self setImageControlsEnabled: useImage];
	  [useImageSwitch setState: useImage ? NSOnState : NSOffState];

	  // General
	  [omnipresentCheck setState: ([manager usesXBundle] ? NSOnState : NSOffState)];
	  [launchSingleClick setState: ([manager singleClickLaunch] ? NSOnState : NSOffState)];
	  [self refreshDockControls];

	  /* The Dock settings can be changed while this panel is open, by
	     defaults write or another tool. */
	  [[NSNotificationCenter defaultCenter]
	    addObserver: self
	       selector: @selector(dockSettingsDidChange:)
		   name: GWDockSettingsDidChangeNotification
		 object: manager];

	  /* Internationalization */
	  [[tabView tabViewItemAtIndex: 0] setLabel: NSLocalizedString(@"Background", @"")];
	  [[tabView tabViewItemAtIndex: 1] setLabel: NSLocalizedString(@"General", @"")];

	  [colorLabel setStringValue:_(@"Color:")];
	  cell = [imagePosMatrix cellAtRow: BackImageCenterStyle column: 0];
	  [cell setTitle: NSLocalizedString(@"center", @"")];
	  cell = [imagePosMatrix cellAtRow: BackImageFitStyle column: 0];
	  [cell setTitle: NSLocalizedString(@"fit", @"")];
	  cell = [imagePosMatrix cellAtRow: BackImageTileStyle column: 0];
	  [cell setTitle: NSLocalizedString(@"tile", @"")];
	  cell = [imagePosMatrix cellAtRow: BackImageScaleStyle column: 0];
	  [cell setTitle: NSLocalizedString(@"scale", @"")];
	  [useImageSwitch setTitle: NSLocalizedString(@"Use image", @"")];
	  [chooseImageButt setTitle: NSLocalizedString(@"Choose", @"")];

	  [dockBox setTitle: _(@"Dock")];
	  [useDockCheck setTitle: NSLocalizedString(@"Show Dock", @"")];
	  [dockPosLabel setStringValue: NSLocalizedString(@"Position:", @"")];
	  cell = [dockPosMatrix cellAtRow: 0 column: 0];
	  [cell setTitle: NSLocalizedString(@"Left", @"")];
	  cell = [dockPosMatrix cellAtRow: 1 column: 0];
	  [cell setTitle: NSLocalizedString(@"Right", @"")];
	  cell = [dockPosMatrix cellAtRow: 2 column: 0];
	  [cell setTitle: NSLocalizedString(@"Bottom", @"")];
	  [dockStyleLabel setStringValue: NSLocalizedString(@"Style:", @"")];
	  cell = [dockStyleMatrix cellAtRow: 0 column: 0];
	  [cell setTitle: NSLocalizedString(@"Classic", @"")];
	  cell = [dockStyleMatrix cellAtRow: 1 column: 0];
	  [cell setTitle: NSLocalizedString(@"Modern", @"")];
	  cell = [dockStyleMatrix cellAtRow: 2 column: 0];
	  [cell setTitle: NSLocalizedString(@"3D", @"")];

	  [omnipresentCheck setTitle: _(@"Omnipresent")];
	  [launchSingleClick setTitle: NSLocalizedString(@"Single Click Launch", @"")];
	}
    }

  return self;
}

- (void)refreshDockControls
{
  [useDockCheck setState: ([manager dockActive] ? NSOnState : NSOffState)];
  [dockPosMatrix selectCellAtRow: [manager dockPosition] column: 0];
  [dockStyleMatrix selectCellAtRow: [[manager dock] style] column: 0];
}

- (void)dockSettingsDidChange:(NSNotification *)notif
{
  [self refreshDockControls];
}

- (NSView *)prefView
{
  if (imagePath != nil && [imageView image] == nil)
    {
      CREATE_AUTORELEASE_POOL (pool);
      NSImage *image = [[NSImage alloc] initWithContentsOfFile: imagePath];

      if (image)
	{
	  [imageView setImage: image];
	  RELEASE (image);
	}
      RELEASE (pool);
    }
  return prefbox;
}

- (NSString *)prefName
{
  return NSLocalizedString(@"Desktop", @"");
}

// Color
- (IBAction)setColor:(id)sender
{
  [[manager desktopView] setCurrentColor: [colorWell color]];
  [[manager desktopView] saveBackgroundDefaults];
}


// Background image
- (IBAction)chooseImage:(id)sender
{
  NSOpenPanel *openPanel;
  NSInteger result;

  openPanel = [NSOpenPanel openPanel];
  [openPanel setTitle: NSLocalizedString(@"Choose Image", @"")];	
  [openPanel setAllowsMultipleSelection: NO];
  [openPanel setCanChooseFiles: YES];
  [openPanel setCanChooseDirectories: NO];
  
  if (imagesDir == nil) {
    ASSIGN (imagesDir, NSHomeDirectory());
  }

  result = [openPanel runModalForDirectory: imagesDir
                                      file: nil 
                                     types: [NSImage imageFileTypes]];
                                     
  if (result == NSOKButton) {
    [self useImageAtPath: [openPanel filename]];
  }
}

- (void)useImageAtPath:(NSString *)path
{
  CREATE_AUTORELEASE_POOL (pool);
  NSImage *image = [[NSImage alloc] initWithContentsOfFile: path];

  if (image) {
    [imageView setImage: image];
    ASSIGN (imagePath, path);
    ASSIGN (imagesDir, [imagePath stringByDeletingLastPathComponent]);
    RELEASE (image);
    [[manager desktopView] setBackImageAtPath: imagePath];
    [imagePosMatrix selectCellAtRow: [[manager desktopView] backImageStyle]
                             column: 0];
  }
  RELEASE (pool);
}

/* Sent by the preview when an image file is dropped on it. */
- (IBAction)setImage:(id)sender
{
  [self useImageAtPath: [sender droppedPath]];
}

/* The nib's preview is a plain image view, which takes only picture data;
 * one that takes image files stands in its place. */
- (void)takeImageFileDrops
{
  GWImageFileWell *well = [[GWImageFileWell alloc] initWithFrame: [imageView frame]];

  [well setAutoresizingMask: [imageView autoresizingMask]];
  [well setImageFrameStyle: [imageView imageFrameStyle]];
  [well setImageScaling: NSScaleProportionally];
  /* Taking the preview away would leave the desktop as it is. */
  [well setAllowsCutCopyPaste: NO];
  [well setTarget: self];
  [well setAction: @selector(setImage:)];
  [[imageView superview] replaceSubview: imageView with: well];
  imageView = well;
  RELEASE (well);
}

- (IBAction)setImageStyle:(id)sender
{
  id cell = [imagePosMatrix selectedCell];
  NSInteger row, col;
  
  [imagePosMatrix getRow: &row column: &col ofCell: cell];
  [[manager desktopView] setBackImageStyle: row];  
}

- (IBAction)setUseImage:(id)sender
{
  BOOL useImage = ([sender state] == NSOnState);
  [[manager desktopView] setUseBackImage: useImage];
  [self setImageControlsEnabled: useImage];
}

/* The preview takes dropped images only while a picture is in use, as the
 * Choose button does. */
- (void)setImageControlsEnabled:(BOOL)enabled
{
  [imageView setEnabled: enabled];
  [imageView setEditable: enabled];
  [chooseImageButt setEnabled: enabled];
  [imagePosMatrix setEnabled: enabled];
}


// General
- (IBAction)setOmnipresent:(id)sender
{
  [manager setUsesXBundle: ([sender state] == NSOnState)];  
  if ([manager usesXBundle] == NO) {
    [sender setState: NSOffState];
  }
}

- (void)showDockSettings
{
  NSArray *items = [tabView tabViewItems];
  NSUInteger i;

  /* Found by its contents rather than by index, so that reordering the
   * tabs in the interface file cannot send it to the wrong one. */
  for (i = 0; i < [items count]; i++)
    {
      NSTabViewItem *item = [items objectAtIndex: i];

      if ([dockBox isDescendantOf: [item view]])
        {
          [tabView selectTabViewItem: item];
          return;
        }
    }
}

- (IBAction)setUsesDock:(id)sender
{
  [manager setDockActive: ([sender state] == NSOnState)];
  [manager saveDockDefaults];
}

- (IBAction)setDockPosition:(id)sender
{
  id cell = [dockPosMatrix selectedCell];
  NSInteger row, col;
  
  [dockPosMatrix getRow: &row column: &col ofCell: cell];
  [manager changeDockPosition: (row == 0) ? DockPositionLeft : (row == 1) ? DockPositionRight : DockPositionBottom];
}

- (IBAction)setDockStyle:(id)sender
{
  id cell = [dockStyleMatrix selectedCell];
  NSInteger row, col;
  
  [dockStyleMatrix getRow: &row column: &col ofCell: cell];
  /* The rows are in the order of the DockStyle values. */
  [[manager dock] setStyle: DockStyleFromValue(row)];
  [manager saveDockDefaults];
}

- (IBAction)setSingleClickLaunch:(id)sender
{
  [manager setSingleClickLaunch: ([sender state] == NSOnState)];
}

@end
