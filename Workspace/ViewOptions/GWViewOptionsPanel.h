/*
 * Copyright (c) 2026 Simon Peter
 *
 * SPDX-License-Identifier: BSD-2-Clause OR GPL-3.0-or-later
 */

/* Show View Options: one panel for the front viewer window, whose changes
 * are applied to the window at once and kept for the folder in the records
 * Finder reads (.DS_Store icvp, lsvp, vstl).  It follows the front viewer
 * window while it is open. */

#import <AppKit/AppKit.h>

@class GWViewOptionsModel;
@class GWViewersManager;

/* Whether the folder's records hold what the panel shows. A change makes it
 * Unsaved; the write after a short wait, or moving on to another window
 * first, makes it Saved again. Moving on used to only call off the waiting
 * write, so a change made just before was lost. */
typedef enum {
  GWViewOptionsSaved = 0,
  GWViewOptionsUnsaved
} GWViewOptionsSaveState;

@interface GWViewOptionsPanel : NSObject
{
  NSPanel *panel;
  GWViewersManager *viewersManager;
  GWViewOptionsModel *model;
  id viewer;
  NSWindow *viewerWindow;
  NSWindow *lastViewerWindow;
  BOOL loading;
  GWViewOptionsSaveState saveState;
  BOOL placementRestored;
  BOOL placementSaving;

  NSView *iconPane;
  NSView *listPane;
  NSView *columnPane;
  NSTextField *emptyLabel;
  NSButton *alwaysOpenButton;

  NSTextField *iconSizeLabel;
  NSSlider *iconSizeSlider;
  NSSlider *gridSpacingSlider;
  NSPopUpButton *textSizePopUp;
  NSPopUpButton *labelPositionPopUp;
  NSButton *itemInfoButton;
  NSButton *iconPreviewButton;
  NSPopUpButton *arrangePopUp;
  NSPopUpButton *backgroundPopUp;
  NSColorWell *colorWell;
  NSButton *pictureButton;
  NSImageView *pictureWell;

  NSPopUpButton *listTextSizePopUp;
  NSPopUpButton *listIconSizePopUp;
  NSMutableDictionary *columnButtons;
  NSButton *relativeDatesButton;
  NSButton *allSizesButton;

  NSPopUpButton *columnTextSizePopUp;
  NSButton *columnIconsButton;
  NSButton *columnPreviewButton;
  NSButton *columnPreviewColumnButton;
  NSPopUpButton *columnArrangePopUp;
}

+ (GWViewOptionsPanel *)sharedPanel;

/* The manager that tells which viewer a window belongs to.  Set it when
 * the application starts: the panel remembers the last front viewer from
 * then on. */
- (void)setViewersManager:(GWViewersManager *)manager;

/* Shows the panel for @p aviewer (a GWViewer or GWSpatialViewer); nil shows
 * it with nothing to edit.  Brings it to the front. */
- (void)showForViewer:(id)aviewer;

/* Shows the panel for the viewer of the main window, if there is one. */
- (void)showForMainWindow;

/* Whether the panel is on screen; asking builds no window. */
- (BOOL)isShown;

/* Show View Options and Hide View Options, one command: hides the panel
 * when it is shown, else shows it for the viewer of the main window. */
- (void)toggleForMainWindow;

/* Whether a viewer window is there to edit the options of. */
- (BOOL)hasViewerToEdit;

- (NSPanel *)panel;

/* Whether the window has been built.  It is built when it is first shown
 * or asked for, not with the controller, which Workspace makes while it
 * launches. */
- (BOOL)isPanelLoaded;

@end
