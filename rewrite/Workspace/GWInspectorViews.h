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

/* A text field that can be set to show a value it may not change: it keeps
 * its box, which a disabled field loses, shows its text dimmed and takes no
 * focus or click. */
@interface GWInspectorField : NSTextField
@property (nonatomic, getter=isReadOnly) BOOL readOnly;
@end

/* The panel of an Info window: unlike a dialog it stays open on Escape
 * (S-INSP-006). */
@interface GWInspectorPanel : NSPanel
@end

/* The content view of an Info window. */
@interface GWInspectorSurface : GWInspectorFlippedView
@end

/* A section's title with the triangle the theme does not have: right when
 * closed, down when open (S-INSP-005).  A click anywhere on it toggles. */
@interface GWInspectorDisclosure : NSButton
@property (nonatomic, getter=isOpen) BOOL open;
@end

/* The icon at the top of an Info window (S-INSP-209): one click selects
 * it; Copy puts the custom icon (else the picture) on the pasteboard;
 * where editable, Paste or a drop gives the item an icon, Delete restores
 * its own and Cut does both. */
@interface GWInspectorIconWell : NSView
@property (nonatomic, strong) NSImage *image;
@property (nonatomic, copy) NSString *path;
@property (nonatomic) BOOL editable;
/* After a change was tried: nil, or the reason it failed. */
@property (nonatomic, copy) void (^changed)(NSString *error);
@end

NSTextField *GWInspectorLabel(NSFont *font, NSTextAlignment alignment);
/* Rows of @[caption, value] from y down; answers the y below them. */
/* The size of a counted folder, "12 KB on disk (12,034 bytes) for 3
 * items", in the user's language. */
NSString *GWInspectorFolderSizeText(NSString *size, NSString *items);

CGFloat GWInspectorAddRows(NSView *body, NSArray *rows, CGFloat y);
/* A caption and a control on one row; answers the y of its bottom edge. */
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
