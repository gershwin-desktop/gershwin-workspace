/*
 * GWViewerBrowserPreview.h
 *
 * Rightmost pane of a folder window: a picture of the selected item, its
 * name, what it is, its size and dates, and a button to its Info window.
 *
 * Copyright (C) 2026 Free Software Foundation, Inc.
 *
 * This file is part of the GNUstep Workspace application
 *
 * This program is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 2 of the License, or
 * (at your option) any later version.
 */

#import <AppKit/AppKit.h>

/* Fixed width (in points) of the preview pane beside the folder's items.
 * Shared by both the browsing GWViewer and the spatial GWSpatialViewer. */
#define GW_PREVIEW_PANE_WIDTH 288.0

@interface GWViewerBrowserPreview : NSView
{
  NSImageView *_imageView;
  NSTextField *_nameField;
  NSView *_rows;
  NSTextField *_kindValue;
  NSTextField *_sizeValue;
  NSTextField *_createdValue;
  NSTextField *_modifiedValue;
  NSButton *_moreInfoButton;
  NSArray *_paths;
}

/* Shows the selected items, given as FSNodes or paths; nothing when empty. */
- (void)showSelection:(NSArray *)selection;

/* Opens the Info window of what is shown. */
- (void)showMoreInfo:(id)sender;

@end
