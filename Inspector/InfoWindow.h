/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: GPL-2.0-or-later OR BSD-2-Clause
 */

#import <AppKit/AppKit.h>
#import <Foundation/Foundation.h>

#import "InfoIconWell.h"
#import "InfoModel.h"

@class InfoModel;
@class SummaryInfoModel;

/* The Info window of one item: a header with icon, name, size and date, and
 * sections that open and close.  Changes apply at once; there is no Apply
 * button.  Built in code. */
@interface InfoWindow : NSObject <InfoIconWellOwner> {
  NSWindow *_window;
  NSString *_path;
  InfoModel *_info;
  SummaryInfoModel *_sizer;
  id _labelWriter;

  NSMutableArray *_disclosures;
  NSMutableArray *_bodies;

  InfoIconWell *_iconView;
  NSTextField *_titleField;
  NSTextField *_headerSize;
  NSTextField *_headerDate;

  NSTextView *_commentView;

  NSTextField *_kindValue;
  NSTextField *_sizeValue;
  NSTextField *_whereValue;
  NSTextField *_createdValue;
  NSTextField *_modifiedValue;
  NSTextField *_originalValue;
  NSTextField *_versionValue;
  NSTextField *_formatValue;
  NSTextField *_capacityValue;
  NSTextField *_availableValue;
  NSPopUpButton *_labelPopUp;
  NSButton *_stationeryBox;
  NSButton *_lockedBox;

  NSTextField *_nameField;
  NSButton *_hideExtensionBox;

  NSImageView *_previewView;
  /* The provider's view of the contents, in place of the icon. */
  NSView *_providedPreview;
  /* The item and modification date _providedPreview was made for. */
  NSString *_previewStamp;

  NSTextField *_youCanValue;
  NSTextField *_ownerValue;
  NSTextField *_groupValue;
  NSPopUpButton *_ownerAccess;
  NSPopUpButton *_groupAccess;
  NSPopUpButton *_othersAccess;
  /* The mode controls and the Unix rows exist where INFO_HAS_UNIX is. */
  NSTextField *_modeField;
  /* Execute check boxes of owner, group and others; tagged by InfoClass. */
  NSMutableArray *_executeBoxes;
  NSMutableArray *_specialBoxes;
  NSTextView *_aclView;
  NSTextField *_aclNote;
  NSButton *_aclApply;

  NSView *_unixBody;
  /* One dictionary per row: caption and value views, and the key of the
   * value in InfoModel's unix info. */
  NSMutableArray *_unixRows;
  /* Where the rows start below the mode controls. */
  CGFloat _unixRowsTop;
}

/* nil when nothing is at the path.  The writer, not retained, is the one
 * object that labels files for all of Workspace. */
- (id)initWithPath:(NSString *)path labelWriter:(id)writer;

- (NSString *)path;
- (NSWindow *)window;

/* The top-left point a new window cascades from: the last one's, or the
 * top of the area when the window would not show well from there. */
+ (NSPoint)cascadeStartAfter:(NSPoint)last forSize:(NSSize)size inArea:(NSRect)visible;

/* Shows the window, cascaded from the last one when it is new. */
- (void)show;

/* Shows what is on disk now; closes the window when the item is gone. */
- (void)refresh;

/* Actions of the controls. */
- (void)toggleSection:(id)sender;
- (void)labelChanged:(id)sender;
- (void)stationeryChanged:(id)sender;
- (void)lockedChanged:(id)sender;
- (void)nameChanged:(id)sender;
- (void)hideExtensionChanged:(id)sender;
- (void)accessChanged:(id)sender;
#ifdef INFO_HAS_UNIX
- (void)modeChanged:(id)sender;
- (void)executeChanged:(id)sender;
- (void)specialChanged:(id)sender;
#endif
- (void)aclApply:(id)sender;

@end
