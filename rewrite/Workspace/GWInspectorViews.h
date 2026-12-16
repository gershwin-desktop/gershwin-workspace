/*
 * SPDX-License-Identifier: BSD-2-Clause
 * Copyright (c) 2026 Simon Peter
 */

/* The pieces the Info and Summary windows are built from: rows of a
 * caption and a value, the disclosure of a section, the label and access
 * pop-ups and the icon well (Operations.md 2.1 to 2.3). */

#import <AppKit/AppKit.h>
#import <GWCore/GWCore.h>

/* Laid out from the top down, as the windows read. */
@interface GWInspectorFlippedView : NSView
@end

/* A section's title with the triangle the theme does not have: right when
 * closed, down when open (S-INSP-005).  A click anywhere on it toggles. */
@interface GWInspectorDisclosure : NSButton
@property (nonatomic, getter=isOpen) BOOL open;
@end

/* The icon at the top of an Info window (S-INSP-209): one click selects
 * it, Copy puts the picture on the pasteboard. */
@interface GWInspectorIconWell : NSView
@property (nonatomic, strong) NSImage *image;
@end

NSTextField *GWInspectorLabel(NSFont *font, NSTextAlignment alignment);
/* Rows of @[caption, value] from y down; answers the y below them. */
CGFloat GWInspectorAddRows(NSView *body, NSArray *rows, CGFloat y);
/* A caption and a control on one row; answers the y below it. */
CGFloat GWInspectorAddControlRow(NSView *body, NSString *caption, NSView *control, CGFloat y);
NSButton *GWInspectorCheckbox(NSString *title, BOOL on);
/* None and the seven colours with their swatches, tags the label
 * numbers; a label of -1 shows and selects "Mixed" (S-INSP-203, 402). */
NSPopUpButton *GWInspectorLabelPopUp(NSInteger label);
/* The four access values, tags their GWAccess (S-INSP-108). */
NSPopUpButton *GWInspectorAccessPopUp(GWAccess access);
/* Long date with time, as the header shows it. */
NSString *GWInspectorDate(NSDate *date);
/* The item's contents where they are a picture, else its icon at 128
 * (S-INSP-107). */
NSImage *GWInspectorPreviewImage(GWItemInfo *info);
