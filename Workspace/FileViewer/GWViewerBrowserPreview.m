/*
 * GWViewerBrowserPreview.m
 *
 * Rightmost pane of a folder window: a picture of the selected item, its
 * name, what it is, its size and dates, and a button to its Info window,
 * where everything else about it is.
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
#import "GWViewerBrowserPreview.h"
#import "AppearanceMetrics.h"
#import "FSNFunctions.h"
#import "FSNode.h"
#import "FSNodeRep.h"
#import "InfoControls.h"
#import "InfoModel.h"
#import "Workspace.h"

@implementation GWViewerBrowserPreview

- (id)initWithFrame:(NSRect)frameRect
{
  self = [super initWithFrame: frameRect];

  if (self)
    {
      CGFloat width = GW_PREVIEW_PANE_WIDTH;
      CGFloat y = METRICS_SPACE_16;
      CGFloat side = METRICS_INFO_PREVIEW_SIDE;

      _imageView = [[NSImageView alloc] initWithFrame:
        NSMakeRect((width - side) / 2, y, side, side)];
      [_imageView setImageFrameStyle: NSImageFrameNone];
      [_imageView setImageScaling: NSScaleProportionally];
      [_imageView setEditable: NO];
      [self addSubview: _imageView];
      RELEASE (_imageView);
      y += side + METRICS_SPACE_12;

      /* Long names wrap once; the rest of a name is in the Info window. */
      _nameField = InfoMakeText (METRICS_FONT_SYSTEM_BOLD_13, NSCenterTextAlignment);
      [_nameField setFrame: NSMakeRect (METRICS_INFO_SIDE_MARGIN, y,
                                        width - 2 * METRICS_INFO_SIDE_MARGIN,
                                        2 * METRICS_INFO_LINE_HEIGHT)];
      [[_nameField cell] setWraps: YES];
      [self addSubview: _nameField];
      RELEASE (_nameField);
      y += 2 * METRICS_INFO_LINE_HEIGHT + METRICS_SPACE_8;

      _rows = [[InfoFlippedView alloc] initWithFrame: NSMakeRect (0, y, width, 0)];
      {
        CGFloat ry = 0;

        _kindValue = InfoAddRow (_rows, NSLocalizedString (@"Kind:", @"Info caption"),
                                 width, 1, &ry);
        _sizeValue = InfoAddRow (_rows, NSLocalizedString (@"Size:", @"Info caption"),
                                 width, 1, &ry);
        _createdValue = InfoAddRow (_rows, NSLocalizedString (@"Created:", @"Info caption"),
                                    width, 1, &ry);
        _modifiedValue = InfoAddRow (_rows, NSLocalizedString (@"Modified:", @"Info caption"),
                                     width, 1, &ry);
        [_rows setFrameSize: NSMakeSize (width, ry)];
        y += ry + METRICS_SPACE_12;
      }
      [self addSubview: _rows];
      RELEASE (_rows);

      _moreInfoButton = [[NSButton alloc] initWithFrame: NSZeroRect];
      [_moreInfoButton setButtonType: NSMomentaryPushInButton];
      [_moreInfoButton setBezelStyle: NSRoundedBezelStyle];
      [_moreInfoButton setTitle: NSLocalizedString (@"More Info...", @"Preview pane button")];
      [_moreInfoButton setTarget: self];
      [_moreInfoButton setAction: @selector(showMoreInfo:)];
      [_moreInfoButton sizeToFit];
      [_moreInfoButton setFrameOrigin:
        NSMakePoint ((width - NSWidth ([_moreInfoButton frame])) / 2, y)];
      [self addSubview: _moreInfoButton];
      RELEASE (_moreInfoButton);

      [self showSelection: nil];
    }

  return self;
}

- (void)dealloc
{
  RELEASE (_paths);
  [super dealloc];
}

/* Laid out from the top, as the Info window is. */
- (BOOL)isFlipped
{
  return YES;
}

- (void)showSelection:(NSArray *)selection
{
  NSMutableArray *paths = [NSMutableArray arrayWithCapacity: [selection count]];
  NSEnumerator *e = [selection objectEnumerator];
  id item;

  while ((item = [e nextObject]) != nil)
    {
      [paths addObject: [item isKindOfClass: [FSNode class]] ? [item path] : item];
    }
  ASSIGN (_paths, paths);

  [_imageView setImage: nil];
  [_nameField setStringValue: @""];
  [_rows setHidden: YES];
  [_moreInfoButton setHidden: [paths count] == 0];

  if ([paths count] > 1)
    {
      [_nameField setStringValue:
        [NSString stringWithFormat: NSLocalizedString (@"%lu items", @"Preview pane"),
                                    (unsigned long)[paths count]]];
    }
  else if ([paths count] == 1)
    {
      NSString *path = [paths objectAtIndex: 0];
      FSNode *node = [FSNode nodeWithPath: path];
      InfoModel *info = [InfoModel modelForPath: path];
      NSImage *thumb = [[FSNodeRep sharedInstance] thumbnailForPath: path];

      if (info == nil)
        {
          [_moreInfoButton setHidden: YES];
          return;
        }
      [_imageView setImage: thumb ? thumb
                                  : [[FSNodeRep sharedInstance]
                                      iconOfSize: (int)METRICS_INFO_PREVIEW_SIDE
                                         forNode: node]];
      [_nameField setStringValue: NSLocalizedString ([node name], @"")];
      [_kindValue setStringValue: [node typeDescription]];
      /* A folder's size takes a walk through it; the Info window takes it. */
      [_sizeValue setStringValue: [info isDirectory]
                                    ? @"--"
                                    : FSNFinderSizeDescription ([info fileSize], nil)];
      [_createdValue setStringValue:
        [info creationDate]
          ? InfoDateDescription ([info creationDate], NSDateFormatterMediumStyle)
          : @"--"];
      [_modifiedValue setStringValue:
        InfoDateDescription ([info modificationDate], NSDateFormatterMediumStyle)];
      [_rows setHidden: NO];
    }
}

- (void)showMoreInfo:(id)sender
{
  [[Workspace gworkspace] showInfoForPaths: _paths];
}

@end
